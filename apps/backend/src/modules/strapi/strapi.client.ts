import { Inject, Injectable } from '@nestjs/common';
import { z } from 'zod';
import { BodyTooLargeError, readBoundedText, releaseBody } from '../../common/http/bounded-body';
import { ENV } from '../../config/app-config.module';
import { Env } from '../../config/env.schema';

/**
 * The ONLY way this codebase talks to Strapi.
 *
 * Architectural boundary (docs/architecture.md, G2): editorial content is read
 * over Strapi's REST API with a server-side read-only token. There is no direct
 * database access to Strapi's tables and no shared Prisma connection.
 *
 * The base URL is never a source constant — it comes from STRAPI_BASE_URL, so
 * switching DEV/PROD is purely an environment change.
 */

/**
 * - `timeout` / `unavailable`: transient — no answer in time, a broken
 *   connection, a 5xx or a 429. The only kinds that are retried.
 * - `unauthorized`: 401/403, the read-only token is missing or under-scoped.
 * - `rejected`: any other deterministic refusal — a 4xx or a redirect this
 *   client never follows. Asking again would get the same answer.
 * - `malformed`: an answer arrived but cannot be used.
 */
export type StrapiErrorKind = 'timeout' | 'unauthorized' | 'rejected' | 'unavailable' | 'malformed';

export class StrapiRequestError extends Error {
  constructor(
    public readonly kind: StrapiErrorKind,
    message: string,
    public readonly status?: number,
  ) {
    super(message);
    this.name = 'StrapiRequestError';
  }
}

/** Strapi 5 list response. Deliberately kept internal to this module. */
export interface StrapiListResponse<T> {
  data: T[];
  meta?: {
    pagination?: { page: number; pageSize: number; pageCount: number; total: number };
  };
}

/**
 * The envelope of a Strapi list answer. Entries stay open records: each
 * module validates its own fields when it maps them.
 */
const strapiListSchema = z.object({
  data: z.array(z.record(z.string(), z.unknown())),
  meta: z
    .object({
      pagination: z
        .object({
          page: z.number(),
          pageSize: z.number(),
          pageCount: z.number(),
          total: z.number(),
        })
        .optional(),
    })
    .optional(),
});

/**
 * Validates a Strapi list answer before anything reads it (AGENTS.md §4).
 *
 * A 200 without a `data` list is not an empty result: read as one, it would be
 * cached and served as "no posts" or "no rooms". It is reported as a
 * `malformed` answer instead, which every caller maps to UPSTREAM_UNAVAILABLE.
 */
export function parseStrapiList(body: unknown): StrapiListResponse<Record<string, unknown>> {
  const parsed = strapiListSchema.safeParse(body);
  if (!parsed.success) {
    throw new StrapiRequestError('malformed', 'Strapi returned an unexpected list envelope');
  }
  return parsed.data;
}

/**
 * Strapi's query syntax nests arbitrarily — `$and` and `$or` take arrays of
 * filter objects — so the value type stays open and the encoder handles the
 * shapes structurally.
 */
export type StrapiQuery = Record<string, unknown>;

/**
 * Stringifies a query leaf. Objects and arrays are handled structurally by
 * the encoder before reaching here, so anything left is a primitive; this
 * keeps an accidental object from being serialised as '[object Object]'.
 */
function stringifyPrimitive(value: unknown): string {
  if (typeof value === 'string') return value;
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  return '';
}

@Injectable()
export class StrapiClient {
  private readonly baseUrl: string;

  /**
   * Largest editorial payload this client will buffer.
   *
   * Every other upstream client in this codebase declares a byte limit and
   * enforces it WHILE reading (see common/http/bounded-body.ts); this one used
   * `response.json()`, which has no bound at all — the only limit left was the
   * memory the process happens to have. The CMS is our own service, but it sits
   * behind a URL that comes from the environment and it is reached over plain
   * HTTP inside the deployment network, so "it is trusted" is a statement about
   * intent rather than about what can arrive on the socket.
   *
   * The bound is generous on purpose: `pageSize` is capped at 50 and the room
   * catalogue is small, so the largest real answer is orders of magnitude below
   * this. Anything above it is a fault, not a page of posts.
   */
  static readonly maxResponseBytes = 16 * 1024 * 1024;

  /**
   * Hard ceiling on simultaneous outbound Strapi reads so cache-busting bursts
   * cannot exhaust sockets or overwhelm the single CMS container.
   */
  static readonly maxConcurrentRequests = 32;

  /** Hard ceiling on encoded upstream URL length, staying below Strapi's head limit. */
  static readonly maxUrlLength = 60 * 1024;

  private activeRequests = 0;

