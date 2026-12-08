// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { StrapiClient, StrapiRequestError } from '../strapi/strapi.client';
import { CommunityService } from './community.service';

type Handler = (path: string, query: Record<string, unknown>) => unknown;

function setup(handler: Handler, ttlMs = 60_000) {
  const get = jest.fn(async (path: string, query: Record<string, unknown>) => handler(path, query));
  const service = new CommunityService({ get } as unknown as StrapiClient, ttlMs);
  return { service, get };
}

const list = (data: unknown[]) => ({ data, meta: { pagination: { pageCount: 1 } } });
const de = { requestedLocale: 'de' as const, resolvedLocale: 'de' as const };
const en = { requestedLocale: 'en' as const, resolvedLocale: 'en' as const };

describe('CommunityService.categories', () => {
  it('reads active categories of the canonical German set and overlays English', async () => {
    const { service, get } = setup((_path, query) =>
      query['locale'] === 'en'
        ? list([{ slug: 'freizeit', name: 'Leisure', isActive: true }])
        : list([{ slug: 'freizeit', name: 'Freizeit', isActive: true, sortOrder: 0 }]),
    );
    expect(await service.categories(en)).toEqual({
      data: [{ slug: 'freizeit', name: 'Leisure' }],
      translationFallback: false,
    });
    const [path, query] = get.mock.calls[0]!;
    expect(path).toBe('/api/community-categories');
    expect(query).toMatchObject({ locale: 'de', filters: { isActive: { $eq: true } } });
  });

  it('keeps the last successful list when Strapi fails or answers malformed', async () => {
    let mode: 'ok' | 'down' | 'malformed' = 'ok';
    const { service } = setup(() => {
      if (mode === 'down') throw new StrapiRequestError('unavailable', 'down');
      if (mode === 'malformed') return { data: 'kaputt' };
      return list([{ slug: 'freizeit', name: 'Freizeit', isActive: true }]);
    }, 0);
    const first = await service.categories(de);
    mode = 'down';
    expect(await service.categories(de)).toEqual(first);
    mode = 'malformed';
    expect(await service.categories(de)).toEqual(first);
  });

  it('reports an outage without any earlier success as an upstream error', async () => {
    const { service } = setup(() => {
      throw new StrapiRequestError('timeout', 'slow');
    });
    await expect(service.categories(de)).rejects.toMatchObject({ code: 'UPSTREAM_TIMEOUT' });
  });
});

describe('CommunityService.groupFlags', () => {
  it('reads published flags with only the public fields', async () => {
    const { service, get } = setup(() =>
      list([
        { joinUrl: 'https://cloud.hs-anhalt.de/call/aaaa1111', kind: 'recommended', sortOrder: 1 },
        { joinUrl: 'https://cloud.hs-anhalt.de/call/bbbb2222', kind: 'hidden', sortOrder: 0 },
      ]),
    );
    expect(await service.groupFlags()).toEqual({
      recommended: [{ joinUrl: 'https://cloud.hs-anhalt.de/call/aaaa1111', sortOrder: 1 }],
      hidden: [{ joinUrl: 'https://cloud.hs-anhalt.de/call/bbbb2222' }],
    });
    const [path, query] = get.mock.calls[0]!;
    expect(path).toBe('/api/community-group-flags');
    expect(query['fields']).toEqual(['joinUrl', 'kind', 'sortOrder']);
    expect(query).not.toHaveProperty('locale');
  });

  it('walks all pages', async () => {
    const { service, get } = setup((_path, query) => {
      const page = (query['pagination'] as { page: number }).page;
      return {
        data: [
          {
            joinUrl: `https://cloud.hs-anhalt.de/call/page${page}aaa`,
            kind: 'hidden',
          },
        ],
        meta: { pagination: { pageCount: 2 } },
      };
    });
    expect((await service.groupFlags()).hidden).toHaveLength(2);
    expect(get).toHaveBeenCalledTimes(2);
  });

  it('never serves a flag list cut off by the page limit', async () => {
    // A hidden flag on page 11 is still a moderation decision: dropping it
    // would let a hidden group reappear.
    let pages = 1;
    const { service } = setup((_path, query) => {
      const page = (query['pagination'] as { page: number }).page;
      return {
        data: [{ joinUrl: `https://cloud.hs-anhalt.de/call/page${page}aaa`, kind: 'hidden' }],
        meta: { pagination: { pageCount: pages } },
      };
    }, 0);
    const complete = await service.groupFlags();
    pages = 11;
    expect(await service.groupFlags()).toEqual(complete);
  });

  it('refuses a full page without pagination metadata as incomplete', async () => {
    const { service } = setup(() => ({
      data: Array.from({ length: 100 }, (_, i) => ({
        joinUrl: `https://cloud.hs-anhalt.de/call/flag${i}aaa`,
        kind: 'hidden',
      })),
    }));
    await expect(service.groupFlags()).rejects.toMatchObject({ code: 'UPSTREAM_UNAVAILABLE' });
  });

  it('never loses the last successful flags to a failure', async () => {
    let down = false;
    const { service } = setup(() => {
      if (down) throw new StrapiRequestError('unavailable', 'down');
      return list([{ joinUrl: 'https://cloud.hs-anhalt.de/call/aaaa1111', kind: 'hidden' }]);
    }, 0);
    const first = await service.groupFlags();
    down = true;
    expect(await service.groupFlags()).toEqual(first);
  });
});

describe('CommunityService.guidelines', () => {
  const entry = (title: string) => ({
    data: { title, body: [{ type: 'paragraph', children: [{ type: 'text', text: 'Text' }] }] },
  });

  it('serves the published guidelines of the requested locale', async () => {
    const { service, get } = setup(() => entry('Guidelines'));
    const result = await service.guidelines(en);
    expect(result.data?.title).toBe('Guidelines');
    expect(result.translationFallback).toBe(false);
    expect(get.mock.calls[0]![0]).toBe('/api/community-guidelines');
    expect(get.mock.calls[0]![1]).toMatchObject({ locale: 'en' });
  });

  it('falls back to German when no English version is published', async () => {
    const { service } = setup((_path, query) => {
      if (query['locale'] === 'en') throw new StrapiRequestError('rejected', 'nf', 404);
      return entry('Regeln');
    });
    const result = await service.guidelines(en);
    expect(result.data?.title).toBe('Regeln');
    expect(result.translationFallback).toBe(true);
  });

  it('serves null when nothing is published', async () => {
    const { service } = setup(() => {
      throw new StrapiRequestError('rejected', 'nf', 404);
    });
    expect((await service.guidelines(de)).data).toBeNull();
  });

  it('keeps the last published guidelines when Strapi is down', async () => {
    let down = false;
    const { service } = setup(() => {
      if (down) throw new StrapiRequestError('unavailable', 'down');
      return entry('Regeln');
    }, 0);
    await service.guidelines(de);
    down = true;
    expect((await service.guidelines(de)).data?.title).toBe('Regeln');
  });
});
