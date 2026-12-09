// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import type { NestExpressApplication } from '@nestjs/platform-express';

/**
 * Largest JSON request body this API accepts, matching nginx's
 * `client_max_body_size 1k`. Only the small post-engagement PUT endpoints take
 * a body at all; disabling Nest's default 100 KiB JSON + urlencoded parsers
 * keeps that bound enforced even when the API is reached directly.
 */
export const MAX_REQUEST_BODY_BYTES = 1024;

/**
 * Mounts only the bounded JSON body parser via `@nestjs/platform-express` so
 * `express` does not need to be imported directly under strict pnpm deployment.
 */
export function registerJsonBodyParser(app: NestExpressApplication): void {
  app.useBodyParser('json', {
    limit: MAX_REQUEST_BODY_BYTES,
    strict: true,
    inflate: false,
  });
}
