import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { Env, validateEnv } from '../../config/env.schema';
import { AnnyClient, AnnySourceError, parseRetryAfter } from './anny.client';

/**
 * The anny client: pagination, politeness, retries and the byte limit.
 *
 * Everything runs against the stored fixtures through a stubbed `fetch`; no
 * test touches the network.
 */

const FIXTURES = join(__dirname, '../../../test/fixtures/anny');

function fixtureText(name: string): string {
  return readFileSync(join(FIXTURES, name), 'utf8');
}

function fixtureJson<T = unknown>(name: string): T {
  return JSON.parse(fixtureText(name)) as T;
}

function makeEnv(overrides: Record<string, string> = {}): Env {
  return validateEnv({
    DATABASE_URL: 'postgresql://u:p@localhost:5432/db',
    SPORTS_REQUEST_SPACING_MS: '0',
    SPORTS_HTTP_TIMEOUT_MS: '1000',
    ...overrides,
  });
}

function json(body: unknown, init: ResponseInit = {}): Response {
  return new Response(typeof body === 'string' ? body : JSON.stringify(body), {
    status: 200,
    headers: { 'content-type': 'application/vnd.api+json' },
    ...init,
  });
}

type Route = (url: URL, init: RequestInit) => Response | Promise<Response>;
type Override = (url: URL, init: RequestInit) => Response | undefined;

/** Answers like anny from the recorded fixtures; `override` handles single URLs. */
function fixtureRoute(override?: Override): Route {
  const services = fixtureJson<Record<string, unknown>>('services.json');
  return (url, init) => {
    const overridden = override?.(url, init);
    if (overridden) return overridden;
    const list = /\/organizations\/hochschulsport\/resources$/.exec(url.pathname);
    if (list) {
      return json(fixtureText(`resources-page-${url.searchParams.get('page[number]')}.json`));
    }
    const match = /\/resources\/([^/]+)\/services$/.exec(url.pathname);
    if (match && services[match[1]!]) return json(services[match[1]!]);
    return json({ errors: [] }, { status: 404 });
  };
}

function newClient(env: Env): { client: AnnyClient; waits: number[] } {
  const client = new AnnyClient(env);
  const waits: number[] = [];
  client.sleep = (ms: number) => {
    waits.push(ms);
    return Promise.resolve();
  };
  return { client, waits };
}

