import { INestApplication, VersioningType } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { AllExceptionsFilter } from '../src/common/filters/all-exceptions.filter';
import { PrismaClient } from '../src/generated/prisma/client';
import { createTestPrisma, resetDatabase } from './helpers/database';

jest.setTimeout(60_000);

/**
 * GET /v1/sports over real HTTP against a real, isolated, temporary database.
 */
describe('/v1/sports (integration)', () => {
  let app: INestApplication;
  let prisma: PrismaClient;

  beforeAll(async () => {
    prisma = createTestPrisma();
    await prisma.$connect();

    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    app.enableVersioning({ type: VersioningType.URI, prefix: 'v' });
    app.useGlobalFilters(new AllExceptionsFilter());
    await app.init();
  });

  afterAll(async () => {
    await app?.close();
    await prisma?.$disconnect();
  });

  const seenAt = new Date('2026-12-06T18:00:00.000Z');

  beforeEach(async () => {
    await resetDatabase(prisma);
    await prisma.sportsCard.createMany({
      data: [
        {
          type: 'special',
          sourceResourceId: 'c3',
          sourceSlug: 'special-card',
          name: 'SPECIAL-CARD - WiSe 26/27 - INFO',
          lastSeenAt: seenAt,
        },
        {
          type: 'gym',
          sourceResourceId: 'c1',
          sourceSlug: 'hs-gym-card',
          name: 'GYM-CARD - WiSe26/27',
          priceStudents: '35',
          priceStaff: '70',
          lastSeenAt: seenAt,
        },
        {
          type: 'flex',
          sourceResourceId: 'c2',
          sourceSlug: 'flex-card',
          name: 'FLEX-CARD - WiSe 26/27',
          priceStudents: '20',
          priceStaff: '40',
          lastSeenAt: seenAt,
        },
        {
          type: 'gym',
          sourceResourceId: 'c0',
          sourceSlug: 'old-gym-card',
          name: 'GYM-CARD - SoSe26',
          active: false,
          lastSeenAt: seenAt,
        },
      ],
    });
    await prisma.sportsOffer.createMany({
      data: [
        {
          sourceResourceId: 'o1',
          sourceSlug: 'volleyball-koethen',
          name: 'Volleyball Köthen',
          kind: 'course',
          site: 'koethen',
          card: 'flex',
          lastSeenAt: seenAt,
        },
        {
          sourceResourceId: 'o2',
          sourceSlug: 'bogenschiessen',
          name: 'Bogenschießen Köthen',
          kind: 'course',
          site: 'koethen',
          card: 'special',
          priceStudents: '10',
          priceStaff: '20',
          lastSeenAt: seenAt,
        },
        {
          sourceResourceId: 'o3',
          sourceSlug: 'pausenexpress-dessau',
          name: 'Pausenexpress Dessau',
          kind: 'course',
          site: 'dessau',
          card: 'none',
          audience: 'staff',
          lastSeenAt: seenAt,
        },
        {
          sourceResourceId: 'o4',
          sourceSlug: 'bewegtstudieren',
          name: 'Campus Care',
          kind: 'info',
          lastSeenAt: seenAt,
        },
        {
          sourceResourceId: 'o5',
          sourceSlug: 'gone',
          name: 'Alter Kurs Bernburg',
          kind: 'course',
          site: 'bernburg',
          card: 'flex',
          active: false,
          lastSeenAt: seenAt,
        },
      ],
    });
  });

  it('serves the active cards and offers with finished booking links', async () => {
    await prisma.sportsSyncRun.create({
      data: { status: 'success', startedAt: new Date(), finishedAt: new Date() },
    });

    const response = await request(app.getHttpServer()).get('/v1/sports').expect(200);

    expect(response.body.meta).toMatchObject({
      requestedLocale: 'de',
      resolvedLocale: 'de',
      translationFallback: false,
      dataStale: false,
    });
    expect(response.body.data.cards).toEqual([
      {
        type: 'gym',
        name: 'GYM-CARD - WiSe26/27',
        priceStudents: '35.00',
        priceStaff: '70.00',
        bookingUrl: 'https://anny.co/b/book/hs-gym-card',
      },
      {
        type: 'flex',
        name: 'FLEX-CARD - WiSe 26/27',
        priceStudents: '20.00',
        priceStaff: '40.00',
        bookingUrl: 'https://anny.co/b/book/flex-card',
      },
      {
        type: 'special',
        name: 'SPECIAL-CARD - WiSe 26/27 - INFO',
        priceStudents: null,
        priceStaff: null,
        bookingUrl: 'https://anny.co/b/book/special-card',
      },
    ]);

    const offers = response.body.data.offers as Array<Record<string, unknown>>;
    expect(offers.map((offer) => offer['name'])).toEqual([
      'Bogenschießen Köthen',
      'Campus Care',
      'Pausenexpress Dessau',
      'Volleyball Köthen',
    ]);
    expect(offers[0]).toEqual({
      id: expect.stringMatching(/^[0-9a-f-]{36}$/),
      name: 'Bogenschießen Köthen',
      kind: 'course',
      site: 'koethen',
      card: 'special',
      audience: 'all',
      priceStudents: '10.00',
      priceStaff: '20.00',
      bookingUrl: 'https://anny.co/b/book/bogenschiessen',
    });
    expect(offers[1]).toMatchObject({ kind: 'info', site: null, card: null });
    expect(offers[2]).toMatchObject({ audience: 'staff', card: 'none' });
  });

  it('never leaks anny ids or slugs as fields of their own', async () => {
    const response = await request(app.getHttpServer()).get('/v1/sports').expect(200);
    const body = JSON.stringify(response.body);

    expect(body).not.toMatch(/sourceResourceId|sourceSlug|"slug"|lastSeenAt|"active"/);
    expect(body).not.toContain('"o1"');
  });

  it('filters by site when asked', async () => {
    const response = await request(app.getHttpServer()).get('/v1/sports?site=dessau').expect(200);

    expect(
      (response.body.data.offers as Array<{ name: string }>).map((offer) => offer.name),
    ).toEqual(['Pausenexpress Dessau']);
    expect(response.body.data.cards).toHaveLength(3);
  });

  it('marks English as a fallback to the German source text', async () => {
    const response = await request(app.getHttpServer()).get('/v1/sports?locale=en').expect(200);

    expect(response.body.meta).toMatchObject({
      requestedLocale: 'en',
      resolvedLocale: 'de',
      translationFallback: true,
    });
  });

  it('reports data that was never synchronised as stale', async () => {
    const response = await request(app.getHttpServer()).get('/v1/sports').expect(200);

    expect(response.body.meta).toMatchObject({ lastSuccessfulSyncAt: null, dataStale: true });
  });

  it('reports an old successful run as stale, ignoring later failures', async () => {
    const old = new Date(Date.now() - 2 * 24 * 60 * 60 * 1000);
    await prisma.sportsSyncRun.create({
      data: { status: 'success', startedAt: old, finishedAt: old },
    });
    await prisma.sportsSyncRun.create({
      data: {
        status: 'failed',
        startedAt: new Date(),
        finishedAt: new Date(),
        errorCode: 'network',
      },
    });

    const response = await request(app.getHttpServer()).get('/v1/sports').expect(200);

    expect(response.body.meta).toMatchObject({
      lastSuccessfulSyncAt: old.toISOString(),
      dataStale: true,
    });
  });

  it.each(['/v1/sports?site=berlin', '/v1/sports?locale=fr'])('rejects %s', async (path) => {
    const response = await request(app.getHttpServer()).get(path).expect(400);
    expect(response.body.error.code).toMatch(/VALIDATION_FAILED|UNSUPPORTED_LOCALE/);
  });

  it('offers no public sync endpoint', async () => {
    await request(app.getHttpServer()).post('/v1/sports/sync').expect(404);
    await request(app.getHttpServer()).get('/v1/sports/sync').expect(404);
  });
});
