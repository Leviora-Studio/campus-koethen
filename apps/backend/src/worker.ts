import { NestFactory } from '@nestjs/core';
import type { CronJob } from 'cron';
import { WorkerModule } from './worker.module';
import { ENV } from './config/app-config.module';
import { Env } from './config/env.schema';
import { CanteenSyncService } from './modules/canteen/canteen-sync.service';
import { PostEngagementCleanupService } from './modules/posts/post-engagement-cleanup.service';
import { PublicCalendarSyncService } from './modules/public-calendar/public-calendar-sync.service';
import { SportsSyncService } from './modules/sports/sports-sync.service';
import { TimetableSyncService } from './modules/timetable/timetable-sync.service';
import { createWorkerCronJob } from './worker-cron';

class WorkerJob {
  private running = false;
  private readonly job: CronJob;

  constructor(
    cron: string,
    timeZone: string,
    private readonly run: () => Promise<unknown>,
  ) {
    this.job = createWorkerCronJob(cron, timeZone, () => {
      void this.trigger();
    });
  }

  async trigger(): Promise<void> {
    if (this.running) return;
    this.running = true;
    try {
      await this.run();
    } catch {
      // A failure in one source must leave the other jobs and the next tick available.
    } finally {
      this.running = false;
    }
  }

  start(): void {
    this.job.start();
  }

  stop(): void {
    void this.job.stop();
  }
}

async function bootstrap(): Promise<void> {
  const app = await NestFactory.createApplicationContext(WorkerModule, { logger: false });
  app.enableShutdownHooks();
  const env = app.get<Env>(ENV);
  const canteen = app.get(CanteenSyncService);
  const timetable = app.get(TimetableSyncService);
  const calendars = app.get(PublicCalendarSyncService);
  const sports = app.get(SportsSyncService);
  const engagement = app.get(PostEngagementCleanupService);

  await canteen.seedCanteens();

  const job = (cron: string, run: () => Promise<unknown>) =>
    new WorkerJob(cron, env.WORKER_TIME_ZONE, run);

  const canteenJob = job(env.CANTEEN_SYNC_CRON, () => canteen.syncAll());
  const groupJob = job(env.WEBUNTIS_GROUP_SYNC_CRON, async () => {
    const context = await timetable.syncContext();
    if (context.status === 'success') await timetable.syncGroups();
  });
  const entryJob = job(env.WEBUNTIS_ENTRY_SYNC_CRON, () => {
    const { from, to } = timetable.windowFor();
    return timetable.syncEntries(from, to);
  });
  const catalogJob = job(env.PUBLIC_CALENDAR_CATALOG_SYNC_CRON, () => calendars.syncCatalog());
  const eventsJob = job(env.PUBLIC_CALENDAR_EVENT_SYNC_CRON, () => calendars.syncEvents());
  const sportsJob = job(env.SPORTS_SYNC_CRON, () => sports.sync());
  const engagementJob = job(env.POST_ENGAGEMENT_CLEANUP_CRON, () => engagement.run());

  const jobs = [canteenJob];
  if (env.WEBUNTIS_ENABLED) jobs.push(groupJob, entryJob);
  if (env.PUBLIC_CALENDAR_ENABLED) jobs.push(catalogJob, eventsJob);
  if (env.SPORTS_ENABLED) jobs.push(sportsJob);
  if (env.POST_ENGAGEMENT_CLEANUP_ENABLED) jobs.push(engagementJob);

  for (const scheduled of jobs) scheduled.start();

  if (env.CANTEEN_SYNC_ON_BOOT) await canteenJob.trigger();
  if (env.WEBUNTIS_ENABLED && env.WEBUNTIS_SYNC_ON_BOOT) {
    await groupJob.trigger();
    await entryJob.trigger();
  }
  if (env.PUBLIC_CALENDAR_ENABLED && env.PUBLIC_CALENDAR_SYNC_ON_BOOT) {
    await catalogJob.trigger();
    await eventsJob.trigger();
  }
  if (env.SPORTS_ENABLED && env.SPORTS_SYNC_ON_BOOT) await sportsJob.trigger();

  function shutdown(): void {
    for (const scheduled of jobs) scheduled.stop();
    void app.close().then(
      () => process.exit(0),
      () => process.exit(1),
    );
  }
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

void bootstrap().catch(() => process.exit(1));
