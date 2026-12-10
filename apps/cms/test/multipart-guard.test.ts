// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';

import type { Core } from '@strapi/strapi';

import middlewares from '../config/middlewares';
import multipartGuard from '../src/middlewares/multipart-guard';

const env = Object.assign((_key: string, fallback?: unknown) => fallback, {
  int: (_key: string, fallback?: number) => fallback,
}) as unknown as Core.Config.Shared.ConfigParams['env'];

interface MockCtx {
  method: string;
  path: string;
  status: number;
  body?: unknown;
  headers: Record<string, string>;
  get(name: string): string;
}

function mockCtx(method: string, path: string, headers: Record<string, string> = {}): MockCtx {
  const lower = Object.fromEntries(Object.entries(headers).map(([k, v]) => [k.toLowerCase(), v]));
  return {
    method,
    path,
    status: 200,
    headers: lower,
    get(name: string) {
      return lower[name.toLowerCase()] ?? '';
    },
  };
}

interface FakeSessionManager {
  validateAccessToken(token: string): { isValid: boolean; payload?: { sessionId?: string } };
  isSessionActive(sessionId: string): Promise<boolean>;
}

function makeGuard(sessionManager?: FakeSessionManager) {
  const manager =
    sessionManager ??
    ({
      validateAccessToken: (token: string) =>
        token === 'valid-admin-jwt'
          ? { isValid: true, payload: { sessionId: 'sess-active' } }
          : token === 'revoked-admin-jwt'
            ? { isValid: true, payload: { sessionId: 'sess-revoked' } }
            : { isValid: false },
      isSessionActive: async (sessionId: string) => sessionId === 'sess-active',
    } satisfies FakeSessionManager);

  return (
    multipartGuard as unknown as (
      config: unknown,
      deps: { strapi: { sessionManager: (origin: string) => FakeSessionManager } },
    ) => (ctx: MockCtx, next: () => Promise<void>) => Promise<void>
  )(
    {},
    {
      strapi: {
        sessionManager: (origin: string) => {
          assert.equal(origin, 'admin');
          return manager;
        },
      },
    },
  );
}

const guard = makeGuard();

test('rejects unauthenticated multipart/form-data on any route before body parsing writes to /tmp', async () => {
  for (const path of ['/upload', '/upload/files', '/admin/login', '/anything']) {
    let calledNext = false;
    const ctx = mockCtx('POST', path, {
      'Content-Type': 'multipart/form-data; boundary=----test',
    });
    await guard(ctx, async () => {
      calledNext = true;
    });
    assert.equal(calledNext, false, path);
    assert.equal(ctx.status, path.startsWith('/upload') ? 401 : 415, path);
  }
});

test('rejects non-form-data multipart/* subtypes (e.g. multipart/mixed, multipart/related) on every route', async () => {
  for (const contentType of [
    'multipart/mixed; boundary=----test',
    'multipart/related; boundary=----test',
    'MULTIPART/ALTERNATIVE; boundary=----test',
  ]) {
    for (const path of ['/upload', '/admin/login', '/anything']) {
      let calledNext = false;
      const ctx = mockCtx('POST', path, {
        'Content-Type': contentType,
        Authorization: 'Bearer valid-admin-jwt',
      });
      await guard(ctx, async () => {
        calledNext = true;
      });
      assert.equal(calledNext, false, `${contentType} ${path}`);
      assert.equal(ctx.status, 415, `${contentType} ${path}`);
    }
  }
});

test('rejects forged Authorization headers, cookie-only requests, and revoked sessions on /upload', async () => {
  const cases: Record<string, string>[] = [
    { Authorization: 'x' },
    { Authorization: 'Bearer forged-token' },
    { Authorization: 'Bearer revoked-admin-jwt' },
    { Cookie: 'a=b' },
  ];
  for (const headers of cases) {
    let calledNext = false;
    const ctx = mockCtx('POST', '/upload', {
      'Content-Type': 'multipart/form-data; boundary=----test',
      ...headers,
    });
    await guard(ctx, async () => {
      calledNext = true;
    });
    assert.equal(calledNext, false, JSON.stringify(headers));
    assert.equal(ctx.status, 401, JSON.stringify(headers));
  }
});

test('rejects multipart/form-data on non-upload routes even when credentials are present', async () => {
  let calledNext = false;
  const ctx = mockCtx('POST', '/admin/login', {
    'Content-Type': 'multipart/form-data; boundary=----test',
    Authorization: 'Bearer valid-admin-jwt',
  });
  await guard(ctx, async () => {
    calledNext = true;
  });
  assert.equal(calledNext, false);
  assert.equal(ctx.status, 415);
});

