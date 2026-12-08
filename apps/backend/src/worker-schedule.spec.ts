import { validateEnv, type Env } from './config/env.schema';
import { WorkerRuntime } from './worker-runtime';
import { scheduleWorkerJobs, type WorkerServices } from './worker-schedule';

const BASE = validateEnv({ DATABASE_URL: 'postgresql://user:pw@localhost:5432/db' });

function services(calls: string[]): WorkerServices {
  const record = (name: string) => async (): Promise<void> => {
    calls.push(name);
  };
  return {
    canteen: { syncAll: record('canteen') },
    timetable: {
      syncContext: async () => {
        calls.push('context');
        return { status: 'success' };
      },
      syncGroups: record('groups'),
      windowFor: () => ({ from: '2026-12-01', to: '2027-01-31' }),
      syncEntries: async (from: string, to: string) => {
        calls.push(`entries ${from}..${to}`);
      },
    },
    calendars: { syncCatalog: record('catalog'), syncEvents: record('events') },
    sports: { sync: record('sports') },
    engagement: { run: record('engagement') },
    runs: { prune: record('prune') },
  };
}

function schedule(env: Partial<Env>, calls: string[] = []) {
  const runtime = new WorkerRuntime('UTC', async () => undefined);
  const job = jest.spyOn(runtime, 'job');
  const boot = scheduleWorkerJobs(runtime, { ...BASE, ...env }, services(calls));
  return { crons: job.mock.calls.map(([cron]) => cron), boot };
}

const ALL_OFF: Partial<Env> = {
  WEBUNTIS_ENABLED: false,
  PUBLIC_CALENDAR_ENABLED: false,
  SPORTS_ENABLED: false,
  POST_ENGAGEMENT_CLEANUP_ENABLED: false,
};

const ALL_ON: Partial<Env> = {
  WEBUNTIS_ENABLED: true,
  WEBUNTIS_SYNC_ON_BOOT: true,
  PUBLIC_CALENDAR_ENABLED: true,
  PUBLIC_CALENDAR_SYNC_ON_BOOT: true,
  SPORTS_ENABLED: true,
  SPORTS_SYNC_ON_BOOT: true,
  POST_ENGAGEMENT_CLEANUP_ENABLED: true,
  CANTEEN_SYNC_ON_BOOT: true,
};

describe('scheduleWorkerJobs', () => {
  it('builds no job for a feature that is switched off', () => {
    expect(schedule(ALL_OFF).crons).toEqual([BASE.CANTEEN_SYNC_CRON, BASE.SYNC_RUN_RETENTION_CRON]);
  });

  it('builds every job of the enabled features', () => {
    expect(schedule(ALL_ON).crons).toEqual([
      BASE.CANTEEN_SYNC_CRON,
      BASE.WEBUNTIS_GROUP_SYNC_CRON,
      BASE.WEBUNTIS_ENTRY_SYNC_CRON,
      BASE.PUBLIC_CALENDAR_CATALOG_SYNC_CRON,
      BASE.PUBLIC_CALENDAR_EVENT_SYNC_CRON,
      BASE.SPORTS_SYNC_CRON,
      BASE.POST_ENGAGEMENT_CLEANUP_CRON,
      BASE.SYNC_RUN_RETENTION_CRON,
    ]);
  });

  it('syncs at boot in the order the sources depend on each other', async () => {
    const calls: string[] = [];
    const { boot } = schedule(ALL_ON, calls);
    for (const job of boot) await job.trigger();
    expect(calls).toEqual([
      'canteen',
      'context',
      'groups',
      'entries 2026-12-01..2027-01-31',
      'catalog',
      'events',
      'sports',
    ]);
  });

  it('syncs at boot only what is asked to', async () => {
    const calls: string[] = [];
    const { boot } = schedule(
      {
        ...ALL_ON,
        CANTEEN_SYNC_ON_BOOT: false,
        WEBUNTIS_SYNC_ON_BOOT: false,
        PUBLIC_CALENDAR_ENABLED: false,
      },
      calls,
    );
    for (const job of boot) await job.trigger();
    expect(calls).toEqual(['sports']);
  });
});
