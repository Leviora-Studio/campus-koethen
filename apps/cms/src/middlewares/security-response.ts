// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { posix } from 'node:path';

/**
 * Response-header and request-path guard registered ahead of `strapi::security`
 * and `strapi::cors` so its pre-check runs before routing/static serving and
 * its `finally` block runs after both middlewares and every route.
 *
 * Closes six defaults Strapi leaves open:
 *  1. `strapi::cors` emits `Access-Control-Allow-Origin: *` whenever a request
 *     carries no `Origin` header, contradicting AGENTS.md §3.
 *  2. `/_health` emits a fingerprinting `strapi` banner header even with
 *     `strapi::poweredBy` removed.
 *  3. `/uploads/*` is served from the same origin as `/admin`; sandboxing it
 *     and forcing `Content-Disposition: attachment` on non-raster files (even
 *     when Content-Type is absent) keeps uploaded documents from rendering
 *     inline on the admin origin. Encoded or non-canonical forms such as
 *     `/%75ploads/...`, `/uploads%2F...`, or `/./uploads/...` are refused
 *     before `strapi::public` / `koa-send` can decode and serve them.
 *  4. `POST /upload/actions/upload-from-urls` (authenticated SSRF via redirect
 *     following / IPv4-mapped IPv6) is disabled at the middleware boundary.
 *  5. `strapi::security` relaxes CSP (`'unsafe-inline'`, `cdn.jsdelivr.net`)
 *     on any path starting with `/documentation` even when the documentation
 *     plugin is not installed.
 */

const SAFE_INLINE_UPLOAD_TYPES = new Set([
  'image/png',
  'image/jpeg',
  'image/webp',
  'image/gif',
  'image/avif',
]);

type SecurityContext = {
  path: string;
  status: number;
  get(name: string): string;
  remove(name: string): void;
  set(name: string, value: string): void;
  response: {
    get(name: string): string;
  };
};

function decodeAndNormalize(rawPath: string): string | null {
  try {
    const decoded = decodeURIComponent(rawPath).replace(/\\/g, '/');
    return posix.normalize(decoded).toLowerCase();
  } catch {
    return null;
  }
}

function isUploadsPrefix(lowerPath: string): boolean {
  return lowerPath === '/uploads' || lowerPath.startsWith('/uploads/');
}

function isUploadFromUrlsPath(lowerPath: string): boolean {
  const trimmed = lowerPath.replace(/\/+$/, '');
  return trimmed === '/upload/actions/upload-from-urls';
}

const securityResponse = () => async (ctx: SecurityContext, next: () => Promise<void>) => {
  const rawPath = ctx.path ?? '';
  const rawLower = rawPath.toLowerCase();
  const normalized = decodeAndNormalize(rawPath);

  const isObfuscatedUploadPath =
    (normalized !== null && isUploadsPrefix(normalized) && !rawLower.startsWith('/uploads/')) ||
    rawLower.startsWith('//uploads/');

  const isBlockedSsrfRoute =
    isUploadFromUrlsPath(rawLower) || (normalized !== null && isUploadFromUrlsPath(normalized));

  try {
    if (isObfuscatedUploadPath || isBlockedSsrfRoute) {
      ctx.status = 404;
      return;
    }
    await next();
  } finally {
    ctx.remove('strapi');

    const allowOrigin = String(ctx.response.get('access-control-allow-origin') ?? '').trim();
    if (allowOrigin === '*' && (!ctx.get('origin') || process.env.NODE_ENV === 'production')) {
      ctx.remove('access-control-allow-origin');
    }

    const targetsUploads =
      rawLower.startsWith('/uploads/') ||
      isObfuscatedUploadPath ||
      (normalized !== null && isUploadsPrefix(normalized));
    const targetsDocumentation =
      rawLower.startsWith('/documentation') ||
      (normalized !== null && normalized.startsWith('/documentation'));
    const targetsApi =
      rawLower === '/api' ||
      rawLower.startsWith('/api/') ||
      (normalized !== null && (normalized === '/api' || normalized.startsWith('/api/')));

    if (isObfuscatedUploadPath || isBlockedSsrfRoute) {
      // Early returns bypass `strapi::security`, so emit the baseline defense-in-depth headers here.
      ctx.set('X-Content-Type-Options', 'nosniff');
      ctx.set('X-Frame-Options', 'SAMEORIGIN');
      ctx.set('Referrer-Policy', 'no-referrer');
      if (!targetsUploads) {
        ctx.set('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'");
      }
    }

    if (targetsUploads) {
      ctx.set('Content-Security-Policy', "default-src 'none'; sandbox; frame-ancestors 'none'");
      ctx.set('X-Content-Type-Options', 'nosniff');
      const contentType = String(ctx.response.get('content-type') ?? '')
        .split(';', 1)[0]
        ?.trim()
        .toLowerCase();
      const status = typeof ctx.status === 'number' ? ctx.status : 200;
      if (status < 400 && !SAFE_INLINE_UPLOAD_TYPES.has(contentType)) {
        ctx.set('Content-Disposition', 'attachment');
      }
    } else if (targetsDocumentation) {
      ctx.set('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'");
    }

    if (targetsApi) {
      ctx.set('Cache-Control', 'no-store');
    }
  }
};

export default securityResponse;
