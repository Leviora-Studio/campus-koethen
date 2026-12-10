import { Inject, Injectable } from '@nestjs/common';
import { BodyTooLargeError, readBoundedBytes, releaseBody } from '../../common/http/bounded-body';
import { ENV } from '../../config/app-config.module';
import { Env } from '../../config/env.schema';
import { matchesIfNoneMatch, parseIfNoneMatch } from './media.conditional';
import {
  canonicalAttachmentType,
  canonicalMediaType,
  hasAllowedMediaExtension,
  normaliseMediaPath,
} from './media.path';

export interface MediaFile {
  kind: 'file';
  body: Buffer;
  contentType: string;
  /** Strapi's own validator, forwarded so clients can revalidate cheaply. */
  etag: string | null;
}

/**
 * The upstream confirmed the client's copy is still current. No image bytes
 * were sent, and none were read.
 */
export interface MediaNotModified {
  kind: 'not-modified';
  etag: string | null;
}

export type MediaResult = MediaFile | MediaNotModified;

export type MediaFailure = 'not-found' | 'unsupported' | 'too-large' | 'unavailable' | 'timeout';

export class MediaError extends Error {
  constructor(public readonly kind: MediaFailure) {
    super(kind);
    this.name = 'MediaError';
  }
}

/**
 * Reads one editorial image from Strapi's upload directory.
 *
 * Why this exists at all: the app must not talk to Strapi (AGENTS.md §2.1), and
 * Strapi's local provider publishes **relative** URLs, which are useless to a
 * mobile client. So the Campus API serves the bytes itself and publishes its
 * own URL. Strapi's address stays configuration and never reaches a payload.
 *
 * It is deliberately narrow: images only, one directory only, a hard size
 * limit, no redirects. A general-purpose file proxy would be a much larger
 * thing to defend.
 *
 * Conditional requests are passed through end to end. Without that, a client
 * revalidating a photo it already holds still costs a full download from Strapi
 * into this process's heap — up to {@link MediaService.maxBytes} of it — only
 * for the result to be recognised as unchanged and thrown away. This is the
 * most expensive route of the API in bytes, so the validator is forwarded and
 * an upstream 304 is answered as a 304.
 */
@Injectable()
export class MediaService {
  private readonly baseUrl: string;

  /** An editorial image far above this is a mistake, not a photo. */
  static readonly maxBytes = 12 * 1024 * 1024;

  /**
   * Ceiling on distinct simultaneous upstream media downloads so concurrent
   * cache-miss bursts cannot exhaust the Node heap (at most 16 × 12 MiB).
   */
  static readonly maxConcurrentFetches = 16;

  private readonly inFlight = new Map<
    string,
    { validatorHeader: string | null; promise: Promise<MediaResult> }
  >();
  private activeFetches = 0;

  constructor(@Inject(ENV) private readonly env: Env) {
    this.baseUrl = env.STRAPI_BASE_URL.replace(/\/+$/, '');
  }

  /**
   * Fetches one image, revalidating instead of re-downloading when the client
   * already has a copy.
   *
   * Concurrent requests for the same canonical path share a single in-flight
   * upstream download — even when callers send distinct `If-None-Match` tags —
   * so bursts cannot bypass coalescing to buffer duplicate 12 MiB copies or
   * exhaust the concurrency ceiling.
   */
  async fetch(
    path: string,
    options: { ifNoneMatch?: string | null; attachment?: boolean } = {},
  ): Promise<MediaResult> {
    const safe = normaliseMediaPath(path);
    if (safe === null) {
      // Refused before any request is made: the target of a server-side fetch
      // must never be decided by the caller.
      throw new MediaError('not-found');
    }

    // Parsing lives in media.conditional.ts: it is a pure grammar decision, it
    // is tested exhaustively there, and its entity-tag rule admits only visible
    // ASCII — so a forwarded value cannot carry a CR, LF or NUL and cannot
    // smuggle a second header onto the outgoing request.
    const validator = parseIfNoneMatch(options.ifNoneMatch);
    const attachment = options.attachment === true;

    const assetKey = `${attachment ? 'file' : 'img'}:${safe}`;
    const validatorHeader = validator?.header ?? null;
    const existing = this.inFlight.get(assetKey);
    if (existing) {
      const result = await existing.promise;
      if (existing.validatorHeader === validatorHeader) {
        return result;
      }
      if (result.kind === 'file') {
        if (validator !== null && matchesIfNoneMatch(validator, result.etag)) {
          return { kind: 'not-modified', etag: result.etag ?? validator.sole };
        }
        return result;
      }
      if (validator !== null && matchesIfNoneMatch(validator, result.etag)) {
        return { kind: 'not-modified', etag: result.etag ?? validator.sole };
      }
      return this.joinOrStartUnconditional(assetKey, safe, attachment, validator);
    }
    const pending = this.fetchBounded(safe, validator, attachment).finally(() => {
      if (this.inFlight.get(assetKey)?.promise === pending) {
        this.inFlight.delete(assetKey);
      }
    });
    this.inFlight.set(assetKey, { validatorHeader, promise: pending });
    return pending;
  }