  constructor(@Inject(ENV) private readonly env: Env) {
    // Normalise once so callers never worry about a trailing slash.
    this.baseUrl = env.STRAPI_BASE_URL.replace(/\/+$/, '');
  }

  get isConfigured(): boolean {
    return this.env.STRAPI_API_TOKEN.length > 0;
  }

  /**
   * Flattens a nested query object into Strapi's bracket syntax,
   * e.g. `{ filters: { slug: { $eq: 'x' } } }` -> `filters[slug][$eq]=x`.
   */
  private static encodeQuery(query: StrapiQuery, prefix = ''): string[] {
    const parts: string[] = [];

    for (const [key, value] of Object.entries(query)) {
      if (value === undefined) {
        continue;
      }
      const path = prefix ? `${prefix}[${key}]` : key;

      if (Array.isArray(value)) {
        value.forEach((entry, index) => {
          const indexedPath = `${path}[${index}]`;
          if (entry !== null && typeof entry === 'object') {
            // e.g. filters[$and][0][validFrom][$null]=true
            parts.push(...StrapiClient.encodeQuery(entry as StrapiQuery, indexedPath));
          } else {
            parts.push(`${encodeURIComponent(indexedPath)}=${encodeURIComponent(String(entry))}`);
          }
        });
      } else if (value !== null && typeof value === 'object') {
        parts.push(...StrapiClient.encodeQuery(value as StrapiQuery, path));
      } else {
        parts.push(`${encodeURIComponent(path)}=${encodeURIComponent(stringifyPrimitive(value))}`);
      }
    }

    return parts;
  }

  private buildUrl(path: string, query?: StrapiQuery): string {
    const normalisedPath = path.startsWith('/') ? path : `/${path}`;
    const queryString = query ? StrapiClient.encodeQuery(query).join('&') : '';
    return `${this.baseUrl}${normalisedPath}${queryString ? `?${queryString}` : ''}`;
  }

  /**
   * Performs a GET with a hard timeout and bounded retries.
   *
   * Only timeouts, transport failures, 5xx and 429 responses are retried; a
   * 4xx or a refused redirect is a deterministic answer and retrying it would
   * just add load and latency.
   */
  async get<T>(path: string, query?: StrapiQuery): Promise<T> {
    const url = this.buildUrl(path, query);
    if (url.length > StrapiClient.maxUrlLength) {
      throw new StrapiRequestError('rejected', 'Strapi query exceeds maximum URL length');
    }
    if (this.activeRequests >= StrapiClient.maxConcurrentRequests) {
      throw new StrapiRequestError('unavailable', 'Strapi request concurrency limit reached');
    }
    this.activeRequests += 1;
    try {
      return await this.getWithRetries<T>(url);
    } finally {
      this.activeRequests -= 1;
    }
  }

  private async getWithRetries<T>(url: string): Promise<T> {
    const attempts = this.env.STRAPI_RETRY_ATTEMPTS + 1;

    let lastError: StrapiRequestError = new StrapiRequestError(
      'unavailable',
      'Strapi request was never attempted',
    );

    for (let attempt = 1; attempt <= attempts; attempt += 1) {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), this.env.STRAPI_TIMEOUT_MS);
      let response: Response | undefined;

