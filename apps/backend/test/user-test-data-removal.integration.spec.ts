import { Env } from '../src/config/env.schema';
import { PrismaClient } from '../src/generated/prisma/client';
import { CanteenSyncService } from '../src/modules/canteen/canteen-sync.service';
import { UserTestDataSeedService } from '../src/modules/user-test-data/user-test-data.seed.service';
import { PrismaService } from '../src/prisma/prisma.service';
import { createTestPrisma, resetDatabase } from './helpers/database';

// Real PostgreSQL setup and cleanup can exceed Jest's 5s default on shared CI.
jest.setTimeout(60_000);

/**
 * `--remove` runs against a database that also holds the editors' calendars.
 *
 * The slug prefix `user-test-` is a convention of the seed, not a rule the CMS
 * enforces: an editor may name a calendar that way. What the seed owns is
 * marked in `source`, and only that may go. Demo slugs and titles only.
 */
describe('user-test data removal (integration)', () => {
  let prisma: PrismaClient;

  beforeAll(async () => {
    prisma = createTestPrisma();
    await prisma.$connect();
  });

  afterAll(async () => {
    await prisma?.$disconnect();
  });

  beforeEach(async () => {
    await resetDatabase(prisma);
  });

  async function calendar(slug: string, source: string): Promise<void> {
    const stored = await prisma.publicCalendar.create({
      data: {
        slug,
        source,
        googleCalendarId: `${slug}@demo.invalid`,
        nameDe: `Demo ${slug}`,
        colorHex: '#123456',
      },
    });
    await prisma.publicCalendarEvent.create({
      data: {
        calendarId: stored.id,
        occurrenceKey: `${slug}-event`,
        uid: `${slug}-event`,
        title: 'Demo-Termin',
        startsAt: new Date('2026-11-16T10:00:00.000Z'),
        endsAt: new Date('2026-11-16T11:00:00.000Z'),
      },
    });
    await prisma.publicCalendarSyncRun.create({
      data: { calendarSlug: slug, kind: 'events', status: 'success' },
    });
  }

  it('removes the seed’s calendars and leaves an editor’s calendar with the same prefix alone', async () => {
    await calendar('user-test-campus-events', 'user-test');
    await calendar('user-test-editorial-demo', 'strapi');
    await calendar('demo-calendar', 'strapi');
    // A run left behind by an earlier seed whose calendar is already gone.
    await prisma.publicCalendarSyncRun.create({
      data: { calendarSlug: 'user-test-orphan', kind: 'events', status: 'success' },
    });

    const service = new UserTestDataSeedService(
      prisma as unknown as PrismaService,
      {} as CanteenSyncService,
      { USER_TEST_DATA_ENABLED: false } as Env,
    );
    const summary = await service.remove();

    expect(summary.calendars).toBe(1);
    expect(
      (await prisma.publicCalendar.findMany({ orderBy: { slug: 'asc' } })).map((c) => c.slug),
    ).toEqual(['demo-calendar', 'user-test-editorial-demo']);
    expect(
      (await prisma.publicCalendarEvent.findMany({ orderBy: { uid: 'asc' } })).map((e) => e.uid),
    ).toEqual(['demo-calendar-event', 'user-test-editorial-demo-event']);
    expect(
      (await prisma.publicCalendarSyncRun.findMany({ orderBy: { calendarSlug: 'asc' } })).map(
        (run) => run.calendarSlug,
      ),
    ).toEqual(['demo-calendar', 'user-test-editorial-demo']);
  });
});
