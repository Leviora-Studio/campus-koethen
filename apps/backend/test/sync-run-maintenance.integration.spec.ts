import type { Env } from '../src/config/env.schema';
import { SyncRunMaintenanceService } from '../src/modules/sync-runs/sync-run-maintenance.service';
import type { PrismaService } from '../src/prisma/prisma.service';
import { createTestPrisma, resetDatabase } from './helpers/database';

jest.setTimeout(60_000);

const NOW = new Date('2026-12-08T04:00:00.000Z');
const DAY_MS = 86_400_000;

function daysAgo(days: number): Date {
  return new Date(NOW.getTime() - days * DAY_MS);
}

describe('sync run maintenance with isolated PostgreSQL', () => {
  const prisma = createTestPrisma();
  const maintenance = () =>
    new SyncRunMaintenanceService(
      prisma as PrismaService,
      {
        SYNC_RUN_RETENTION_DAYS: 30,
      } as Env,
    );
  let canteenId: string;
  let otherCanteenId: string;

  beforeEach(async () => {
    await resetDatabase(prisma);
    const canteen = (slug: string, sourceLocationId: number) =>
      prisma.canteen.create({
        data: {
          slug,
          sourceLocationId,
          displayNameDe: 'Demo-Mensa',
          displayNameEn: 'Demo canteen',
          campusLabelDe: 'Demo',
          campusLabelEn: 'Demo',
        },
      });
    canteenId = (await canteen('demo-canteen', 9001)).id;
    otherCanteenId = (await canteen('demo-canteen-other', 9002)).id;
  });

  afterAll(async () => {
    await prisma.$disconnect();
  });

  // A worker stopped mid-sync (a deploy, a crash) left its run 'running' for
  // good: no reader could tell a dead run from one in flight.
  it('closes the runs a stopped worker left running, in every source', async () => {
    await prisma.syncRun.create({
      data: { canteenId, status: 'running', startedAt: daysAgo(0.1) },
    });
    await prisma.syncRun.create({
      data: { canteenId, status: 'success', startedAt: daysAgo(1), finishedAt: daysAgo(1) },
    });
    await prisma.timetableSyncRun.create({ data: { kind: 'entries', status: 'running' } });
    await prisma.publicCalendarSyncRun.create({ data: { kind: 'catalog', status: 'running' } });
    await prisma.sportsSyncRun.create({ data: { status: 'running' } });

    expect(await maintenance().markInterrupted(NOW)).toBe(4);

    const canteenRuns = await prisma.syncRun.findMany({ orderBy: { startedAt: 'asc' } });
    expect(canteenRuns.map((run) => run.status)).toEqual(['success', 'failed']);
    expect(canteenRuns[1]).toMatchObject({ finishedAt: NOW, errorMessage: 'interrupted' });
    expect(canteenRuns[0]?.errorMessage).toBeNull();
    for (const run of [
      await prisma.timetableSyncRun.findFirstOrThrow(),
      await prisma.publicCalendarSyncRun.findFirstOrThrow(),
      await prisma.sportsSyncRun.findFirstOrThrow(),
    ]) {
      expect(run).toMatchObject({ status: 'failed', finishedAt: NOW, errorCode: 'interrupted' });
    }
  });

  // Every sync wrote a row and nothing removed one: the calendar feeds alone
  // added about 150 rows a day per calendar.
  it('removes runs older than the retention', async () => {
    await prisma.sportsSyncRun.createMany({
      data: [
        { status: 'success', startedAt: daysAgo(1), finishedAt: daysAgo(1) },
        { status: 'failed', startedAt: daysAgo(29), finishedAt: daysAgo(29) },
        { status: 'failed', startedAt: daysAgo(31), finishedAt: daysAgo(31) },
        { status: 'success', startedAt: daysAgo(40), finishedAt: daysAgo(40) },
      ],
    });

    expect(await maintenance().prune(NOW)).toBe(2);
    const left = await prisma.sportsSyncRun.findMany({ orderBy: { startedAt: 'desc' } });
    expect(left.map((run) => run.startedAt)).toEqual([daysAgo(1), daysAgo(29)]);
  });

  // The API reads "last successful sync" (and the timetable its confirmed
  // window) from the newest successful run. Deleting it would show a source
  // that has not synced for a month as never synced.
  it('keeps the newest successful run of each source, however old', async () => {
    await prisma.syncRun.createMany({
      data: [
        { canteenId, status: 'success', startedAt: daysAgo(40), finishedAt: daysAgo(40) },
        { canteenId, status: 'success', startedAt: daysAgo(50), finishedAt: daysAgo(50) },
        { canteenId, status: 'failed', startedAt: daysAgo(35), finishedAt: daysAgo(35) },
        { canteenId: otherCanteenId, status: 'success', startedAt: daysAgo(60) },
      ],
    });
    await prisma.timetableSyncRun.createMany({
      data: [
        { kind: 'groups', status: 'success', startedAt: daysAgo(45), finishedAt: daysAgo(45) },
        { kind: 'entries', status: 'success', startedAt: daysAgo(45), finishedAt: daysAgo(45) },
        { kind: 'entries', status: 'success', startedAt: daysAgo(2), finishedAt: daysAgo(2) },
      ],
    });
    await prisma.publicCalendarSyncRun.createMany({
      data: [
        { kind: 'catalog', status: 'success', startedAt: daysAgo(40), finishedAt: daysAgo(40) },
        { kind: 'catalog', status: 'failed', startedAt: daysAgo(39), finishedAt: daysAgo(39) },
        {
          kind: 'events',
          calendarSlug: 'demo-a',
          status: 'success',
          startedAt: daysAgo(40),
          finishedAt: daysAgo(40),
        },
        {
          kind: 'events',
          calendarSlug: 'demo-b',
          status: 'success',
          startedAt: daysAgo(41),
          finishedAt: daysAgo(41),
        },
        {
          kind: 'events',
          calendarSlug: 'demo-b',
          status: 'success',
          startedAt: daysAgo(1),
          finishedAt: daysAgo(1),
        },
      ],
    });
    await prisma.sportsSyncRun.createMany({
      data: [
        { status: 'success', startedAt: daysAgo(40), finishedAt: daysAgo(40) },
        { status: 'failed', startedAt: daysAgo(31), finishedAt: daysAgo(31) },
      ],
    });

    expect(await maintenance().prune(NOW)).toBe(6);

    const canteenRuns = await prisma.syncRun.findMany();
    expect(canteenRuns.map((run) => [run.canteenId, run.status, run.startedAt]).sort()).toEqual(
      [
        [canteenId, 'success', daysAgo(40)],
        [otherCanteenId, 'success', daysAgo(60)],
      ].sort(),
    );
    const timetableRuns = await prisma.timetableSyncRun.findMany({ orderBy: { kind: 'asc' } });
    expect(timetableRuns.map((run) => [run.kind, run.startedAt])).toEqual(
      expect.arrayContaining([
        ['groups', daysAgo(45)],
        ['entries', daysAgo(2)],
      ]),
    );
    expect(timetableRuns).toHaveLength(2);
    const calendarRuns = await prisma.publicCalendarSyncRun.findMany();
    expect(
      calendarRuns.map((run) => [run.kind, run.calendarSlug, run.startedAt.getTime()]).sort(),
    ).toEqual(
      [
        ['catalog', null, daysAgo(40).getTime()],
        ['events', 'demo-a', daysAgo(40).getTime()],
        ['events', 'demo-b', daysAgo(1).getTime()],
      ].sort(),
    );
    const sportsRuns = await prisma.sportsSyncRun.findMany();
    expect(sportsRuns.map((run) => run.status)).toEqual(['success']);
  });
});