test('allows cryptographically authenticated multipart/form-data on genuine upload routes and leaves JSON untouched', async () => {
  for (const path of ['/upload', '/upload/files', '/upload/files/42/replace']) {
    let calledNext = false;
    const ctx = mockCtx('POST', path, {
      'Content-Type': 'multipart/form-data; boundary=----test',
      Authorization: 'Bearer valid-admin-jwt',
    });
    await guard(ctx, async () => {
      calledNext = true;
    });
    assert.equal(calledNext, true, path);
  }

  let calledJson = false;
  const jsonCtx = mockCtx('POST', '/admin/login', { 'Content-Type': 'application/json' });
  await guard(jsonCtx, async () => {
    calledJson = true;
  });
  assert.equal(calledJson, true);
});

test('allows authenticated PUT /upload/files/:id for Strapi 5.65 Media Library edits and still blocks unauthenticated/other methods', async () => {
  let calledPut = false;
  const putCtx = mockCtx('PUT', '/upload/files/42', {
    'Content-Type': 'multipart/form-data; boundary=----test',
    Authorization: 'Bearer valid-admin-jwt',
  });
  await guard(putCtx, async () => {
    calledPut = true;
  });
  assert.equal(calledPut, true);

  let calledUnauth = false;
  const unauthCtx = mockCtx('PUT', '/upload/files/42', {
    'Content-Type': 'multipart/form-data; boundary=----test',
  });
  await guard(unauthCtx, async () => {
    calledUnauth = true;
  });
  assert.equal(calledUnauth, false);
  assert.equal(unauthCtx.status, 401);

  for (const [method, path] of [
    ['PUT', '/upload'],
    ['PUT', '/upload/files'],
    ['DELETE', '/upload/files/42'],
  ] as const) {
    let calledBlocked = false;
    const blockedCtx = mockCtx(method, path, {
      'Content-Type': 'multipart/form-data; boundary=----test',
      Authorization: 'Bearer valid-admin-jwt',
    });
    await guard(blockedCtx, async () => {
      calledBlocked = true;
    });
    assert.equal(calledBlocked, false, `${method} ${path}`);
    assert.equal(blockedCtx.status, 415, `${method} ${path}`);
  }
});

test('is registered immediately before strapi::body with bounded formidable field limits', () => {
  const list = middlewares({ env });
  const names = list.map((item) => (typeof item === 'string' ? item : item.name));
  assert.equal(names.indexOf('global::multipart-guard'), names.indexOf('strapi::body') - 1);

  const body = list.find((item) => typeof item === 'object' && item.name === 'strapi::body');
  assert.ok(body && typeof body === 'object');
  const cfg = body.config as {
    jsonLimit?: string | number;
    formLimit?: string | number;
    textLimit?: string | number;
    formidable?: {
      maxFields?: number;
      maxFieldsSize?: number;
      allowEmptyFiles?: boolean;
      filter?: unknown;
      onFileBegin?: (
        this: { openedFiles: unknown[]; _error: (err: Error) => void },
        name: string,
        file: { open: () => void; destroy: () => void },
      ) => void;
    };
  };
  assert.equal(cfg.jsonLimit, '512kb');
  assert.equal(cfg.formLimit, '56kb');
  assert.equal(cfg.textLimit, '56kb');
  assert.ok((cfg.formidable?.maxFields ?? Infinity) <= 100);
  assert.ok((cfg.formidable?.maxFieldsSize ?? Infinity) <= 512 * 1024);
  assert.equal(cfg.formidable?.allowEmptyFiles, false);
  assert.equal(typeof cfg.formidable?.filter, 'function');
  assert.equal(typeof cfg.formidable?.onFileBegin, 'function');

  // Calling onFileBegin beyond the per-request file cap aborts with 413 without opening the file.
  let seenError: unknown = null;
  let openedExcess = false;
  const fakeForm = {
    openedFiles: Array.from({ length: 10 }, () => ({})),
    _error(err: Error) {
      seenError = err;
    },
  };
  const excessFile = {
    open() {
      openedExcess = true;
    },
    destroy() {},
  };
  cfg.formidable!.onFileBegin!.call(fakeForm, 'files', excessFile);
  excessFile.open();
  assert.equal(openedExcess, false);
  assert.ok(seenError instanceof Error);
});
