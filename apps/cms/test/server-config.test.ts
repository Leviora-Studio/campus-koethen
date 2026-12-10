// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import type { Core } from '@strapi/strapi';

import serverConfig from '../config/server';

type Env = Core.Config.Shared.ConfigParams['env'];

// Minimal stand-in for Strapi's `env` helper: only the accessors config/server.ts uses.
function fakeEnv(values: Record<string, string>): Env {
  const has = (key: string) => Object.prototype.hasOwnProperty.call(values, key);
  const read = (key: string, fallback?: unknown) => (has(key) ? values[key] : fallback);
  return Object.assign(read, {
    int: (key: string, fallback?: number) => (has(key) ? Number(values[key]) : fallback),
    bool: (key: string, fallback?: boolean) => (has(key) ? values[key] === 'true' : fallback),
    array: (key: string, fallback?: string[]) => (has(key) ? values[key].split(',') : fallback),
  }) as unknown as Env;
}

function load(values: Record<string, string>): Core.Config.Server {
  return serverConfig({ env: fakeEnv({ APP_KEYS: 'a,b', ...values }) });
}

test('behind the reverse proxy Strapi knows its public HTTPS URL and trusts X-Forwarded-*', () => {
  const config = load({ PUBLIC_URL: 'https://cms.example.org' });

  assert.equal(config.url, 'https://cms.example.org');
  // Strapi 5 reads `server.proxy.koa`; a bare `proxy: true` would be ignored.
  // maxIpsCount: nginx appends $remote_addr to whatever X-Forwarded-For the
  // client sent, and Koa otherwise takes the LEFTMOST, forgeable entry — a
  // fresh admin-login rate-limit bucket for every forged header.
  assert.deepEqual(config.proxy, { koa: true, maxIpsCount: 1 });
});

test('without PUBLIC_URL (local development) no proxy headers are trusted', () => {
  const config = load({});

  assert.equal(config.url, '');
  assert.deepEqual(config.proxy, { koa: false, maxIpsCount: 1 });
});

test('IS_PROXIED overrides the proxy default explicitly', () => {
  assert.deepEqual(load({ PUBLIC_URL: 'https://cms.example.org', IS_PROXIED: 'false' }).proxy, {
    koa: false,
    maxIpsCount: 1,
  });
  assert.deepEqual(load({ IS_PROXIED: 'true' }).proxy, { koa: true, maxIpsCount: 1 });
});

test('reads request heads large enough for a feed filter of 300 channels', () => {
  // The Campus API forwards a channel and a tag filter of up to 300 slugs
  // each as `filters[…][$in][n]=…` pairs: roughly 40 KiB of URL per list at
  // the longest slugs. Node's default head limit (16 KiB) answers that with
  // 431, and the whole feed fails as "upstream unavailable".
  const options = load({}).http?.serverOptions as { maxHeaderSize?: number } | undefined;
  assert.ok((options?.maxHeaderSize ?? 0) >= 96 * 1024);
});

// The edge keeps idle connections to Strapi open for reuse
// (campus-shared-capacity.conf). Node's default closes them after 5 s: the
// edge then sends a request down a connection Strapi is closing and answers
// 502 — for an editor, a save that failed for no visible reason.
test('Strapi keeps an idle connection longer than the edge does', () => {
  const options = load({}).http?.serverOptions as { keepAliveTimeout?: number } | undefined;
  const keepAliveMs = options?.keepAliveTimeout ?? 0;

  const edge = readFileSync(
    join(__dirname, '../../../infrastructure/vps/edge/campus-shared-capacity.conf'),
    'utf8',
  );
  const edgeSeconds = [...edge.matchAll(/^\s*keepalive_timeout (\d+)s;$/gm)].map((match) =>
    Number(match[1]),
  );
  assert.ok(edgeSeconds.length >= 2);
  for (const seconds of edgeSeconds) {
    assert.ok(seconds * 1000 < keepAliveMs, `${seconds}s at the edge, ${keepAliveMs} ms here`);
  }
  const fullOptions = load({}).http?.serverOptions as {
    headersTimeout?: number;
    requestTimeout?: number;
  };
  assert.ok((fullOptions.headersTimeout ?? 0) > keepAliveMs);
  assert.ok((fullOptions.requestTimeout ?? 0) >= (fullOptions.headersTimeout ?? 0));
});

test('disables Strapi remote data transfer by default', () => {
  const config = load({}) as Core.Config.Server & {
    transfer?: { remote?: { enabled?: boolean } };
  };
  assert.equal(config.transfer?.remote?.enabled, false);
});

test('Strapi sets headersTimeout above keepAliveTimeout and bounds requestTimeout', () => {
  const options = load({}).http?.serverOptions as
    { keepAliveTimeout?: number; headersTimeout?: number; requestTimeout?: number } | undefined;
  assert.ok((options?.headersTimeout ?? 0) > (options?.keepAliveTimeout ?? 0));
  assert.ok((options?.requestTimeout ?? 0) >= (options?.headersTimeout ?? 0));
  assert.ok((options?.requestTimeout ?? Infinity) <= 120_000);
});
