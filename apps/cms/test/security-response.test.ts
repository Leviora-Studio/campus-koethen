// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';

import type { Core } from '@strapi/strapi';

import middlewares from '../config/middlewares';
import securityResponse, { buildCmsCsp } from '../src/middlewares/security-response';

const env = Object.assign((_key: string, fallback?: unknown) => fallback, {
  int: (_key: string, fallback?: number) => fallback,
}) as unknown as Core.Config.Shared.ConfigParams['env'];

interface MockCtx {
  path: string;
  status: number;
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
    status: 200,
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

  // Extensionless uploads may have no Content-Type header at all; they must
  // still be forced to download as attachment rather than rendered inline.
  const noType = mockCtx('/uploads/plain_file');
  await guard(noType, async () => {});
  assert.equal(noType.responseHeaders['content-disposition'], 'attachment');
});

test('blocks encoded or traversal-obfuscated /uploads paths before static serving can run', async () => {
  for (const bypassPath of [
    '/%75ploads/report.pdf',
    '/uploads%2Freport.pdf',
    '/./uploads/report.pdf',
    '/x/../uploads/report.pdf',
    '//uploads/report.pdf',
  ]) {
    let calledNext = false;
    const ctx = mockCtx(bypassPath);
    await guard(ctx, async () => {
      calledNext = true;
    });
    assert.equal(calledNext, false, `${bypassPath} must not reach downstream static middleware`);
    assert.equal(ctx.status, 404, bypassPath);
    assert.equal(
      ctx.responseHeaders['content-security-policy'],
      "default-src 'none'; sandbox; frame-ancestors 'none'",
      bypassPath,
    );
  }
});

test('blocks the Strapi upload-from-urls SSRF endpoint, webhooks, and remote transfer with security headers', async () => {
  for (const path of [
    '/upload/actions/upload-from-urls',
    '/upload/actions/upload-from-urls/',
    '/%75pload/actions/upload-from-urls',
    '/admin/webhooks',
    '/admin/webhooks/1/trigger',
    '/admin/transfer/runner/push',
    '/admin/transfer/runner/pull',
    '/%61dmin/webhooks',
  ]) {
    let calledNext = false;
    const ctx = mockCtx(path);
    await guard(ctx, async () => {
      calledNext = true;
    });
    assert.equal(calledNext, false, path);
    assert.equal(ctx.status, 404, path);
    assert.equal(
      ctx.responseHeaders['content-security-policy'],
      "default-src 'none'; frame-ancestors 'none'",
      path,
    );
    assert.equal(ctx.responseHeaders['x-content-type-options'], 'nosniff', path);
    assert.equal(ctx.responseHeaders['x-frame-options'], 'DENY', path);
    assert.equal(ctx.responseHeaders['referrer-policy'], 'no-referrer', path);
  }
});

test('marks /api/* responses as no-store', async () => {
  const apiCtx = mockCtx('/api/posts');
  await guard(apiCtx, async () => {});
  assert.equal(apiCtx.responseHeaders['cache-control'], 'no-store');
});

test('re-tightens CSP on every /documentation prefix path so Strapi default relaxation never applies', async () => {
  for (const path of [
    '/documentation',
    '/documentation/v1.0.0',
    '/documentation-x',
    '/documentation.html',
  ]) {
    const ctx = mockCtx(path);
    await guard(ctx, async () => {
      ctx.set('Content-Security-Policy', "script-src 'self' 'unsafe-inline' cdn.jsdelivr.net");
    });
    assert.equal(
      ctx.responseHeaders['content-security-policy'],
      "default-src 'none'; frame-ancestors 'none'",
      path,
    );
  }
});

test('is registered before strapi::security and strapi::cors and hardens strapi::security', () => {
  const list = middlewares({ env });
  const names = list.map((item) => (typeof item === 'string' ? item : item.name));
  const idx = names.indexOf('global::security-response');
  assert.ok(idx >= 0, 'global::security-response must be registered');
  assert.ok(idx < names.indexOf('strapi::security'), names.join(', '));
  assert.ok(idx < names.indexOf('strapi::cors'), names.join(', '));

  const security = list.find(
    (item) => typeof item === 'object' && item.name === 'strapi::security',
  );
  assert.ok(
    security && typeof security === 'object',
    'strapi::security must be explicitly hardened',
  );
  const cfg = security.config as {
    contentSecurityPolicy?: unknown;
    frameguard?: { action?: string };
    crossOriginOpenerPolicy?: { policy?: string };
    crossOriginResourcePolicy?: { policy?: string };
  };
  assert.equal(cfg.contentSecurityPolicy, false);
  assert.equal(cfg.frameguard?.action, 'deny');
  assert.equal(cfg.crossOriginOpenerPolicy?.policy, 'same-origin');
  assert.equal(cfg.crossOriginResourcePolicy?.policy, 'same-origin');
});

test('emits a deterministic CMS CSP without wildcard https: connect-src or external Strapi assets', async () => {
  const ctx = mockCtx('/admin');
  await guard(ctx, async () => {
    // Simulate a permissive downstream CSP; security-response must overwrite it.
    ctx.set(
      'Content-Security-Policy',
      "connect-src 'self' https:; img-src 'self' https://market-assets.strapi.io",
    );
  });
  const csp = ctx.responseHeaders['content-security-policy'] ?? '';
  assert.ok(csp.includes("connect-src 'self';"), csp);
  assert.ok(!csp.includes('https:'), csp);
  assert.ok(!csp.includes('market-assets.strapi.io'), csp);
  assert.ok(csp.includes("frame-ancestors 'none'"), csp);

  const httpsCsp = buildCmsCsp({ publicUrl: 'https://cms.example.org' });
  assert.ok(httpsCsp.includes('upgrade-insecure-requests'), httpsCsp);
});
