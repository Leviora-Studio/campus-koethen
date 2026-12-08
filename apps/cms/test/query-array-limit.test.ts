// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';

import type { Core } from '@strapi/strapi';

import middlewares from '../config/middlewares';

const cmsRoot = path.resolve(__dirname, '..');

/**
 * The most values the Campus API puts into one `filters[…][$in]` list: its
 * `MAX_FILTER_VALUES`, read from the backend so the two cannot drift apart.
 */
function campusApiMaxFilterValues(): number {
  const source = readFileSync(
    path.resolve(cmsRoot, '../backend/src/common/validation/query.ts'),
    'utf8',
  );
  const match = /export const MAX_FILTER_VALUES = (\d+);/.exec(source);
  assert.ok(match, 'MAX_FILTER_VALUES not found in the backend');
  return Number(match[1]);
}

type QueryMiddleware = (
  config: Record<string, unknown>,
  context: { strapi: { server: { app: { request: object } } } },
) => void;

/** Strapi's own `strapi::query` middleware, as the running CMS loads it. */
function strapiQueryMiddleware(): QueryMiddleware {
  const strapiRoot = path.dirname(require.resolve('@strapi/strapi/package.json'));
  // The package's `exports` hide the file; its entry sits next to it.
  const coreEntry = require.resolve('@strapi/core', { paths: [strapiRoot] });
  const modulePath = path.join(path.dirname(coreEntry), 'middlewares', 'query.js');
  return (require(modulePath) as { query: QueryMiddleware }).query;
}

test('a filter list as long as the Campus API sends reaches Strapi as a list', () => {
  // Strapi parses the query string with qs and `arrayLimit: 100`: from the
  // 101st value on, `filters[channels][slug][$in][n]` became an object, which
  // the database layer cannot read, and a feed filtered by 101 or more
  // channels or tags failed.
  const env = Object.assign((_key: string, fallback?: unknown) => fallback, {
    int: (_key: string, fallback?: number) => fallback,
  }) as unknown as Core.Config.Shared.ConfigParams['env'];
  const entry = middlewares({ env }).find(
    (item) =>
      item === 'strapi::query' || (typeof item === 'object' && item.name === 'strapi::query'),
  );
  assert.ok(entry, 'strapi::query is not configured');
  const config = typeof entry === 'object' ? ((entry.config ?? {}) as Record<string, unknown>) : {};

  const request = {};
  strapiQueryMiddleware()(config, { strapi: { server: { app: { request } } } });

  const count = campusApiMaxFilterValues();
  const querystring = Array.from(
    { length: count },
    (_, index) =>
      `${encodeURIComponent(`filters[channels][slug][$in][${index}]`)}=channel-${index}`,
  ).join('&');
  const parsed = Object.create(request, {
    querystring: { value: querystring, writable: true },
  }) as { query: { filters: { channels: { slug: { $in: unknown } } } } };

  const values = parsed.query.filters.channels.slug.$in;
  assert.ok(Array.isArray(values), `${count} values arrived as ${typeof values}, not as a list`);
  assert.equal(values.length, count);
});