describe('AnnyClient', () => {
  let fetchMock: jest.SpyInstance;
  const seen: Array<{ url: URL; init: RequestInit }> = [];

  const stubFetch = (route: Route) => {
    seen.length = 0;
    fetchMock = jest
      .spyOn(globalThis, 'fetch')
      .mockImplementation(async (input: string | URL | Request, init?: RequestInit) => {
        const url = new URL(
          typeof input === 'string' ? input : input instanceof URL ? input.href : input.url,
        );
        seen.push({ url, init: init ?? {} });
        return route(url, init ?? {});
      });
  };

  afterEach(() => {
    fetchMock?.mockRestore();
  });

  it('pages through the whole list and loads the services of every entry', async () => {
    stubFetch(fixtureRoute());
    const { client } = newClient(makeEnv());

    const catalog = await client.fetchCatalog();

    expect(catalog.resources).toHaveLength(73);
    expect(catalog.services.size).toBe(73);
    const listCalls = seen.filter((call) => call.url.pathname.endsWith('/resources'));
    expect(listCalls.map((call) => call.url.searchParams.get('page[number]'))).toEqual(['1', '2']);
    expect(listCalls.every((call) => call.url.searchParams.get('page[size]') === '50')).toBe(true);
    expect(seen).toHaveLength(2 + 73);
  });

  it('keeps only the used fields', async () => {
    stubFetch(fixtureRoute());
    const { client } = newClient(makeEnv());

    const catalog = await client.fetchCatalog();
    const zumba = catalog.resources.find((resource) => resource.slug === 'zumba');

    expect(zumba).toEqual({
      id: expect.any(String),
      slug: 'zumba',
      name: 'ZUMBA® Köthen',
      bookingsEnabled: true,
    });
    expect(catalog.services.get('zumba')).toEqual([{ name: 'Anmeldung mit FLEX-CARD', price: 0 }]);
  });

  it('asks for JSON:API, sends its own neutral User-Agent and refuses redirects', async () => {
    stubFetch(fixtureRoute());
    const { client } = newClient(makeEnv());

    await client.fetchCatalog();

    for (const { init } of seen) {
      const headers = new Headers(init.headers);
      expect(headers.get('accept')).toBe('application/vnd.api+json');
      expect(headers.get('user-agent')).toBe('course-list-sync');
      expect(init.redirect).toBe('error');
    }
  });

  it('builds every URL from the configuration', async () => {
    stubFetch(fixtureRoute());
    const { client } = newClient(makeEnv());

    await client.fetchCatalog();

    expect(seen.every((call) => call.url.origin === 'https://b.anny.co')).toBe(true);
    expect(seen.every((call) => call.url.pathname.startsWith('/api/v1/'))).toBe(true);
  });

  it('waits the configured spacing between consecutive requests', async () => {
    stubFetch(fixtureRoute());
    const { client, waits } = newClient(makeEnv({ SPORTS_REQUEST_SPACING_MS: '500' }));

    await client.fetchCatalog();

    // One wait before every request except the first.
    expect(waits.filter((ms) => ms === 500)).toHaveLength(2 + 73 - 1);
  });

  it('treats an empty list as a valid, empty catalogue', async () => {
    stubFetch(() => json(fixtureText('demo-empty-list.json')));
    const { client } = newClient(makeEnv());

    const catalog = await client.fetchCatalog();

    expect(catalog.resources).toEqual([]);
    expect(catalog.services.size).toBe(0);
  });

  it('reports a missing page as incomplete, never as a shorter list', async () => {
    stubFetch((url) => {
      if (url.pathname.endsWith('/resources')) {
        return url.searchParams.get('page[number]') === '1'
          ? json(fixtureText('demo-missing-page.json'))
          : json({ errors: [] }, { status: 404 });
      }
      return json({ data: [] });
    });
    const { client } = newClient(makeEnv());

    await expect(client.fetchCatalog()).rejects.toMatchObject({
      kind: 'http',
      status: 404,
      phase: 'pages',
    });
  });

  it('fails the whole catalogue when the services of one entry cannot be loaded', async () => {
    stubFetch(
      fixtureRoute((url) =>
        url.pathname.endsWith('/resources/zumba/services')
          ? json({ errors: [] }, { status: 404 })
          : undefined,
      ),
    );
    const { client } = newClient(makeEnv());

    await expect(client.fetchCatalog()).rejects.toMatchObject({
      kind: 'http',
      status: 404,
      phase: 'services',
    });
  });

  it('reports invalid JSON as malformed', async () => {
    stubFetch(() => json(fixtureText('demo-invalid.txt')));
    const { client } = newClient(makeEnv({ SPORTS_RETRY_ATTEMPTS: '2' }));

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'malformed', phase: 'list' });
    // A malformed body does not fix itself on a second try.
    expect(seen).toHaveLength(1);
  });

  it('rejects a list whose shape does not match the schema', async () => {
    stubFetch(() =>
      json({ meta: { page: { 'current-page': 1, 'last-page': 1 } }, data: [{ id: '1' }] }),
    );
    const { client } = newClient(makeEnv());

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'malformed' });
  });

  it('rejects a list that does not say how many entries there are', async () => {
    // The total is what proves that no entry went missing between two page
    // requests. Without it a shifted list would be stored as complete.
    stubFetch(() => json({ meta: { page: { 'current-page': 1, 'last-page': 1 } }, data: [] }));
    const { client } = newClient(makeEnv());

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'malformed' });
  });

  it('rejects a slug that could leave the path segment', async () => {
    stubFetch(() =>
      json({
        meta: { page: { 'current-page': 1, 'last-page': 1, total: 1 } },
        data: [
          {
            type: 'resources',
            id: '1',
            attributes: { slug: '../admin', name: 'DEMO', bookings_enabled: true },
          },
        ],
      }),
    );
    const { client } = newClient(makeEnv());

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'malformed' });
  });

  it('rejects a page that is not the one it asked for', async () => {
    stubFetch(() => json(fixtureText('resources-page-2.json')));
    const { client } = newClient(makeEnv());

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'malformed' });
  });

  it('rejects the same entry twice across pages as an inconsistent listing', async () => {
    stubFetch((url) => {
      if (url.pathname.endsWith('/resources')) {
        const page = fixtureJson<{ meta: { page: Record<string, number> }; data: unknown[] }>(
          'resources-page-1.json',
        );
        page.meta.page['current-page'] = Number(url.searchParams.get('page[number]'));
        return json(page);
      }
      return json({ data: [] });
    });
    const { client } = newClient(makeEnv());

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'inconsistent' });
  });

  it('retries a 429 after the Retry-After the source asked for', async () => {
    const limited = fixtureJson<{
      status: number;
      headers: Record<string, string>;
      body: unknown;
    }>('demo-rate-limited.json');
    let first = true;
    stubFetch(
      fixtureRoute((url) => {
        if (url.pathname.endsWith('/resources') && first) {
          first = false;
          return json(limited.body, { status: limited.status, headers: limited.headers });
        }
        return undefined;
      }),
    );
    const { client, waits } = newClient(makeEnv({ SPORTS_RETRY_ATTEMPTS: '2' }));

    const catalog = await client.fetchCatalog();

    expect(catalog.resources).toHaveLength(73);
    expect(waits).toContain(1000);
  });

  it('gives up instead of waiting longer than it is prepared to', async () => {
    stubFetch(() => json({}, { status: 429, headers: { 'Retry-After': '3600' } }));
    const { client, waits } = newClient(makeEnv({ SPORTS_RETRY_ATTEMPTS: '2' }));

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'rate_limited' });
    expect(waits).toEqual([]);
    expect(seen).toHaveLength(1);
  });

  it('retries server errors and transport failures, but not other client errors', async () => {
    let calls = 0;
    stubFetch(
      fixtureRoute((url) => {
        if (url.pathname.endsWith('/resources') && url.searchParams.get('page[number]') === '1') {
          calls += 1;
          if (calls === 1) return json({}, { status: 503 });
          if (calls === 2) throw new TypeError('fetch failed');
        }
        return undefined;
      }),
    );
    const { client } = newClient(makeEnv({ SPORTS_RETRY_ATTEMPTS: '2' }));

    await expect(client.fetchCatalog()).resolves.toMatchObject({
      resources: expect.any(Array),
    });
    expect(calls).toBe(3);

    stubFetch(() => json({}, { status: 403 }));
    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'http', status: 403 });
    expect(seen).toHaveLength(1);
  });

  it('reports exhausted retries with the last classified error', async () => {
    stubFetch(() => json({}, { status: 502 }));
    const { client } = newClient(makeEnv({ SPORTS_RETRY_ATTEMPTS: '2' }));

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'http', status: 502 });
    expect(seen).toHaveLength(3);
  });

  it('stops reading a body that passes the byte limit', async () => {
    let pulled = 0;
    const chunk = new Uint8Array(64 * 1024).fill(0x20);
    stubFetch(
      () =>
        new Response(
          new ReadableStream<Uint8Array>({
            pull(controller) {
              pulled += 1;
              controller.enqueue(chunk);
            },
          }),
        ),
    );
    const { client } = newClient(makeEnv({ SPORTS_MAX_RESPONSE_BYTES: '640000' }));

    await expect(client.fetchCatalog()).rejects.toBeInstanceOf(AnnySourceError);
    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'too_large' });
    expect(pulled).toBeLessThan(50);
  });

  it('classifies a timeout', async () => {
    stubFetch((_url, init) => {
      return new Promise<Response>((_resolve, reject) => {
        init.signal?.addEventListener('abort', () => {
          const error = new Error('aborted');
          error.name = 'AbortError';
          reject(error);
        });
      });
    });
    const { client } = newClient(makeEnv({ SPORTS_RETRY_ATTEMPTS: '0' }));

    await expect(client.fetchCatalog()).rejects.toMatchObject({ kind: 'timeout' });
  });
});

describe('parseRetryAfter', () => {
  it('reads seconds and HTTP dates, and nothing else', () => {
    const now = Date.parse('2026-12-06T18:00:00Z');
    expect(parseRetryAfter('2', now)).toBe(2000);
    expect(parseRetryAfter('Sun, 06 Dec 2026 18:00:30 GMT', now)).toBe(30_000);
    expect(parseRetryAfter('Sun, 06 Dec 2026 17:00:00 GMT', now)).toBe(0);
    expect(parseRetryAfter(null, now)).toBeNull();
    expect(parseRetryAfter('soon', now)).toBeNull();
  });
});
