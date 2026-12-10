// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import type { Core } from '@strapi/strapi';

import middlewares from '../config/middlewares';
import { UPLOAD_SIZE_LIMIT_BYTES } from '../config/plugins';
import multipartCleanup, { trackMultipartFile } from '../src/middlewares/multipart-cleanup';

/**
 * Strapi's `strapi::body` parses a multipart body on every request, before
 * routing and authentication, and removes only the files of a field named
 * `files`, and only when nothing after it throws. Every other temporary file
 * stayed in the container's memory-backed /tmp until a restart, so anonymous
 * posts to any path could fill it.
 */

const env = Object.assign((_key: string, fallback?: unknown) => fallback, {
  int: (_key: string, fallback?: number) => fallback,
}) as unknown as Core.Config.Shared.ConfigParams['env'];

function tempFile(directory: string, name: string): { filepath: string } {
  const filepath = join(directory, name);
  writeFileSync(filepath, 'demo upload');
  return { filepath };
}

type Ctx = { request: { files?: Record<string, unknown> } };
type Middleware = (ctx: Ctx, next: () => Promise<void>) => Promise<void>;

const cleanup = (multipartCleanup as unknown as () => Middleware)();

test('every parsed file is removed after the request, whatever its field', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'multipart-cleanup-'));
  const single = tempFile(directory, 'single');
  const first = tempFile(directory, 'first');
  const second = tempFile(directory, 'second');
  const ctx: Ctx = { request: { files: { x: single, files: [first, second] } } };

  await cleanup(ctx, async () => {});

  for (const file of [single, first, second]) {
    assert.equal(existsSync(file.filepath), false, file.filepath);
  }
});

test('the files are removed when the request fails as well', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'multipart-cleanup-'));
  const file = tempFile(directory, 'rejected');
  const ctx: Ctx = { request: { files: { files: file } } };

  await assert.rejects(
    cleanup(ctx, async () => {
      throw new Error('demo failure after parsing');
    }),
    /demo failure after parsing/,
  );

  assert.equal(existsSync(file.filepath), false);
});

test('a request without files passes through untouched', async () => {
  let reached = false;
  await cleanup({ request: {} }, async () => {
    reached = true;
  });
  assert.equal(reached, true);
});

test('the cleanup wraps strapi::body, cleans files tracked before a parse error, and bounds maxFiles', async () => {
  const names = middlewares({ env }).map((item) => (typeof item === 'string' ? item : item.name));
  assert.ok(
    names.indexOf('global::multipart-cleanup') >= 0 &&
      names.indexOf('global::multipart-cleanup') < names.indexOf('strapi::body'),
    names.join(', '),
  );

  const body = middlewares({ env }).find(
    (item) => typeof item === 'object' && item.name === 'strapi::body',
  );
  assert.ok(body && typeof body === 'object', 'strapi::body is not configured');
  const formidable = (
    body.config as {
      formidable?: { maxFileSize?: number; maxFiles?: number; onFileBegin?: unknown };
    }
  ).formidable;
  assert.equal(formidable?.maxFileSize, UPLOAD_SIZE_LIMIT_BYTES);
  assert.ok(
    typeof formidable?.maxFiles === 'number' &&
      formidable.maxFiles > 0 &&
      formidable.maxFiles <= 10,
    'formidable.maxFiles must be explicitly bounded',
  );
  assert.equal(typeof formidable?.onFileBegin, 'function');

  // Even if strapi::body throws before setting ctx.request.files (oversized
  // upload or client abort), tracked temp files must be deleted in finally.
  const directory = mkdtempSync(join(tmpdir(), 'multipart-cleanup-abort-'));
  const partial = tempFile(directory, 'partial');
  await assert.rejects(
    cleanup({ request: {} }, async () => {
      trackMultipartFile(partial.filepath);
      throw new Error('maxFileSize exceeded');
    }),
    /maxFileSize exceeded/,
  );
  assert.equal(existsSync(partial.filepath), false);
});
