import { Module } from '@nestjs/common';
import { SyncRunMaintenanceService } from './sync-run-maintenance.service';

/** The worker's upkeep of the sync-run records. No controller. */
@Module({
  providers: [SyncRunMaintenanceService],
  exports: [SyncRunMaintenanceService],
})
export class SyncRunsModule {}
