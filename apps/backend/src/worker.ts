import { NestFactory } from '@nestjs/core';
import type { INestApplicationContext } from '@nestjs/common';
import { exitOnBootFailure, NEST_BOOT_OPTIONS } from './common/boot/boot-failure';
import { ENV } from './config/app-config.module';
import { Env } from './config/env.schema';
import { CanteenSyncService } from './modules/canteen/canteen-sync.service';
import { PostEngagementCleanupService } from './modules/posts/post-engagement-cleanup.service';
import { PublicCalendarSyncService } from './modules/public-calendar/public-calendar-sync.service';
import { SportsSyncService } from './modules/sports/sports-sync.service';
import { SyncRunMaintenanceService } from './modules/sync-runs/sync-run-maintenance.service';
import { TimetableSyncService } from './modules/timetable/timetable-sync.service';
import { WorkerModule } from './worker.module';
import { handleSignalsOnce, WorkerRuntime } from './worker-runtime';
import { scheduleWorkerJobs } from './worker-schedule';

async function bootstrap(): Promise<void> {
  const app = await NestFactory.createApplicationContext(WorkerModule, NEST_BOOT_OPTIONS);
  const env = app.get<Env>(ENV);
  const runtime = new WorkerRuntime(env.WORKER_TIME_ZONE, () => app.close());

  // The worker's own handler only, no Nest shutdown hooks: both closed the
  // application on the same signal. Installed before the boot syncs, which
  // can take minutes, so a stop during them waits for the one in flight too.
  handleSignalsOnce(['SIGTERM', 'SIGINT'], () => {
    void runtime.shutdown().then(
      () => process.exit(0),
      () => process.exit(1),
    );
  });

  await runtime.track(boot(app, env, runtime));
}

async function boot(app: INestApplicationContext, env: Env, runtime: WorkerRuntime): Promise<void> {
  const runs = app.get(SyncRunMaintenanceService);
  // Before any job starts, so every run still 'running' was cut off.
  await runs.markInterrupted();
  const canteen = app.get(CanteenSyncService);
  await canteen.seedCanteens();

  const bootSequence = scheduleWorkerJobs(runtime, env, {
    canteen,
    timetable: app.get(TimetableSyncService),
    calendars: app.get(PublicCalendarSyncService),
    sports: app.get(SportsSyncService),
    engagement: app.get(PostEngagementCleanupService),
    runs,
  });
  runtime.start();

  // Once a stop has begun, each further trigger returns at once.
  for (const job of bootSequence) await job.trigger();
}

void bootstrap().catch(exitOnBootFailure('Campus worker'));
