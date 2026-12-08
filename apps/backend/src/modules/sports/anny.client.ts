import { Inject, Injectable } from '@nestjs/common';
import { z } from 'zod';
import { BodyTooLargeError, readBoundedText, releaseBody } from '../../common/http/bounded-body';
import { ENV } from '../../config/app-config.module';
import { Env } from '../../config/env.schema';
import {
  ANNY_PAGE_SIZE,
  AnnyResource,
  AnnyService,
  resourcePageSchema,
  servicesResponseSchema,
} from './anny.schema';

/**
 * Read-only client for anny's public Customer API (docs/sports.md §3, §7).
 *
 * No token, no account, no write call. A catalogue is only returned when every
 * page of the list AND the services of every entry were loaded and validated;
 * anything less is an error, so the sync can never mistake a partial answer
 * for a shorter course list.
 */

export type AnnySourceErrorKind =
  'timeout' | 'network' | 'http' | 'rate_limited' | 'too_large' | 'malformed' | 'inconsistent';

/** Where the run stopped: the first list page, a later page, or the services. */
export type AnnyFetchPhase = 'list' | 'pages' | 'services';

export class AnnySourceError extends Error {
  constructor(
    public readonly kind: AnnySourceErrorKind,
    public readonly phase: AnnyFetchPhase,
    public readonly status?: number,
  ) {
    // Classified only. No upstream text, no URL.
    super(status === undefined ? kind : `${kind}_${status}`);
    this.name = 'AnnySourceError';
  }
}

export interface AnnyCatalog {
  resources: AnnyResource[];
  /** Services per resource slug. Holds an entry for every resource. */
  services: Map<string, AnnyService[]>;
}

/** The longest `Retry-After` the worker will honour before giving up. */
export const ANNY_MAX_RETRY_AFTER_MS = 60_000;

const ACCEPT = 'application/vnd.api+json';

class AttemptError extends Error {
  constructor(
    public readonly kind: AnnySourceErrorKind,
    public readonly status?: number,
    public readonly retryAfterMs?: number | null,
  ) {
    super(kind);
  }
}

/** Seconds or an HTTP date, as RFC 9110 allows. `null` when absent or unreadable. */
export function parseRetryAfter(value: string | null, now = Date.now()): number | null {
  if (value === null || value.trim() === '') return null;
  const trimmed = value.trim();
  if (/^\d+$/.test(trimmed)) return Number(trimmed) * 1000;
  const date = Date.parse(trimmed);
  return Number.isNaN(date) ? null : Math.max(0, date - now);
}

@Injectable()
export class AnnyClient {
  /** Replaceable in tests, so no test has to wait in real time. */
  sleep: (ms: number) => Promise<void> = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

  private requestCount = 0;

  constructor(@Inject(ENV) private readonly env: Env) {}

  async fetchCatalog(): Promise<AnnyCatalog> {
    this.requestCount = 0;
    const resources: AnnyResource[] = [];

    const first = await this.fetchPage(1, 'list');
    resources.push(...first.data);
    const lastPage = first.meta.page['last-page'];
    for (let page = 2; page <= lastPage; page += 1) {
      const next = await this.fetchPage(page, 'pages');
      if (next.meta.page['last-page'] !== lastPage) {
        throw new AnnySourceError('inconsistent', 'pages');
      }
      resources.push(...next.data);
    }

    // The list may shift between two page requests. A repeated or a missing
    // entry would then go unnoticed, so both are refused as an inconsistent
    // listing rather than stored.
    const ids = new Set(resources.map((resource) => resource.id));
    const slugs = new Set(resources.map((resource) => resource.slug));
    const total = first.meta.page.total;
    if (
      ids.size !== resources.length ||
      slugs.size !== resources.length ||
      (total !== undefined && total !== resources.length)
    ) {
      throw new AnnySourceError('inconsistent', 'pages');
    }

    const services = new Map<string, AnnyService[]>();
    for (const resource of resources) {
      services.set(resource.slug, await this.fetchServices(resource.slug));
    }

    return { resources, services };
  }

