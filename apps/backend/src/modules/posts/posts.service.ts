// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { localizedPoll, pollPopulate } from './post-poll';
import { Injectable } from '@nestjs/common';
import { TtlCache } from '../../common/cache/ttl-cache';
import { ApiError } from '../../common/errors/api-error';
import { LocaleResolution } from '../../common/locale/locale';
import { campusDayEnd, campusDayStart } from '../../common/time/campus-date';
import { isSlug } from '../../common/validation/slug';
import { LOCATION_POPULATE } from '../locations/location';
import {
  listAll,
  parseStrapiList,
  StrapiClient,
  StrapiListResponse,
  StrapiRequestError,
} from '../strapi/strapi.client';
import { mapChannel, mapPostDetail, mapPostListItem, mapTag } from './posts.mapper';
import { ChannelDto, PostDetailDto, PostListItemDto, TagDto } from './posts.types';
import { asString } from '../../common/util/coerce';

const CANONICAL_LOCALE = 'de';
const CANONICAL_RESOLUTION: LocaleResolution = {
  requestedLocale: CANONICAL_LOCALE,
  resolvedLocale: CANONICAL_LOCALE,
};
/** Above this filter size, intersect against the cached active catalogue before querying Strapi. */
const CATALOG_INTERSECT_THRESHOLD = 20;

/** The post slug's `maxLength` in the CMS schema. */
const MAX_POST_SLUG_LENGTH = 100;

type Raw = Record<string, unknown>;

export interface PostsQuery {
  channels: string[];
  /**
   * Distinguishes "?channels=" (present but empty -> deliberately no channels)
   * from an absent parameter (-> all active channels).
   */
  channelsParamPresent: boolean;
  tags: string[];
  /**
   * Distinguishes "?tags=" (present but empty -> deliberately no tags) from an
   * absent parameter (-> no tag filter at all).
   */
  tagsParamPresent: boolean;
  page: number;
  pageSize: number;
}

export interface EventsQuery {
  from: string;
  to: string;
  channels: string[];
  channelsParamPresent: boolean;
  page: number;
  pageSize: number;
}

export interface PaginationResult {
  page: number;
  pageSize: number;
  total: number;
  totalPages: number;
}

const CHANNELS_CACHE_TTL_MS = 60_000;
const TAGS_CACHE_TTL_MS = 60_000;

/**
 * Deliberately shorter than the catalogue TTLs above.
 *
 * A post list is filtered by a validity window (`validFrom`/`validUntil`)
 * evaluated against the moment of the request, so a cached page can hold a post
 * back — or keep it a moment too long — for at most this long. Half a minute is
 * short enough that nobody notices and long enough that a feed being scrolled by
 * many readers at once does not turn every scroll into a Strapi round-trip.
 */
const POSTS_CACHE_TTL_MS = 30_000;

/**
 * Strapi filter fragment: the post's publication window contains `now`.
 *
 * A post under embargo (`validFrom` in the future) or already withdrawn
 * (`validUntil` in the past) does not exist for a reader. This is the ONE
 * definition of that rule; every public read path — feed, event list and
 * detail — spreads it into its `$and`, so the routes cannot drift apart again.
 */
function validityFilter(now: string): Array<Record<string, unknown>> {
  return [
    { $or: [{ validFrom: { $null: true } }, { validFrom: { $lte: now } }] },
    { $or: [{ validUntil: { $null: true } }, { validUntil: { $gte: now } }] },
  ];
}

/** Strapi filter fragment: at least one of the post's channels is switched on. */
const ACTIVE_CHANNEL_FILTER = { isActive: { $eq: true } } as const;

@Injectable()
export class PostsService {
  // Channels change rarely; a short TTL cuts the per-request Strapi round-trip.
  private readonly channelsCache = new TtlCache<{
    data: ChannelDto[];
    translationFallback: boolean;
  }>(CHANNELS_CACHE_TTL_MS);

