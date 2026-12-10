// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { posix } from 'node:path';

/**
 * Blocks multipart requests BEFORE `strapi::body` runs whenever the MIME
 * subtype is not `multipart/form-data`, the route is not an upload endpoint,
 * or the caller does not present a cryptographically valid active Strapi admin
 * access token.
 *
 * `strapi::body` (`koa-body` / `formidable`) parses any `multipart/*` stream
 * globally before routing and authentication, writing temporary files into
 * `/tmp` (a small memory-backed tmpfs). Rejecting non-form-data subtypes,
 * non-upload routes, and unauthenticated or forged tokens here prevents
 * unauthenticated `/tmp` exhaustion and inode/heap DoS.
 */

const ALLOWED_POST_MULTIPART_ROUTE = /^\/upload(?:\/files(?:\/[0-9]+\/replace)?)?\/?$/i;
const ALLOWED_PUT_MULTIPART_ROUTE = /^\/upload\/files\/[0-9]+\/?$/i;
const ANY_MULTIPART = /\bmultipart\//i;
const STRICT_FORM_DATA = /^\s*multipart\/form-data(?:\s*;|$)/i;

type GuardContext = {
  method: string;
  path: string;
  status: number;
  body?: unknown;
  get(name: string): string;
};

type AdminSessionManager = {
  validateAccessToken(token: string): {
    isValid?: boolean;
    payload?: { sessionId?: string };
  };
  isSessionActive(sessionId: string): Promise<boolean>;
};

type StrapiWithSessionManager = {
  sessionManager?: (origin: string) => AdminSessionManager | undefined;
};

function canonicalPath(rawPath: string): string | null {
  try {
    return posix.normalize(decodeURIComponent(rawPath).replace(/\\/g, '/'));
  } catch {
    return null;
  }
}

async function hasValidAdminBearerToken(
  authorization: string,
  strapiInstance: StrapiWithSessionManager | undefined,
): Promise<boolean> {
  const trimmed = authorization.trim();
  if (!trimmed) return false;
  const parts = trimmed.split(/\s+/);
  if (parts.length !== 2 || parts[0].toLowerCase() !== 'bearer' || !parts[1]) {
    return false;
  }
  const manager = strapiInstance?.sessionManager?.('admin');
  if (!manager) return false;
  try {
    const result = manager.validateAccessToken(parts[1]);
    if (!result?.isValid || !result.payload?.sessionId) {
      return false;
    }
    return await manager.isSessionActive(result.payload.sessionId);
  } catch {
    return false;
  }
}

const multipartGuard =
  (_config?: unknown, deps?: { strapi?: StrapiWithSessionManager }) =>
  async (ctx: GuardContext, next: () => Promise<void>) => {
    const contentType = String(ctx.get('content-type') ?? '');
    if (!ANY_MULTIPART.test(contentType)) {
      await next();
      return;
    }

    if (!STRICT_FORM_DATA.test(contentType)) {
      ctx.status = 415;
      return;
    }

    const normalized = canonicalPath(ctx.path ?? '');
    const method = ctx.method?.toUpperCase();
    const isUploadRoute =
      normalized !== null &&
      ((method === 'POST' && ALLOWED_POST_MULTIPART_ROUTE.test(normalized)) ||
        (method === 'PUT' && ALLOWED_PUT_MULTIPART_ROUTE.test(normalized)));

    if (!isUploadRoute) {
      ctx.status = 415;
      return;
    }

    const runtimeStrapi =
      deps?.strapi ?? (globalThis as { strapi?: StrapiWithSessionManager }).strapi;
    const authenticated = await hasValidAdminBearerToken(
      String(ctx.get('authorization') ?? ''),
      runtimeStrapi,
    );
    if (!authenticated) {
      ctx.status = 401;
      return;
    }

    await next();
  };

export default multipartGuard;