  private async fetchPage(page: number, phase: AnnyFetchPhase) {
    const url = this.url(
      `organizations/${encodeURIComponent(this.env.SPORTS_ORGANIZATION_SLUG)}/resources`,
    );
    url.searchParams.set('page[size]', String(ANNY_PAGE_SIZE));
    url.searchParams.set('page[number]', String(page));
    const result = await this.get(url, resourcePageSchema, phase);
    if (result.meta.page['current-page'] !== page) {
      throw new AnnySourceError('malformed', phase);
    }
    return result;
  }

  private async fetchServices(slug: string): Promise<AnnyService[]> {
    const url = this.url(`resources/${encodeURIComponent(slug)}/services`);
    return (await this.get(url, servicesResponseSchema, 'services')).data;
  }

  private url(path: string): URL {
    const base = this.env.SPORTS_SOURCE_BASE_URL.replace(/\/+$/, '');
    return new URL(`${base}/${path}`);
  }

  /** One logical request: spacing, retries and classification. */
  private async get<T extends z.ZodType>(
    url: URL,
    schema: T,
    phase: AnnyFetchPhase,
  ): Promise<z.output<T>> {
    const attempts = this.env.SPORTS_RETRY_ATTEMPTS + 1;
    let last = new AttemptError('network');

    for (let attempt = 1; attempt <= attempts; attempt += 1) {
      await this.space();
      try {
        return await this.attempt(url, schema);
      } catch (error) {
        last = error instanceof AttemptError ? error : new AttemptError('network');

        const retryable =
          last.kind === 'timeout' ||
          last.kind === 'network' ||
          last.kind === 'rate_limited' ||
          (last.kind === 'http' && (last.status ?? 500) >= 500);
        if (!retryable || attempt === attempts) break;

        let delay = 500 * 2 ** (attempt - 1);
        if (last.kind === 'rate_limited' && last.retryAfterMs != null) {
          // Asked to come back later than we are prepared to wait: stop here
          // rather than coming back sooner than the source asked.
          if (last.retryAfterMs > ANNY_MAX_RETRY_AFTER_MS) break;
          delay = Math.max(delay, last.retryAfterMs);
        }
        await this.sleep(delay);
      }
    }

    throw new AnnySourceError(last.kind, phase, last.status);
  }

  /** The configured gap before every request but the first of a run. */
  private async space(): Promise<void> {
    if (this.requestCount > 0 && this.env.SPORTS_REQUEST_SPACING_MS > 0) {
      await this.sleep(this.env.SPORTS_REQUEST_SPACING_MS);
    }
    this.requestCount += 1;
  }

  private async attempt<T extends z.ZodType>(url: URL, schema: T): Promise<z.output<T>> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.env.SPORTS_HTTP_TIMEOUT_MS);

    try {
      const response = await fetch(url, {
        method: 'GET',
        signal: controller.signal,
        headers: { Accept: ACCEPT, 'User-Agent': this.env.SPORTS_USER_AGENT },
        // The host is configuration. A redirect would let the source choose
        // another one, including one inside our own network.
        redirect: 'error',
      });

      if (response.status === 429) {
        await releaseBody(response);
        throw new AttemptError(
          'rate_limited',
          429,
          parseRetryAfter(response.headers.get('retry-after')),
        );
      }
      if (!response.ok) {
        await releaseBody(response);
        throw new AttemptError('http', response.status);
      }

      let body: string;
      try {
        body = await readBoundedText(response, this.env.SPORTS_MAX_RESPONSE_BYTES);
      } catch (error) {
        if (error instanceof BodyTooLargeError) throw new AttemptError('too_large');
        throw error;
      }

      let payload: unknown;
      try {
        payload = JSON.parse(body);
      } catch {
        throw new AttemptError('malformed');
      }

      const parsed = schema.safeParse(payload);
      if (!parsed.success) throw new AttemptError('malformed');
      return parsed.data;
    } catch (error) {
      if (error instanceof AttemptError) throw error;
      if (error instanceof Error && error.name === 'AbortError') {
        throw new AttemptError('timeout');
      }
      throw new AttemptError('network');
    } finally {
      clearTimeout(timer);
    }
  }
}