  // Tags are the same kind of editor-maintained catalogue as channels and get
  // the same treatment; they were simply missed when the cache was introduced.
  private readonly tagsCache = new TtlCache<{
    data: TagDto[];
    translationFallback: boolean;
  }>(TAGS_CACHE_TTL_MS);

  // Article details are cached with a short TTL so repeat reads of the same
  // article do not issue duplicate requests to Strapi.
  private readonly postDetailCache = new TtlCache<{
    data: PostDetailDto;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }>(CHANNELS_CACHE_TTL_MS);

  // The feed is the most-requested route of this API — an endless list that
  // every reader pages through — and it was the only read model here that still
  // went to Strapi on every single request, twice per request in English. The
  // key covers every input that changes the answer; the cache's own capacity
  // bound is what keeps a key derived from the query string from deciding how
  // much memory this process holds.
  private readonly postsListCache = new TtlCache<{
    data: PostListItemDto[];
    pagination: PaginationResult;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }>(POSTS_CACHE_TTL_MS);

  // Same reasoning, for the event list the calendar screen loads per month.
  private readonly eventsCache = new TtlCache<{
    data: PostListItemDto[];
    pagination: PaginationResult;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }>(POSTS_CACHE_TTL_MS);

  // Short bounded negative cache for missing post slugs so repeated probes or
  // engagement writes for nonexistent slugs do not amplify live Strapi reads.
  private readonly missingPostCache = new TtlCache<true>(15_000, 128);

  constructor(private readonly strapi: StrapiClient) {}

  /**
   * Cache key for a list query.
   *
   * Slugs are deduplicated and sorted because `?channels=a,b` and `?channels=b,a`
   * ask Strapi the same `$in` question and must not occupy two entries. JSON
   * encoding keeps every list unambiguously separated.
   */
  private static listKey(parts: Array<string | number | boolean>, ...slugs: string[][]): string {
    return JSON.stringify([parts, ...slugs.map((list) => [...new Set(list)].sort())]);
  }

  private async fetch(path: string, query: Record<string, unknown>): Promise<Raw[]> {
    try {
      return parseStrapiList(await this.strapi.get<unknown>(path, query)).data;
    } catch (error) {
      throw PostsService.toApiError(error);
    }
  }

  /** The whole catalogue at [path], however many Strapi pages it spans. */
  private async fetchAll(path: string, query: Record<string, unknown>): Promise<Raw[]> {
    try {
      return await listAll(this.strapi, path, query);
    } catch (error) {
      throw PostsService.toApiError(error);
    }
  }

  private async fetchWithMeta(
    path: string,
    query: Record<string, unknown>,
  ): Promise<StrapiListResponse<Raw>> {
    try {
      return parseStrapiList(await this.strapi.get<unknown>(path, query));
    } catch (error) {
      throw PostsService.toApiError(error);
    }
  }

  /**
   * A post is reachable only through an active channel — the detail route
   * applies {@link ACTIVE_CHANNEL_FILTER} — so naming a channel explicitly
   * must not bring back posts of a deactivated one: the feed would link to a
   * detail that answers 404.
   */
  private static channelFilter(channels: string[]): Record<string, unknown> {
    return channels.length > 0
      ? { slug: { $in: channels }, ...ACTIVE_CHANNEL_FILTER }
      : ACTIVE_CHANNEL_FILTER;
  }

  /**
   * Intersects large channel filter lists against the cached active catalogue.
   * Drops nonexistent slugs before building a Strapi URL (stopping 431 URL
   * explosion and fake-slug cache busting), and collapses a full-catalogue
   * selection to `null` (all active channels).
   */
  private async intersectActiveChannels(channels: string[]): Promise<string[] | null> {
    if (channels.length === 0) return null;
    const cached = this.channelsCache.peek(CANONICAL_LOCALE);
    if (!cached && channels.length <= CATALOG_INTERSECT_THRESHOLD) {
      return channels;
    }
    const active = cached ?? (await this.getChannels(CANONICAL_RESOLUTION));
    const activeSet = new Set(active.data.map((entry) => entry.slug));
    const matched = channels.filter((slug) => activeSet.has(slug));
    if (matched.length > 0 && matched.length === activeSet.size) {
      return null;
    }
    return matched;
  }

