import { INestApplication, VersioningType } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AllExceptionsFilter } from '../src/common/filters/all-exceptions.filter';
import { ENV } from '../src/config/app-config.module';
import { Env } from '../src/config/env.schema';
import { MediaController } from '../src/modules/media/media.controller';
import { MediaService } from '../src/modules/media/media.service';

jest.setTimeout(60_000);

/**
 * The conditional-request contract over real HTTP.
 *
 * Worth being precise about what changed, because Express already did half of
 * it: `res.send()` performs its own freshness check, so a client sending a
 * matching `If-None-Match` ALWAYS got a 304 with no body. What it did not get
 * was any saving on the other leg — the API fetched and buffered the whole
 * image from the CMS first, every single time, and then threw it away.
 *
 * So these tests assert both halves: the answer the client sees is unchanged,
 * and no bytes are pulled from the CMS to produce it.
 *
 * Only the CMS is stubbed; the controller, the filter and the HTTP layer are
 * real. No database is involved on this route.
 */
describe('/v1/media (integration)', () => {
  let app: INestApplication;
  let fetchMock: jest.SpyInstance;

  const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47]);
  const ETAG = 'W/"1f-18c2b4d1e20"';

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      controllers: [MediaController],
      providers: [
        MediaService,
        {
          provide: ENV,
          useValue: {
            STRAPI_BASE_URL: 'http://cms.internal:1337',
            STRAPI_TIMEOUT_MS: 1_000,
          } as Partial<Env>,
        },
      ],
    }).compile();

    app = moduleRef.createNestApplication({ logger: false });
    app.enableVersioning({ type: VersioningType.URI, prefix: 'v' });
    app.useGlobalFilters(new AllExceptionsFilter());
    await app.init();
  });

  afterAll(async () => {
    await app?.close();
  });

  afterEach(() => {
    fetchMock?.mockRestore();
  });

  /**
   * Stands in for the CMS: 304 when the validator matches, bytes otherwise —
   * and it counts what it actually had to send.
   */
  function stubCms(storedEtag: string | null = ETAG): { bytesServed: number } {
    const served = { bytesServed: 0 };
    fetchMock = jest
      .spyOn(globalThis, 'fetch')
      .mockImplementation(async (_input, init?: RequestInit) => {
        const headers = (init?.headers ?? {}) as Record<string, string>;
        if (storedEtag !== null && headers['If-None-Match'] === storedEtag) {
          return new Response(null, { status: 304, headers: { etag: storedEtag } });
        }
        served.bytesServed += PNG.byteLength;
        return new Response(new Uint8Array(PNG), {
          status: 200,
          headers: {
            'content-type': 'image/png',
            ...(storedEtag === null ? {} : { etag: storedEtag }),
          },
        });
      });
    return served;
  }

  it('serves the image and publishes a validator', async () => {
    stubCms();

    const res = await request(app.getHttpServer())
      .get('/v1/media/uploads/foto_5a141d3978.png')
      .expect(200);

    expect(res.headers['etag']).toBe(ETAG);
    expect(res.headers['content-type']).toContain('image/png');
    expect(res.headers['cache-control']).toBe('public, max-age=86400');
    expect(Buffer.from(res.body as Buffer)).toEqual(PNG);
  });

  it('answers 304 without pulling the image from the CMS', async () => {
    const served = stubCms();

    const res = await request(app.getHttpServer())
      .get('/v1/media/uploads/foto_5a141d3978.png')
      .set('If-None-Match', ETAG)
      .expect(304);

    expect(res.headers['etag']).toBe(ETAG);
    expect(res.headers['cache-control']).toBe('public, max-age=86400');
    expect(res.body).toEqual({});

    // The part that is actually new. Express already stripped the body on its
    // own freshness check, so the client always saw a 304 — but the image was
    // downloaded and buffered first, every time, and then discarded.
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect((fetchMock.mock.calls[0]![1] as RequestInit).headers).toMatchObject({
      'If-None-Match': ETAG,
    });
    expect(served.bytesServed).toBe(0);
  });

  it('serves the full image again when the validator no longer matches', async () => {
    const served = stubCms();

    const res = await request(app.getHttpServer())
      .get('/v1/media/uploads/foto_5a141d3978.png')
      .set('If-None-Match', 'W/"stale"')
      .expect(200);

    expect(Buffer.from(res.body as Buffer)).toEqual(PNG);
    expect(res.headers['etag']).toBe(ETAG);
    expect(served.bytesServed).toBe(PNG.byteLength);
  });

  it('still downloads when the CMS ignores the validator', async () => {
    // An upstream that answers 200 to a conditional request is answering a
    // question we did not have to ask twice — the client still gets a correct
    // image, and Express still decides the client-facing status.
    const served = stubCms(null);

    await request(app.getHttpServer())
      .get('/v1/media/uploads/foto_5a141d3978.png')
      .set('If-None-Match', ETAG)
      .expect(200);

    expect(served.bytesServed).toBe(PNG.byteLength);
  });

  it('behaves exactly as before for a client that sends no validator', async () => {
    stubCms();

    await request(app.getHttpServer()).get('/v1/media/uploads/foto_5a141d3978.png').expect(200);

    const init = fetchMock.mock.calls[0]![1] as RequestInit;
    expect(init.headers).not.toHaveProperty('If-None-Match');
  });

  it('still refuses a path outside the upload directory', async () => {
    fetchMock = jest.spyOn(globalThis, 'fetch');

    const res = await request(app.getHttpServer())
      .get('/v1/media/uploads/..%2F..%2Fetc%2Fpasswd')
      .expect(404);

    expect(fetchMock).not.toHaveBeenCalled();
    expect(res.headers['cache-control']).toBe('no-store');
  });

  /**
   * Only an image may be cached for a day.
   *
   * The day-long header used to be a handler decorator, which Nest applies
   * BEFORE the handler runs — so a 404 or a 503 left with it too, and the edge
   * cache prefers the upstream header over its own `proxy_cache_valid`. One
   * request during a CMS hiccup kept an image missing for 24 hours.
   */
  describe('error answers are never cacheable', () => {
    it('marks a missing image no-store', async () => {
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async () => new Response('not found', { status: 404 }));

      const res = await request(app.getHttpServer())
        .get('/v1/media/uploads/foto_5a141d3978.png')
        .expect(404);

      expect(res.headers['cache-control']).toBe('no-store');
    });

    it('marks an unreachable CMS no-store', async () => {
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(async () => {
        throw new TypeError('fetch failed');
      });

      const res = await request(app.getHttpServer())
        .get('/v1/media/uploads/foto_5a141d3978.png')
        .expect(503);

      expect(res.headers['cache-control']).toBe('no-store');
    });

    it('answers a CMS that does not answer in time with 504, like every other route', async () => {
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(
        (_input, init?: RequestInit) =>
          new Promise<Response>((_resolve, reject) => {
            init?.signal?.addEventListener('abort', () =>
              reject(new DOMException('This operation was aborted', 'AbortError')),
            );
          }),
      );

      const res = await request(app.getHttpServer())
        .get('/v1/media/uploads/foto_5a141d3978.png')
        .expect(504);

      expect(res.body.error.code).toBe('UPSTREAM_TIMEOUT');
      expect(res.headers['cache-control']).toBe('no-store');
    });

    it('keeps the security headers on an error answer and omits Content-Disposition', async () => {
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async () => new Response('not found', { status: 404 }));

      const res = await request(app.getHttpServer())
        .get('/v1/media/uploads/foto_5a141d3978.png')
        .expect(404);

      expect(res.headers['x-content-type-options']).toBe('nosniff');
      expect(res.headers['content-disposition']).toBeUndefined();

      const att = await request(app.getHttpServer())
        .get('/v1/media/files/missing_123.pdf')
        .expect(404);
      expect(att.headers['content-disposition']).toBeUndefined();
    });

    it('rejects cache-busting query strings and padded whitespace filenames without contacting Strapi', async () => {
      fetchMock = jest.spyOn(globalThis, 'fetch');

      await request(app.getHttpServer())
        .get('/v1/media/uploads/foto_5a141d3978.png?cb=1')
        .expect(404);
      await request(app.getHttpServer())
        .get('/v1/media/uploads/foto_5a141d3978.png?v=')
        .expect(404);
      await request(app.getHttpServer()).get('/v1/media/files/report_123.pdf?cb=1').expect(404);
      await request(app.getHttpServer())
        .get('/v1/media/uploads/foto_5a141d3978.png%20')
        .expect(404);
      await request(app.getHttpServer()).get('/v1/media/files/%20report_123.pdf').expect(404);

      expect(fetchMock).not.toHaveBeenCalled();
    });

    it('rejects non-canonical casing and trailing slashes so edge cache keys cannot multiply', async () => {
      stubCms();

      for (const nonCanonical of [
        '/v1/Media/uploads/foto_5a141d3978.png',
        '/v1/media/UPLOADS/foto_5a141d3978.png',
        '/v1/media/FILES/foto_5a141d3978.png',
        '/v1/media/uploads/foto_5a141d3978.png/',
        '/v1/media/files/foto_5a141d3978.png/',
      ]) {
        await request(app.getHttpServer()).get(nonCanonical).expect(404);
      }
      expect(fetchMock).not.toHaveBeenCalled();
    });
  });

  describe('attachment conditional requests', () => {
    it('publishes ETag and answers 304 on /v1/media/files/:filename without pulling bytes', async () => {
      const PDF = Buffer.from('%PDF-1.4');
      let bytesServed = 0;
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(async (_url, init) => {
        const headers = (init?.headers ?? {}) as Record<string, string>;
        if (headers['If-None-Match'] === ETAG) {
          return new Response(null, { status: 304, headers: { etag: ETAG } });
        }
        bytesServed += PDF.byteLength;
        return new Response(new Uint8Array(PDF), {
          status: 200,
          headers: { 'content-type': 'application/pdf; name=foo', etag: ETAG },
        });
      });

      const first = await request(app.getHttpServer())
        .get('/v1/media/files/report_123.pdf')
        .expect(200);
      expect(first.headers['etag']).toBe(ETAG);
      expect(first.headers['content-type']).toBe('application/pdf');
      expect(first.headers['content-disposition']).toBe('attachment');
      expect(first.headers['cache-control']).toBe('public, max-age=86400');

      const cached = await request(app.getHttpServer())
        .get('/v1/media/files/report_123.pdf')
        .set('If-None-Match', ETAG)
        .expect(304);
      expect(cached.headers['etag']).toBe(ETAG);
      expect(bytesServed).toBe(PDF.byteLength);
    });
  });
});
