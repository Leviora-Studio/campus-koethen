import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { Env, validateEnv } from '../src/config/env.schema';
import { PrismaClient } from '../src/generated/prisma/client';
import { AnnyCatalog, AnnyClient, AnnySourceError } from '../src/modules/sports/anny.client';
import { AnnyService } from '../src/modules/sports/anny.schema';
import { SportsSyncService } from '../src/modules/sports/sports-sync.service';
import { PrismaService } from '../src/prisma/prisma.service';
import { createTestPrisma, resetDatabase } from './helpers/database';

jest.setTimeout(60_000);

/**
 * The integrity guarantees of docs/sports.md §5, as statements about database
 * state, against a real, isolated, temporary PostgreSQL database.
 */

const FIXTURES = join(__dirname, 'fixtures/anny');

type Page = {
  data: Array<{
    id: string;
    attributes: { slug: string; name: string; bookings_enabled: boolean };
  }>;
};
type Services = Record<string, { data: Array<{ attributes: AnnyService }> }>;

function recordedCatalog(): AnnyCatalog {
  const services = JSON.parse(readFileSync(join(FIXTURES, 'services.json'), 'utf8')) as Services;
  const resources = [1, 2].flatMap((page) =>
    (
      JSON.parse(readFileSync(join(FIXTURES, `resources-page-${page}.json`), 'utf8')) as Page
    ).data.map((resource) => ({
      id: resource.id,
      slug: resource.attributes.slug,
      name: resource.attributes.name,
      bookingsEnabled: resource.attributes.bookings_enabled,
    })),
  );
  return {
    resources,
    services: new Map(
      resources.map((resource) => [
        resource.slug,
        services[resource.slug]!.data.map((service) => service.attributes),
      ]),
    ),
  };
}

function without(catalog: AnnyCatalog, slug: string): AnnyCatalog {
  return {
    resources: catalog.resources.filter((resource) => resource.slug !== slug),
    services: new Map([...catalog.services].filter(([key]) => key !== slug)),
  };
}

function stubClient(respond: () => AnnyCatalog | Promise<AnnyCatalog>): AnnyClient {
  return { fetchCatalog: jest.fn(async () => respond()) } as unknown as AnnyClient;
}