  private async intersectActiveTags(tags: string[]): Promise<string[] | null> {
    if (tags.length === 0) return null;
    const cached = this.tagsCache.peek(CANONICAL_LOCALE);
    if (!cached && tags.length <= CATALOG_INTERSECT_THRESHOLD) {
      return tags;
    }
    const active = cached ?? (await this.getTags(CANONICAL_RESOLUTION));
    const activeSet = new Set(active.data.map((entry) => entry.slug));
    const matched = tags.filter((slug) => activeSet.has(slug));
    return matched;
  }

  private static toApiError(error: unknown): ApiError {
    if (error instanceof StrapiRequestError) {
      return new ApiError(error.kind === 'timeout' ? 'UPSTREAM_TIMEOUT' : 'UPSTREAM_UNAVAILABLE');
    }
    if (error instanceof ApiError) {
      return error;
    }
    return new ApiError('UPSTREAM_UNAVAILABLE');
  }

  /** Indexes documents by their stable, non-localised slug. */
  private static bySlug(entries: Raw[]): Map<string, Raw> {
    const map = new Map<string, Raw>();
    for (const entry of entries) {
      const slug = entry['slug'];
      if (typeof slug === 'string' && slug.length > 0 && !map.has(slug)) {
        map.set(slug, entry);
      }
    }
    return map;
  }

  async getChannels(locale: LocaleResolution): Promise<{
    data: ChannelDto[];
    translationFallback: boolean;
  }> {
    return this.channelsCache.getOrSet(locale.resolvedLocale, () => this.fetchChannels(locale));
  }

  private async fetchChannels(locale: LocaleResolution): Promise<{
    data: ChannelDto[];
    translationFallback: boolean;
  }> {
    const baseQuery = {
      filters: { isActive: { $eq: true } },
      sort: ['sortOrder:asc', 'name:asc'],
      populate: { publicCalendar: { fields: ['slug'] }, location: LOCATION_POPULATE },
    };

    const needsTranslation = locale.resolvedLocale !== CANONICAL_LOCALE;
    const [canonical, translatedRaw] = await Promise.all([
      this.fetchAll('/api/channels', { ...baseQuery, locale: CANONICAL_LOCALE }),
      needsTranslation
        ? this.fetchAll('/api/channels', { ...baseQuery, locale: locale.resolvedLocale })
        : Promise.resolve<Raw[]>([]),
    ]);

    const translated = needsTranslation
      ? PostsService.bySlug(translatedRaw)
      : new Map<string, Raw>();

    let fallbackUsed = false;
    const data = canonical.map((raw) => {
      const slug = asString(raw['slug']);
      const localised = translated.get(slug);
      // The channel name is a proper name and deliberately shared. Only a
      // missing translated description constitutes a language fallback.
      if (
        locale.resolvedLocale !== CANONICAL_LOCALE &&
        !localised &&
        asString(raw['description']).length > 0
      ) {
        fallbackUsed = true;
      }
      return mapChannel(
        localised
          ? {
              ...raw,
              ...localised,
              slug: raw['slug'],
              name: raw['name'],
              colorHex: raw['colorHex'],
              sortOrder: raw['sortOrder'],
              defaultSubscribed: raw['defaultSubscribed'],
              publicCalendar: raw['publicCalendar'],
              location: raw['location'],
            }
          : raw,
      );
    });

    data.sort((a, b) => a.sortOrder - b.sortOrder || a.name.localeCompare(b.name));

    return { data, translationFallback: fallbackUsed };
  }