      try {
        response = await fetch(url, {
          method: 'GET',
          signal: controller.signal,
          headers: {
            Accept: 'application/json',
            ...(this.isConfigured ? { Authorization: `Bearer ${this.env.STRAPI_API_TOKEN}` } : {}),
          },
          // Same stance the media path already takes towards this very
          // upstream: a redirect could point anywhere, and STRAPI_BASE_URL —
          // not the CMS's answer — decides which host this token is sent to.
          redirect: 'error',
        });

        if (response.status === 401 || response.status === 403) {
          // Not retryable and a real operational problem — the token is missing
          // or lacks the read scope.
          throw new StrapiRequestError(
            'unauthorized',
            'Strapi rejected the read-only token',
            response.status,
          );
        }

        if (!response.ok) {
          // A 5xx or a 429 is the CMS saying "not now"; every other status is
          // the same answer on the next attempt.
          const transient = response.status >= 500 || response.status === 429;
          throw new StrapiRequestError(
            transient ? 'unavailable' : 'rejected',
            `Strapi responded with status ${response.status}`,
            response.status,
          );
        }

        // Read with the cap enforced as the bytes arrive, then parse. A limit
        // checked after `response.json()` would not be a limit: by then the
        // whole body is already on the heap.
        let body: string;
        try {
          body = await readBoundedText(response, StrapiClient.maxResponseBytes);
        } catch (error) {
          if (error instanceof BodyTooLargeError) {
            throw new StrapiRequestError('malformed', 'Strapi returned an oversized body');
          }
          throw error;
        }

        try {
          return JSON.parse(body) as T;
        } catch {
          throw new StrapiRequestError('malformed', 'Strapi returned a non-JSON body');
        }
      } catch (error) {
        if (response) await releaseBody(response);
        lastError = this.toStrapiError(error);

        const retryable = lastError.kind === 'timeout' || lastError.kind === 'unavailable';
        if (!retryable || attempt === attempts) {
          break;
        }

        // Exponential backoff: 200ms, 400ms, 800ms …
        await new Promise((resolve) => setTimeout(resolve, 200 * 2 ** (attempt - 1)));
      } finally {
        clearTimeout(timer);
      }
    }
    throw lastError;
  }

  private toStrapiError(error: unknown): StrapiRequestError {
    if (error instanceof StrapiRequestError) {
      return error;
    }
    if (error instanceof Error && error.name === 'AbortError') {
      return new StrapiRequestError('timeout', 'Strapi request timed out');
    }
    if (StrapiClient.isRefusedRedirect(error)) {
      return new StrapiRequestError('rejected', 'Strapi answered with a redirect');
    }
    return new StrapiRequestError('unavailable', 'Strapi is unreachable');
  }

  /**
   * `redirect: 'error'` makes Node's fetch reject with a generic
   * `TypeError('fetch failed')` whose `cause` names the redirect — the same
   * error type a refused connection produces, so only the cause tells them
   * apart. Checked structurally rather than with `instanceof`, because the
   * error is created in the runtime's own realm.
   */
  private static isRefusedRedirect(error: unknown): boolean {
    const isRedirectMessage = (value: unknown): boolean =>
      typeof value === 'object' &&
      value !== null &&
      (value as { message?: unknown }).message === 'unexpected redirect';
    return (
      isRedirectMessage(error) ||
      (typeof error === 'object' &&
        error !== null &&
        isRedirectMessage((error as { cause?: unknown }).cause))
    );
  }

  /** Bounded connectivity probe used by /health/ready. */
  async probe(timeoutMs: number): Promise<void> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    let response: Response | undefined;
    try {
      response = await fetch(`${this.baseUrl}/_health`, {
        method: 'GET',
        signal: controller.signal,
        // Same reason as the read path above, and it was missed here at first:
        // following a redirect would let the answer decide which host actually
        // reports "ready". /health/ready would then call Strapi healthy on the
        // strength of a 200 from somewhere else entirely.
        redirect: 'error',
      });
      if (!response.ok) {
        throw new StrapiRequestError(
          'unavailable',
          `Strapi health endpoint returned ${response.status}`,
          response.status,
        );
      }
    } catch (error) {
      throw this.toStrapiError(error);
    } finally {
      if (response) await releaseBody(response);
      clearTimeout(timer);
    }
  }
}

/** Strapi's own page limit (`api.rest.maxLimit`); {@link listAll} reads in pages of it. */
export const STRAPI_LIST_PAGE_SIZE = 100;

/**
 * Most pages {@link listAll} reads: 2,000 catalogue entries, several times
 * what three locations need. A bound, not an expectation — beyond it the
 * catalogue is cut rather than read without end.
 */
export const STRAPI_MAX_LIST_PAGES = 20;

/**
 * Reads every entry of an editor-maintained catalogue, page by page.
 *
 * A single request returns at most {@link STRAPI_LIST_PAGE_SIZE} entries; a
 * catalogue that outgrew one page lost every entry after it without any
 * error. Each page is validated (AGENTS.md §4); a failed page fails the whole
 * read, so a partial catalogue is never cached as if it were complete.
 *
 * The same holds for a page that does not say how many there are: a full one
 * may have a successor, so it is refused as malformed. Only a short page is
 * known to be the last without that count.
 */
export async function listAll(
  strapi: Pick<StrapiClient, 'get'>,
  path: string,
  query: StrapiQuery,
): Promise<Record<string, unknown>[]> {
  const rows: Record<string, unknown>[] = [];
  for (let page = 1; page <= STRAPI_MAX_LIST_PAGES; page += 1) {
    const response = parseStrapiList(
      await strapi.get<unknown>(path, {
        ...query,
        pagination: { page, pageSize: STRAPI_LIST_PAGE_SIZE },
      }),
    );
    rows.push(...response.data);
    const pageCount = response.meta?.pagination?.pageCount;
    if (typeof pageCount !== 'number' || !Number.isInteger(pageCount)) {
      if (response.data.length < STRAPI_LIST_PAGE_SIZE) return rows;
      throw new StrapiRequestError(
        'malformed',
        'Strapi returned a full page without saying whether more follow',
      );
    }
    if (page >= pageCount) return rows;
  }
  return rows;
}
