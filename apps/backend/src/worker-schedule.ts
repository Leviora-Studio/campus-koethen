import type { Env } from './config/env.schema';
import type { WorkerJob, WorkerRuntime } from './worker-runtime';

/** What the jobs call, as narrow as the schedule needs it. */
export interface WorkerServices {
  canteen: { syncAll(): Promise<unknown> };
  timetable: {
    syncContext(): Promise<{ status: string }>;
    syncGroups(): Promise<unknown>;
    windowFor(): { from: string; to: string };
    syncEntries(from: string, to: string): Promise<unknown>;
  };
  calendars: { syncCatalog(): Promise<unknown>; syncEvents(): Promise<unknown> };
  sports: { sync(): Promise<unknown> };
  engagement: { run(): Promise<unknown> };
  runs: { prune(): Promise<unknown> };
}

/**
 * Builds the jobs of the enabled features and returns the ones to run at boot,
 * in the order they depend on each other (groups before entries, the
 * calendar catalogue before its events).
 *
 * A switched-off feature gets no job at all.
 */
export function scheduleWorkerJobs(
  runtime: Pick<WorkerRuntime, 'job'>,
  env: Env,
  services: WorkerServices,
): WorkerJob[] {
  const { canteen, timetable, calendars, sports, engagement, runs } = services;
  const boot: WorkerJob[] = [];

  const canteenJob = runtime.job(env.CANTEEN_SYNC_CRON, () => canteen.syncAll());
  if (env.CANTEEN_SYNC_ON_BOOT) boot.push(canteenJob);

  if (env.WEBUNTIS_ENABLED) {
    const groupJob = runtime.job(env.WEBUNTIS_GROUP_SYNC_CRON, async () => {
      const context = await timetable.syncContext();
      if (context.status === 'success') await timetable.syncGroups();
    });
    const entryJob = runtime.job(env.WEBUNTIS_ENTRY_SYNC_CRON, () => {
      const { from, to } = timetable.windowFor();
      return timetable.syncEntries(from, to);
    });
    if (env.WEBUNTIS_SYNC_ON_BOOT) boot.push(groupJob, entryJob);
  }

  if (env.PUBLIC_CALENDAR_ENABLED) {
    const catalogJob = runtime.job(env.PUBLIC_CALENDAR_CATALOG_SYNC_CRON, () =>
      calendars.syncCatalog(),
    );
    const eventsJob = runtime.job(env.PUBLIC_CALENDAR_EVENT_SYNC_CRON, () =>
      calendars.syncEvents(),
    );
    if (env.PUBLIC_CALENDAR_SYNC_ON_BOOT) boot.push(catalogJob, eventsJob);
  }

  if (env.SPORTS_ENABLED) {
    const sportsJob = runtime.job(env.SPORTS_SYNC_CRON, () => sports.sync());
    if (env.SPORTS_SYNC_ON_BOOT) boot.push(sportsJob);
  }

  if (env.POST_ENGAGEMENT_CLEANUP_ENABLED) {
    runtime.job(env.POST_ENGAGEMENT_CLEANUP_CRON, () => engagement.run());
  }

  runtime.job(env.SYNC_RUN_RETENTION_CRON, () => runs.prune());

  return boot;
}
