import { NestFactory } from '@nestjs/core';
import { exitOnCommandFailure, NEST_BOOT_OPTIONS } from '../common/boot/boot-failure';
import { CanteenSyncService } from '../modules/canteen/canteen-sync.service';
import { WorkerModule } from '../worker.module';

/**
 * Idempotently creates or updates the canteen rows from canteens.config.ts.
 * Running it repeatedly produces no duplicates.
 */
async function main(): Promise<void> {
  const app = await NestFactory.createApplicationContext(WorkerModule, NEST_BOOT_OPTIONS);

  const count = await app.get(CanteenSyncService).seedCanteens();
  process.stdout.write(`Seeded ${count} canteen(s).\n`);

  await app.close();
  process.exit(0);
}

void main().catch(exitOnCommandFailure('Canteen seed'));
