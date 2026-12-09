import { NestFactory } from '@nestjs/core';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { exitOnCommandFailure, NEST_BOOT_OPTIONS } from '../common/boot/boot-failure';
import { AnnyCatalog, AnnyClient } from '../modules/sports/anny.client';
import { resourcePageSchema, servicesResponseSchema } from '../modules/sports/anny.schema';
import { SportsSyncService } from '../modules/sports/sports-sync.service';
import { WorkerModule } from '../worker.module';

/**
 * Administrative one-off Hochschulsport synchronisation.
 *
 * A CLI on purpose: there is NO public sync endpoint, so nobody can drive load
 * onto anny through this API.
 *
 *   pnpm --filter @campus/backend sync:sports
 *   pnpm --filter @campus/backend sync:sports -- --fixture
 *
 * `--fixture` runs mapping, validation and persistence against the recorded
 * fixtures under test/fixtures/anny instead of the live source.
 */
function fixtureCatalog(): AnnyCatalog {
  const dir = join(__dirname, '../../test/fixtures/anny');
  const read = (name: string): unknown => JSON.parse(readFileSync(join(dir, name), 'utf8'));
  const resources = [1, 2].flatMap(
    (page) => resourcePageSchema.parse(read(`resources-page-${page}.json`)).data,
  );
  const services = read('services.json') as Record<string, unknown>;
  return {
    resources,
    services: new Map(
      resources.map((resource) => [
        resource.slug,
        servicesResponseSchema.parse(services[resource.slug]).data,
      ]),
    ),
  };
}

async function main(): Promise<void> {
  const app = await NestFactory.createApplicationContext(WorkerModule, NEST_BOOT_OPTIONS);

  if (process.argv.includes('--fixture')) {
    // Replace only the network call; validation and persistence stay real.
    const client = app.get(AnnyClient);
    client.fetchCatalog = () => Promise.resolve(fixtureCatalog());
  }

  const outcome = await app.get(SportsSyncService).sync();
  process.stdout.write(
    `sports: ${outcome.status} (received=${outcome.recordsReceived} ` +
      `upserted=${outcome.recordsUpserted} deactivated=${outcome.recordsDeactivated})` +
      `${outcome.errorCode ? ` error=${outcome.errorCode}` : ''}\n`,
  );

  await app.close();
  // A run that did not complete must be visible to the shell that invoked it.
  process.exit(outcome.status === 'failed' || outcome.status === 'partial' ? 1 : 0);
}

void main().catch(exitOnCommandFailure('Sports sync'));