  async getTags(locale: LocaleResolution): Promise<{
    data: TagDto[];
    translationFallback: boolean;
  }> {
    return this.tagsCache.getOrSet(locale.resolvedLocale, () => this.fetchTags(locale));
  }

  private async fetchTags(locale: LocaleResolution): Promise<{
    data: TagDto[];
    translationFallback: boolean;
  }> {
    const baseQuery = {
      filters: { isActive: { $eq: true } },
      sort: ['name:asc', 'slug:asc'],
    };

    // The translated catalogue does not depend on the canonical one, so waiting
    // for the first before starting the second only doubled the latency —
    // getChannels() right above already does it this way.
    const needsTranslation = locale.resolvedLocale !== CANONICAL_LOCALE;
    const [canonical, translatedRaw] = await Promise.all([
      this.fetchAll('/api/tags', { ...baseQuery, locale: CANONICAL_LOCALE }),
      needsTranslation
        ? this.fetchAll('/api/tags', { ...baseQuery, locale: locale.resolvedLocale })
        : Promise.resolve<Raw[]>([]),
    ]);

    const translated = needsTranslation
      ? PostsService.bySlug(translatedRaw)
      : new Map<string, Raw>();

    let fallbackUsed = false;
    const data = canonical.map((raw) => {
      const slug = asString(raw['slug']);
      const localised = translated.get(slug);
      if (locale.resolvedLocale !== CANONICAL_LOCALE && !localised) {
        fallbackUsed = true;
      }
      return mapTag(localised ?? raw);
    });

    data.sort((a, b) => a.name.localeCompare(b.name) || a.slug.localeCompare(b.slug));

    return { data, translationFallback: fallbackUsed };
  }

  async getPosts(
    locale: LocaleResolution,
    query: PostsQuery,
  ): Promise<{
    data: PostListItemDto[];
    pagination: PaginationResult;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }> {
    const key = PostsService.listKey(
      [
        locale.resolvedLocale,
        query.page,
        query.pageSize,
        query.channelsParamPresent,
        query.tagsParamPresent,
      ],
      query.channels,
      query.tags,
    );
    return this.postsListCache.getOrSet(key, () => this.fetchPosts(locale, query));
  }

