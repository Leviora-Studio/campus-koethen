// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';

import type { Core } from '@strapi/strapi';

import middlewares from '../config/middlewares';
import securityResponse from '../src/middlewares/security-response';

const env = Object.assign((_key: string, fallback?: unknown) => fallback, {
  int: (_key: string, fallback?: number) => fallback,
}) as unknown as Core.Config.Shared.ConfigParams['env'];

interface MockCtx {
  path: string;
  requestHeaders: Record<string, string>;
  responseHeaders: Record<string, string>;
  get(name: string): string;
  remove(name: string): void;
  set(name: string, value: string): void;
  response: {
    get(name: string): string;
  };
}

function mockCtx(path: string, requestHeaders: Record<string, string> = {}): MockCtx {
  const reqLower = Object.fromEntries(
    Object.entries(requestHeaders).map(([k, v]) => [k.toLowerCase(), v]),
  );
  const resLower: Record<string, string> = {};
  return {
    path,
    requestHeaders: reqLower,
    responseHeaders: resLower,
    get(name: string) {
      return reqLower[name.toLowerCase()] ?? '';
    },
    remove(name: string) {
      delete resLower[name.toLowerCase()];
    },
    set(name: string, value: string) {
      resLower[name.toLowerCase()] = value;
    },
    response: {
      get(name: string) {
        return resLower[name.toLowerCase()] ?? '';
      },
    },
  };
}

const guard = (
  securityResponse as unknown as () => (ctx: MockCtx, next: () => Promise<void>) => Promise<void>
)();

test('removes Access-Control-Allow-Origin: * when the request carried no Origin header', async () => {
  const ctx = mockCtx('/admin');
  await guard(ctx, async () => {
    ctx.set('Access-Control-Allow-Origin', '*');
  });
  assert.equal(ctx.responseHeaders['access-control-allow-origin'], undefined);
});

test('keeps an explicitly matched Origin header intact', async () => {
  const ctx = mockCtx('/api/posts', { Origin: 'https://cms.example.org' });
  await guard(ctx, async () => {
    ctx.set('Access-Control-Allow-Origin', 'https://cms.example.org');
  });
  assert.equal(ctx.responseHeaders['access-control-allow-origin'], 'https://cms.example.org');
});

test('removes the fingerprinting strapi header on /_health', async () => {
  const ctx = mockCtx('/_health');
  await guard(ctx, async () => {
    ctx.set('strapi', 'You are so French!');
  });
  assert.equal(ctx.responseHeaders['strapi'], undefined);
});

test('sandboxes /uploads/* and forces Content-Disposition: attachment for non-image uploads', async () => {
  const pdf = mockCtx('/uploads/report_abc123.pdf');
  await guard(pdf, async () => {
    pdf.set('Content-Type', 'application/pdf');
  });
  assert.equal(
    pdf.responseHeaders['content-security-policy'],
    "default-src 'none'; sandbox; frame-ancestors 'none'",
  );
  assert.equal(pdf.responseHeaders['x-content-type-options'], 'nosniff');
  assert.equal(pdf.responseHeaders['content-disposition'], 'attachment');

  const png = mockCtx('/uploads/banner_abc123.png');
  await guard(png, async () => {
    png.set('Content-Type', 'image/png');
  });
  assert.equal(
    png.responseHeaders['content-security-policy'],
    "default-src 'none'; sandbox; frame-ancestors 'none'",
  );
  assert.equal(png.responseHeaders['content-disposition'], undefined);
});

test('re-tightens CSP on /documentation paths so Strapi default relaxation never applies', async () => {
  const ctx = mockCtx('/documentation/v1.0.0');
  await guard(ctx, async () => {
    ctx.set('Content-Security-Policy', "script-src 'self' 'unsafe-inline' cdn.jsdelivr.net");
  });
  assert.equal(
    ctx.responseHeaders['content-security-policy'],
    "default-src 'none'; frame-ancestors 'none'",
  );
});

test('is registered before strapi::security and strapi::cors so its post-processing runs after them', () => {
  const names = middlewares({ env }).map((item) => (typeof item === 'string' ? item : item.name));
  const idx = names.indexOf('global::security-response');
  assert.ok(idx >= 0, 'global::security-response must be registered');
  assert.ok(idx < names.indexOf('strapi::security'), names.join(', '));
  assert.ok(idx < names.indexOf('strapi::cors'), names.join(', '));
});
