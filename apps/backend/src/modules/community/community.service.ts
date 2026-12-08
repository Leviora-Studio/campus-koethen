// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { Inject, Injectable, Optional } from '@nestjs/common';
import { z } from 'zod';
import { TtlCache } from '../../common/cache/ttl-cache';
import { ApiError } from '../../common/errors/api-error';
import { Locale, LocaleResolution } from '../../common/locale/locale';
import { StrapiClient, StrapiRequestError } from '../strapi/strapi.client';
import { mapCategories, mapGroupFlags, mapGuidelines } from './community.strapi';
import {
  CommunityCategoryDto,
  CommunityGroupFlagsDto,
  CommunityGuidelinesDto,
} from './community.types';

/** Editorial lists that change rarely; a minute is plenty. */
export const COMMUNITY_CACHE_TTL_MS = 60_000;
export const COMMUNITY_CACHE_TTL = Symbol('COMMUNITY_CACHE_TTL');

const MAX_PAGES = 10;
const PAGE_SIZE = 100;

const pagedListSchema = z.object({
  data: z.array(z.unknown()),
  meta: z
    .object({
      pagination: z.object({ pageCount: z.number().int().min(0).max(100_000) }).optional(),
    })
    .optional(),
});

const singleSchema = z.object({ data: z.unknown() });

export interface CategoriesResult {
  data: CommunityCategoryDto[];
  translationFallback: boolean;
}

export interface GuidelinesResult {
  data: CommunityGuidelinesDto | null;
  translationFallback: boolean;
  droppedBlockTypes: string[];
}

/**
 * A read-through cache that also remembers the last successful value.
 *
 * Unlike the shared TtlCache, a failed or malformed Strapi answer does not
 * reach the app as an error once a value has been served: AGENTS.md §4 asks
 * that a failed read never erases the last good state. That is safe here —
 * unlike news lists, nothing in these answers carries a validity window that
 * stale data could get wrong — and the app relies on the hidden flags to keep
 * spam out of the directory during a CMS outage.
 */
class LastGoodCache<V> {
  private readonly fresh: TtlCache<V>;
  private readonly lastGood = new Map<string, V>();

  constructor(ttlMs: number) {
    this.fresh = new TtlCache<V>(ttlMs, 4);
  }

  async get(key: string, factory: () => Promise<V>): Promise<V> {
    try {
      return await this.fresh.getOrSet(key, async () => {
        const value = await factory();
        this.lastGood.set(key, value);
        return value;
      });
    } catch (error) {
      const previous = this.lastGood.get(key);
      if (previous !== undefined) return previous;
      throw error;
    }
  }
}

function upstreamError(error: unknown): ApiError {
  if (error instanceof StrapiRequestError && error.kind === 'timeout') {
    return new ApiError('UPSTREAM_TIMEOUT');
  }
  return new ApiError('UPSTREAM_UNAVAILABLE');
}

function isNotFound(error: unknown): boolean {
  return error instanceof StrapiRequestError && error.kind === 'rejected' && error.status === 404;
}

/**
 * Read model for /v1/community/*: categories, recommended/hidden flags and
 * the optional guidelines override of the Talk group directory. Strapi is read
 * over REST with the read-only token only.
 */
@Injectable()
export class CommunityService {
  private readonly categoryCache: LastGoodCache<CategoriesResult>;
  private readonly flagCache: LastGoodCache<CommunityGroupFlagsDto>;
  private readonly guidelinesCache: LastGoodCache<GuidelinesResult>;

  constructor(
    private readonly strapi: StrapiClient,
    @Optional() @Inject(COMMUNITY_CACHE_TTL) ttlMs: number = COMMUNITY_CACHE_TTL_MS,
  ) {
    this.categoryCache = new LastGoodCache(ttlMs);
    this.flagCache = new LastGoodCache(ttlMs);
    this.guidelinesCache = new LastGoodCache(ttlMs);
  }

  categories(locale: LocaleResolution): Promise<CategoriesResult> {
    const resolved = locale.resolvedLocale;
    return this.categoryCache.get(resolved, async () => {
      const canonical = await this.fetchAll('/api/community-categories', this.categoryQuery('de'));
      const translated =
        resolved === 'de'
          ? null
          : await this.fetchAll('/api/community-categories', this.categoryQuery(resolved));
      return mapCategories(canonical, translated);
    });
  }

  groupFlags(): Promise<CommunityGroupFlagsDto> {
    return this.flagCache.get('all', async () =>
      mapGroupFlags(
        await this.fetchAll('/api/community-group-flags', {
          fields: ['joinUrl', 'kind', 'sortOrder'],
          sort: ['sortOrder:asc', 'joinUrl:asc'],
        }),
      ),
    );
  }

  guidelines(locale: LocaleResolution): Promise<GuidelinesResult> {
    const resolved = locale.resolvedLocale;
    return this.guidelinesCache.get(resolved, async () => {
      const requested = await this.fetchSingle(resolved);
      if (requested !== null || resolved === 'de') {
        const mapped = mapGuidelines(requested);
        if (mapped.data !== null || resolved === 'de') {
          return { ...mapped, translationFallback: false };
        }
      }
      const german = mapGuidelines(await this.fetchSingle('de'));
      return { ...german, translationFallback: german.data !== null };
    });
  }

  private categoryQuery(locale: Locale): Record<string, unknown> {
    return {
      locale,
      filters: { isActive: { $eq: true } },
      fields: ['slug', 'name', 'isActive', 'sortOrder'],
      sort: ['sortOrder:asc', 'name:asc'],
    };
  }

  private async fetchAll(path: string, query: Record<string, unknown>): Promise<unknown[]> {
    const entries: unknown[] = [];
    for (let page = 1; page <= MAX_PAGES; page += 1) {
      let body: unknown;
      try {
        body = await this.strapi.get<unknown>(path, {
          ...query,
          pagination: { page, pageSize: PAGE_SIZE },
        });
      } catch (error) {
        throw upstreamError(error);
      }
      const parsed = pagedListSchema.safeParse(body);
      if (!parsed.success) throw new ApiError('UPSTREAM_UNAVAILABLE');
      entries.push(...parsed.data.data);
      const pageCount = parsed.data.meta?.pagination?.pageCount;
      // A full page without pagination metadata may have a successor; only a
      // short one is known to be the last.
      if (pageCount === undefined && parsed.data.data.length >= PAGE_SIZE) break;
      if (page >= (pageCount ?? 1)) return entries;
    }
    // Cut off by the page limit, or of unknown length: an incomplete list is
    // not a smaller list. A hidden group flag past the cut would fail open, so
    // the caller's last good answer stands instead.
    throw new ApiError('UPSTREAM_UNAVAILABLE');
  }

  /** The published single type of one locale, or null when there is none. */
  private async fetchSingle(locale: Locale): Promise<unknown> {
    let body: unknown;
    try {
      body = await this.strapi.get<unknown>('/api/community-guidelines', {
        locale,
        fields: ['title', 'body'],
      });
    } catch (error) {
      if (isNotFound(error)) return null;
      throw upstreamError(error);
    }
    const parsed = singleSchema.safeParse(body);
    if (!parsed.success) throw new ApiError('UPSTREAM_UNAVAILABLE');
    return parsed.data.data ?? null;
  }
}