  private async fetchPosts(
    locale: LocaleResolution,
    query: PostsQuery,
  ): Promise<{
    data: PostListItemDto[];
    pagination: PaginationResult;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }> {
    if (
      (query.channelsParamPresent && query.channels.length === 0) ||
      (query.tagsParamPresent && query.tags.length === 0)
    ) {
      return {
        data: [],
        pagination: { page: query.page, pageSize: query.pageSize, total: 0, totalPages: 0 },
        translationFallback: false,
        droppedBlockTypes: [],
      };
    }

    const effectiveChannels = await this.intersectActiveChannels(query.channels);
    const effectiveTags = await this.intersectActiveTags(query.tags);
    if (
      (query.channels.length > 0 && effectiveChannels !== null && effectiveChannels.length === 0) ||
      (query.tags.length > 0 && effectiveTags !== null && effectiveTags.length === 0)
    ) {
      return {
        data: [],
        pagination: { page: query.page, pageSize: query.pageSize, total: 0, totalPages: 0 },
        translationFallback: false,
        droppedBlockTypes: [],
      };
    }

    const filters: Record<string, unknown> = {
      $and: validityFilter(new Date().toISOString()),
    };

    filters['channels'] = PostsService.channelFilter(effectiveChannels ?? []);

    if (effectiveTags !== null && effectiveTags.length > 0) {
      filters['tag'] = { slug: { $in: effectiveTags }, isActive: { $eq: true } };
    }

    const baseQuery = {
      filters,
      sort: ['publishedAt:desc', 'slug:asc'],
      populate: {
        tag: { fields: ['slug', 'name'] },
        primaryChannel: { fields: ['slug', 'name', 'colorHex'] },
        channels: { fields: ['slug', 'name', 'colorHex'] },
        heroImage: { fields: ['url', 'alternativeText', 'width', 'height'] },
        poll: pollPopulate,
      },
      pagination: { page: query.page, pageSize: query.pageSize },
    };

    const canonical = await this.fetchWithMeta('/api/posts', {
      ...baseQuery,
      locale: CANONICAL_LOCALE,
    });

    const unique = [...PostsService.bySlug(canonical.data).values()];

    let translated = new Map<string, Raw>();
    if (locale.resolvedLocale !== CANONICAL_LOCALE && unique.length > 0) {
      translated = PostsService.bySlug(
        await this.fetch('/api/posts', {
          filters: { slug: { $in: unique.map((entry) => asString(entry['slug'])) } },
          populate: baseQuery.populate,
          pagination: { pageSize: unique.length },
          locale: locale.resolvedLocale,
        }),
      );
    }

    let fallbackUsed = false;
    const dropped = new Set<string>();

    const data: PostListItemDto[] = [];
    for (const raw of unique) {
      const slug = asString(raw['slug']);
      const localised = translated.get(slug);
      if (locale.resolvedLocale !== CANONICAL_LOCALE) {
        fallbackUsed =
          fallbackUsed ||
          !localised ||
          PostsService.singleRelationTranslationMissing(raw['tag'], localised?.['tag'], 'name');
      }
      const mapped = mapPostListItem(
        localised ? { ...raw, ...localised, ...PostsService.sharedFields(raw, localised) } : raw,
      );
      for (const type of mapped.droppedBlockTypes) {
        dropped.add(type);
      }
      if (mapped.item) {
        data.push(mapped.item);
      }
    }

    data.sort(
      (a, b) =>
        (b.publishedAt ?? '').localeCompare(a.publishedAt ?? '') || a.slug.localeCompare(b.slug),
    );

    const upstream = canonical.meta?.pagination;
    const total = upstream?.total ?? data.length;
    const pageSize = upstream?.pageSize ?? query.pageSize;

    return {
      data,
      pagination: {
        page: upstream?.page ?? query.page,
        pageSize,
        total,
        totalPages: upstream?.pageCount ?? Math.ceil(total / Math.max(pageSize, 1)),
      },
      translationFallback: fallbackUsed,
      droppedBlockTypes: [...dropped].sort(),
    };
  }

  async getEvents(
    locale: LocaleResolution,
    query: EventsQuery,
  ): Promise<{
    data: PostListItemDto[];
    pagination: PaginationResult;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }> {
    const key = PostsService.listKey(
      [
        locale.resolvedLocale,
        query.from,
        query.to,
        query.page,
        query.pageSize,
        query.channelsParamPresent,
      ],
      query.channels,
    );
    return this.eventsCache.getOrSet(key, () => this.fetchEvents(locale, query));
  }