describe('SportsSyncService (integration)', () => {
  let prisma: PrismaClient;
  let env: Env;

  const makeService = (client: AnnyClient) =>
    new SportsSyncService(prisma as unknown as PrismaService, client);

  /** Everything a run could change, so "unchanged" can be asserted in one go. */
  const snapshot = async () => ({
    offers: await prisma.sportsOffer.findMany({ orderBy: { sourceResourceId: 'asc' } }),
    cards: await prisma.sportsCard.findMany({ orderBy: { sourceResourceId: 'asc' } }),
  });

  const lastRun = () => prisma.sportsSyncRun.findFirstOrThrow({ orderBy: { startedAt: 'desc' } });

  beforeAll(async () => {
    env = validateEnv(process.env);
    expect(env.SPORTS_ENABLED).toBeDefined();
    prisma = createTestPrisma();
    await prisma.$connect();
  });

  afterAll(async () => {
    await prisma.$disconnect();
  });

  beforeEach(async () => {
    await resetDatabase(prisma);
  });

  it('stores the recorded catalogue: 70 offers and 3 cards', async () => {
    const outcome = await makeService(stubClient(recordedCatalog)).sync();

    expect(outcome).toMatchObject({ status: 'success', recordsReceived: 73, recordsUpserted: 73 });
    expect(await prisma.sportsOffer.count()).toBe(70);
    expect(await prisma.sportsCard.count()).toBe(3);
    expect(await prisma.sportsOffer.count({ where: { kind: 'course' } })).toBe(59);
    expect(await prisma.sportsOffer.count({ where: { audience: 'staff', kind: 'course' } })).toBe(
      6,
    );

    const archery = await prisma.sportsOffer.findUniqueOrThrow({
      where: { sourceResourceId: '16086' },
    });
    expect(archery).toMatchObject({
      name: 'Bogenschießen Köthen',
      card: 'special',
      site: 'koethen',
    });
    expect(archery.priceStudents?.toFixed(2)).toBe('10.00');
    expect(archery.priceStaff?.toFixed(2)).toBe('20.00');

    const gym = await prisma.sportsCard.findFirstOrThrow({ where: { type: 'gym' } });
    expect(gym.priceStudents?.toFixed(2)).toBe('35.00');
    expect(gym.priceStaff?.toFixed(2)).toBe('70.00');

    expect(await lastRun()).toMatchObject({
      status: 'success',
      recordsReceived: 73,
      errorCode: null,
    });
  });

  it('is idempotent: a second run updates, never duplicates', async () => {
    const service = makeService(stubClient(recordedCatalog));
    await service.sync();
    const before = await prisma.sportsOffer.findMany({ select: { id: true } });

    await service.sync();

    const after = await prisma.sportsOffer.findMany({ select: { id: true } });
    expect(after.map((row) => row.id).sort()).toEqual(before.map((row) => row.id).sort());
    expect(await prisma.sportsSyncRun.count({ where: { status: 'success' } })).toBe(2);
  });

  it('follows a renamed entry by its stable source id', async () => {
    await makeService(stubClient(recordedCatalog)).sync();
    const renamed = recordedCatalog();
    renamed.resources = renamed.resources.map((resource) =>
      resource.slug === 'zumba' ? { ...resource, name: 'ZUMBA® Köthen (neu)' } : resource,
    );

    await makeService(stubClient(() => renamed)).sync();

    expect(await prisma.sportsOffer.count()).toBe(70);
    expect(
      await prisma.sportsOffer.count({ where: { name: 'ZUMBA® Köthen (neu)', active: true } }),
    ).toBe(1);
  });

  it.each([
    ['a transport failure', new AnnySourceError('network', 'list'), 'failed', 'network'],
    ['a server error', new AnnySourceError('http', 'list', 503), 'failed', 'http_503'],
    ['invalid JSON', new AnnySourceError('malformed', 'list'), 'failed', 'malformed'],
    ['a missing page', new AnnySourceError('http', 'pages', 404), 'partial', 'http_404'],
    ['missing services', new AnnySourceError('timeout', 'services'), 'partial', 'timeout'],
    [
      'an inconsistent listing',
      new AnnySourceError('inconsistent', 'pages'),
      'partial',
      'inconsistent',
    ],
  ])('leaves the stored list untouched after %s', async (_label, error, status, code) => {
    await makeService(stubClient(recordedCatalog)).sync();
    const before = await snapshot();

    const outcome = await makeService(
      stubClient(() => {
        throw error;
      }),
    ).sync();

    expect(outcome).toMatchObject({ status, errorCode: code });
    expect(await snapshot()).toEqual(before);
    expect(await lastRun()).toMatchObject({ status, errorCode: code, recordsUpserted: 0 });
  });

  it('records an unexpected error without its text', async () => {
    const outcome = await makeService(
      stubClient(() => {
        throw new Error('Kursleitung Max Mustermann, max@example.org');
      }),
    ).sync();

    expect(outcome).toMatchObject({ status: 'failed', errorCode: 'unexpected' });
    const run = await lastRun();
    expect(JSON.stringify(run)).not.toMatch(/Mustermann|example\.org/);
  });

  it('leaves the stored list untouched after an empty listing', async () => {
    await makeService(stubClient(recordedCatalog)).sync();
    const before = await snapshot();

    const outcome = await makeService(
      stubClient(() => ({ resources: [], services: new Map() })),
    ).sync();

    expect(outcome.status).toBe('empty');
    expect(await snapshot()).toEqual(before);
    expect(await prisma.sportsOffer.count({ where: { active: true } })).toBe(70);
  });

  it('deactivates, never deletes, an entry missing from a complete run', async () => {
    await makeService(stubClient(recordedCatalog)).sync();

    const outcome = await makeService(
      stubClient(() => without(without(recordedCatalog(), 'zumba'), 'hs-gym-card')),
    ).sync();

    expect(outcome).toMatchObject({ status: 'success', recordsDeactivated: 2 });
    expect(await prisma.sportsOffer.count()).toBe(70);
    expect(await prisma.sportsCard.count()).toBe(3);
    expect(
      await prisma.sportsOffer.findFirstOrThrow({ where: { sourceSlug: 'zumba' } }),
    ).toMatchObject({ active: false });
    expect(
      await prisma.sportsCard.findFirstOrThrow({ where: { sourceSlug: 'hs-gym-card' } }),
    ).toMatchObject({ active: false });
  });

  it('reactivates an entry that comes back', async () => {
    await makeService(stubClient(recordedCatalog)).sync();
    await makeService(stubClient(() => without(recordedCatalog(), 'zumba'))).sync();

    await makeService(stubClient(recordedCatalog)).sync();

    expect(
      await prisma.sportsOffer.findFirstOrThrow({ where: { sourceSlug: 'zumba' } }),
    ).toMatchObject({ active: true });
  });

  it('moves an entry that turned from offer into card product', async () => {
    await makeService(stubClient(recordedCatalog)).sync();
    const changed = recordedCatalog();
    changed.resources = changed.resources.map((resource) =>
      resource.slug === 'zumba' ? { ...resource, name: 'FLEX-CARD - SoSe 27' } : resource,
    );

    await makeService(stubClient(() => changed)).sync();

    expect(
      await prisma.sportsOffer.findFirstOrThrow({ where: { sourceSlug: 'zumba' } }),
    ).toMatchObject({ active: false });
    expect(
      await prisma.sportsCard.findFirstOrThrow({ where: { sourceSlug: 'zumba' } }),
    ).toMatchObject({ active: true, type: 'flex' });
  });

  it('reports the latest successful run, ignoring failures', async () => {
    const service = makeService(stubClient(recordedCatalog));
    expect(await service.lastSuccessfulSyncAt()).toBeNull();

    await service.sync();
    const success = await service.lastSuccessfulSyncAt();
    await makeService(
      stubClient(() => {
        throw new AnnySourceError('network', 'list');
      }),
    ).sync();

    expect(success).toBeInstanceOf(Date);
    expect(await service.lastSuccessfulSyncAt()).toEqual(success);
  });
});