  private async joinOrStartUnconditional(
    assetKey: string,
    safe: string,
    attachment: boolean,
    validator: ReturnType<typeof parseIfNoneMatch>,
  ): Promise<MediaResult> {
    const existing = this.inFlight.get(assetKey);
    let pending: Promise<MediaResult>;
    if (existing && existing.validatorHeader === null) {
      pending = existing.promise;
    } else {
      pending = this.fetchBounded(safe, null, attachment).finally(() => {
        if (this.inFlight.get(assetKey)?.promise === pending) {
          this.inFlight.delete(assetKey);
        }
      });
      this.inFlight.set(assetKey, { validatorHeader: null, promise: pending });
    }
    const result = await pending;
    if (
      result.kind === 'file' &&
      validator !== null &&
      matchesIfNoneMatch(validator, result.etag)
    ) {
      return { kind: 'not-modified', etag: result.etag ?? validator.sole };
    }
    return result;
  }

  private async fetchBounded(
    safe: string,
    validator: ReturnType<typeof parseIfNoneMatch>,
    attachment: boolean,
  ): Promise<MediaResult> {
    if (this.activeFetches >= MediaService.maxConcurrentFetches) {
      throw new MediaError('unavailable');
    }
    this.activeFetches += 1;

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.env.STRAPI_TIMEOUT_MS);

    try {
      const response = await fetch(`${this.baseUrl}${safe}`, {
        method: 'GET',
        signal: controller.signal,
        // A redirect could point anywhere; the upload directory has no reason
        // to issue one.
        redirect: 'error',
        headers: {
          Accept: attachment ? '*/*' : 'image/*',
          // Images, PDFs and ZIPs are already compressed; disabling transparent
          // transport decompression prevents decompression bombs against the
          // bounded byte reader.
          'Accept-Encoding': 'identity',
          ...(validator === null ? {} : { 'If-None-Match': validator.header }),
        },
      });

      // Checked before `response.ok`, which is false for a 304. Only honoured
      // when we actually asked conditionally — an unsolicited 304 is a broken
      // upstream, not an answer. If the upstream includes a Content-Type header
      // on the 304, verify it against the allowlist before answering 304.
      if (validator !== null && response.status === 304) {
        const headerType = response.headers.get('content-type');
        if (headerType !== null) {
          const allowed = attachment
            ? canonicalAttachmentType(headerType)
            : canonicalMediaType(headerType);
          if (allowed === null) {
            await releaseBody(response);
            throw new MediaError('unsupported');
          }
        } else if (!hasAllowedMediaExtension(safe, attachment)) {
          await releaseBody(response);
          throw new MediaError('unsupported');
        }
        await releaseBody(response);
        // RFC 9110 §15.4.5 says a 304 SHOULD carry the validator. When it does
        // not, the client's own tag stands in — but only when it named exactly
        // one, since echoing a whole list as an ETag would be nonsense.
        return { kind: 'not-modified', etag: response.headers.get('etag') ?? validator.sole };
      }

      // Every refusal below hands the unread body back first. Left alone, it
      // keeps the connection to Strapi open until garbage collection, and a
      // 404 is exactly the answer the edge cache does not absorb.
      if (response.status === 404) {
        await releaseBody(response);
        throw new MediaError('not-found');
      }
      if (!response.ok) {
        await releaseBody(response);
        throw new MediaError('unavailable');
      }

      const contentType = attachment
        ? canonicalAttachmentType(response.headers.get('content-type'))
        : canonicalMediaType(response.headers.get('content-type'));
      if (contentType === null) {
        await releaseBody(response);
        throw new MediaError('unsupported');
      }

      const declared = Number(response.headers.get('content-length') ?? '0');
      if (Number.isFinite(declared) && declared > MediaService.maxBytes) {
        await releaseBody(response);
        throw new MediaError('too-large');
      }

      // The header above is a claim; the bytes are the fact. Counted WHILE
      // reading, so a missing or dishonest Content-Length cannot make this
      // process buffer more than the limit before anything refuses it.
      const body = await readBoundedBytes(response, MediaService.maxBytes);

      return {
        kind: 'file',
        body,
        contentType,
        etag: response.headers.get('etag'),
      };
    } catch (error) {
      if (error instanceof MediaError) {
        throw error;
      }
      if (error instanceof BodyTooLargeError) {
        throw new MediaError('too-large');
      }
      // Only this service's own timer aborts the request: Strapi did not
      // answer in time, which is a different answer from "cannot be reached".
      throw new MediaError(controller.signal.aborted ? 'timeout' : 'unavailable');
    } finally {
      this.activeFetches -= 1;
      clearTimeout(timer);
    }
  }
}