  private async fetchEvents(
    locale: LocaleResolution,
    query: EventsQuery,
  ): Promise<{
    data: PostListItemDto[];
    pagination: PaginationResult;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }> {
    if (query.channelsParamPresent && query.channels.length === 0) {
      return {
        data: [],
        pagination: { page: query.page, pageSize: query.pageSize, total: 0, totalPages: 0 },
        translationFallback: false,
        droppedBlockTypes: [],
      };
    }

    const effectiveChannels = await this.intersectActiveChannels(query.channels);
    if (query.channels.length > 0 && effectiveChannels !== null && effectiveChannels.length === 0) {
      return {
        data: [],
        pagination: { page: query.page, pageSize: query.pageSize, total: 0, totalPages: 0 },
        translationFallback: false,
        droppedBlockTypes: [],
      };
    }

    // `from` and `to` are Europe/Berlin days, not UTC days.
    const fromDate = campusDayStart(query.from).toISOString();
    const toDate = campusDayEnd(query.to).toISOString();

    const filters: Record<string, unknown> = {
      tag: { slug: { $eq: 'event' }, isActive: { $eq: true } },
      $and: [
        ...validityFilter(new Date().toISOString()),
        { eventStart: { $lte: toDate } },
        {
          $or: [
            { eventEnd: { $gte: fromDate } },
            { $and: [{ eventEnd: { $null: true } }, { eventStart: { $gte: fromDate } }] },
          ],
        },
      ],
    };

    filters['channels'] = PostsService.channelFilter(effectiveChannels ?? []);

    const baseQuery = {
      filters,
      sort: ['eventStart:asc', 'slug:asc'],
      populate: {
        tag: { fields: ['slug', 'name'] },
        primaryChannel: { fields: ['slug', 'name', 'colorHex'] },
        channels: { fields: ['slug', 'name', 'colorHex'] },
        heroImage: { fields: ['url', 'alternativeText', 'width', 'height'] },
        poll: pollPopulate,
      },
      pagination: { page: query.page, pageSize: query.pageSize },
    };

    const canonical = await this.fetchWithMeta('/api/posts', {
      ...baseQuery,
      locale: CANONICAL_LOCALE,
    });

    const unique = [...PostsService.bySlug(canonical.data).values()];

    let translated = new Map<string, Raw>();
    if (locale.resolvedLocale !== CANONICAL_LOCALE && unique.length > 0) {
      translated = PostsService.bySlug(
        await this.fetch('/api/posts', {
          filters: { slug: { $in: unique.map((entry) => asString(entry['slug'])) } },
          populate: baseQuery.populate,
          pagination: { pageSize: unique.length },
          locale: locale.resolvedLocale,
        }),
      );
    }

    let fallbackUsed = false;
    const dropped = new Set<string>();

    const data: PostListItemDto[] = [];
    for (const raw of unique) {
      const slug = asString(raw['slug']);
      const localised = translated.get(slug);
      if (locale.resolvedLocale !== CANONICAL_LOCALE) {
        fallbackUsed =
          fallbackUsed ||
          !localised ||
          PostsService.singleRelationTranslationMissing(raw['tag'], localised?.['tag'], 'name');
      }
      const mapped = mapPostListItem(
        localised ? { ...raw, ...localised, ...PostsService.sharedFields(raw, localised) } : raw,
      );
      for (const type of mapped.droppedBlockTypes) {
        dropped.add(type);
      }
      if (mapped.item) {
        data.push(mapped.item);
      }
    }

    data.sort(
      (a, b) =>
        (a.eventStart ?? '').localeCompare(b.eventStart ?? '') || a.slug.localeCompare(b.slug),
    );

    const upstream = canonical.meta?.pagination;
    const total = upstream?.total ?? data.length;
    const pageSize = upstream?.pageSize ?? query.pageSize;

    return {
      data,
      pagination: {
        page: upstream?.page ?? query.page,
        pageSize,
        total,
        totalPages: upstream?.pageCount ?? Math.ceil(total / Math.max(pageSize, 1)),
      },
      translationFallback: fallbackUsed,
      droppedBlockTypes: [...dropped].sort(),
    };
  }

  async getPostBySlug(
    locale: LocaleResolution,
    slug: string,
  ): Promise<{
    data: PostDetailDto;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }> {
    if (!isSlug(slug, MAX_POST_SLUG_LENGTH)) {
      throw new ApiError('POST_NOT_FOUND', locale.resolvedLocale);
    }
    const key = `${locale.resolvedLocale}:${slug}`;
    if (this.missingPostCache.has(key)) {
      throw new ApiError('POST_NOT_FOUND', locale.resolvedLocale);
    }
    try {
      return await this.postDetailCache.getOrSet(key, () => this.fetchPostBySlug(locale, slug));
    } catch (error) {
      if (error instanceof ApiError && error.code === 'POST_NOT_FOUND') {
        this.missingPostCache.set(key, true);
      }
      throw error;
    }
  }

