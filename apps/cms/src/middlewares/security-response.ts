// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/**
 * Response-header guard registered ahead of `strapi::security` and
 * `strapi::cors` so its `finally` block runs after both and after every route.
 *
 * Closes four defaults Strapi leaves open:
 *  1. `strapi::cors` emits `Access-Control-Allow-Origin: *` whenever a request
 *     carries no `Origin` header, contradicting AGENTS.md §3.
 *  2. `/_health` emits a fingerprinting `strapi` banner header even with
 *     `strapi::poweredBy` removed.
 *  3. `/uploads/*` is served from the same origin as `/admin`; sandboxing it
 *     and forcing `Content-Disposition: attachment` on non-raster files (such
 *     as PDFs) keeps uploaded documents from rendering inline on the admin
 *     origin while leaving admin raster thumbnails and the Campus API's server-
 *     side media proxy untouched.
 *  4. `strapi::security` relaxes CSP (`'unsafe-inline'`, `cdn.jsdelivr.net`)
 *     on `/documentation*` even when the documentation plugin is not installed.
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
  get(name: string): string;
  remove(name: string): void;
  set(name: string, value: string): void;
  response: {
    get(name: string): string;
  };
};

const securityResponse = () => async (ctx: SecurityContext, next: () => Promise<void>) => {
  try {
    await next();
  } finally {
    ctx.remove('strapi');

    const allowOrigin = String(ctx.response.get('access-control-allow-origin') ?? '').trim();
    if (allowOrigin === '*' && (!ctx.get('origin') || process.env.NODE_ENV === 'production')) {
      ctx.remove('access-control-allow-origin');
    }

    const lowerPath = (ctx.path ?? '').toLowerCase();
    if (lowerPath.startsWith('/uploads/')) {
      ctx.set('Content-Security-Policy', "default-src 'none'; sandbox; frame-ancestors 'none'");
      ctx.set('X-Content-Type-Options', 'nosniff');
      const contentType = String(ctx.response.get('content-type') ?? '')
        .split(';', 1)[0]
        ?.trim()
        .toLowerCase();
      if (contentType && !SAFE_INLINE_UPLOAD_TYPES.has(contentType)) {
        ctx.set('Content-Disposition', 'attachment');
      }
    } else if (lowerPath === '/documentation' || lowerPath.startsWith('/documentation/')) {
      ctx.set('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'");
    }
  }
};

export default securityResponse;
