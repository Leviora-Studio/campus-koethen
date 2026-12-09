import { Module } from '@nestjs/common';
import { AppConfigModule } from './config/app-config.module';
import { SYNC_DATABASE_TIMEOUTS } from './prisma/database-timeouts';
import { PrismaModule } from './prisma/prisma.module';
import { CanteenModule } from './modules/canteen/canteen.module';
import { PostEngagementCleanupModule } from './modules/posts/post-engagement-cleanup.module';
import { PublicCalendarModule } from './modules/public-calendar/public-calendar.module';
import { SportsModule } from './modules/sports/sports.module';
import { StrapiModule } from './modules/strapi/strapi.module';
import { SyncRunsModule } from './modules/sync-runs/sync-runs.module';
import { TimetableModule } from './modules/timetable/timetable.module';
import { UserTestDataModule } from './modules/user-test-data/user-test-data.module';

/**
 * Composition for the worker process: configuration, database, and the sync
 * modules. It imports StrapiModule because the public-calendar catalogue sync
 * reads the published calendar DEFINITIONS from Strapi (public campus data) —
 * unlike the canteen/timetable sources — and the post-engagement cleanup reads
 * the list of published post slugs. No HTTP layer is registered.
 */
@Module({
  imports: [
    AppConfigModule,
    PrismaModule.forRoot(SYNC_DATABASE_TIMEOUTS),
    StrapiModule,
    CanteenModule,
    TimetableModule,
    PublicCalendarModule,
    SportsModule,
    PostEngagementCleanupModule,
    SyncRunsModule,
    UserTestDataModule,
  ],
})
export class WorkerModule {}