  private async fetchPostBySlug(
    locale: LocaleResolution,
    slug: string,
  ): Promise<{
    data: PostDetailDto;
    translationFallback: boolean;
    droppedBlockTypes: string[];
  }> {
    const populate = {
      tag: { fields: ['slug', 'name'] },
      primaryChannel: { fields: ['slug', 'name', 'colorHex'] },
      channels: { fields: ['slug', 'name', 'colorHex'] },
      heroImage: { fields: ['url', 'alternativeText', 'width', 'height'] },
      poll: pollPopulate,
    };

    // Same visibility rules as the feed: a slug alone must not reach a post
    // under embargo, a withdrawn one, or one whose channels are all switched
    // off. Visibility is enforced on the canonical `de` read; the translated
    // overlay is fetched by slug only because Strapi 5 relations are locale-scoped.
    const filters = {
      slug: { $eq: slug },
      channels: ACTIVE_CHANNEL_FILTER,
      $and: validityFilter(new Date().toISOString()),
    };

    const needsTranslation = locale.resolvedLocale !== CANONICAL_LOCALE;
    const [canonical, translated] = await Promise.all([
      this.fetch('/api/posts', {
        filters,
        populate,
        pagination: { pageSize: 1 },
        locale: CANONICAL_LOCALE,
      }),
      needsTranslation
        ? this.fetch('/api/posts', {
            filters: { slug: { $eq: slug } },
            populate,
            pagination: { pageSize: 1 },
            locale: locale.resolvedLocale,
          })
        : Promise.resolve<Raw[]>([]),
    ]);

    const base = canonical[0];
    if (!base) {
      throw new ApiError('POST_NOT_FOUND', locale.resolvedLocale);
    }

    const localised: Raw | undefined = needsTranslation ? translated[0] : undefined;

    const merged = localised
      ? { ...base, ...localised, ...PostsService.sharedFields(base, localised) }
      : base;

    const { post, droppedBlockTypes } = mapPostDetail(merged);
    if (!post) {
      throw new ApiError('POST_NOT_FOUND', locale.resolvedLocale);
    }

    return {
      data: post,
      translationFallback:
        locale.resolvedLocale !== CANONICAL_LOCALE &&
        (!localised ||
          PostsService.singleRelationTranslationMissing(base['tag'], localised?.['tag'], 'name')),
      droppedBlockTypes,
    };
  }

  private static singleRelationTranslationMissing(
    canonicalValue: unknown,
    localisedValue: unknown,
    field: string,
  ): boolean {
    if (typeof canonicalValue !== 'object' || canonicalValue === null) return false;
    const cRaw = canonicalValue as Raw;
    const lRaw =
      typeof localisedValue === 'object' && localisedValue !== null
        ? (localisedValue as Raw)
        : null;
    return asString(cRaw[field]).length > 0 && asString(lRaw?.[field]).length === 0;
  }

  private static overlaySingleRelation(
    canonicalValue: unknown,
    localisedValue: unknown,
    field: string,
  ): unknown {
    if (typeof canonicalValue !== 'object' || canonicalValue === null) return canonicalValue;
    const cRaw = canonicalValue as Raw;
    const lRaw =
      typeof localisedValue === 'object' && localisedValue !== null
        ? (localisedValue as Raw)
        : null;
    if (!lRaw || !asString(lRaw[field])) return cRaw;
    return { ...cRaw, [field]: lRaw[field] };
  }

  private static sharedFields(canonical: Raw, localised: Raw): Raw {
    return {
      slug: canonical['slug'],
      publishedAt: canonical['publishedAt'],
      heroImage: canonical['heroImage'],
      primaryChannel: canonical['primaryChannel'],
      channels: canonical['channels'],
      tag: PostsService.overlaySingleRelation(canonical['tag'], localised['tag'], 'name'),
      sourceUrl: canonical['sourceUrl'],
      eventStart: canonical['eventStart'],
      eventEnd: canonical['eventEnd'],
      eventAllDay: canonical['eventAllDay'],
      poll: localizedPoll(canonical['poll'], localised['poll']),
    };
  }
}
