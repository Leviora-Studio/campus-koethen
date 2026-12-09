// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { Core } from '@strapi/strapi';

import adminConfig from '../config/admin';

type Env = Core.Config.Shared.ConfigParams['env'];

// Minimal stand-in for Strapi's `env` helper: only the accessors config/admin.ts uses.
function fakeEnv(values: Record<string, string>): Env {
  const has = (key: string) => Object.prototype.hasOwnProperty.call(values, key);
  const read = (key: string, fallback?: unknown) => (has(key) ? values[key] : fallback);
  return Object.assign(read, {
    bool: (key: string, fallback?: boolean) => (has(key) ? values[key] === 'true' : fallback),
  }) as unknown as Env;
}

test('the admin NPS survey, which answers to Strapi’s analytics service, is off by default', () => {
  // AGENTS.md §3: Strapi telemetry stays disabled. STRAPI_TELEMETRY_DISABLED
  // does not cover the in-admin survey, so its flag must default to off too.
  assert.equal(adminConfig({ env: fakeEnv({}) }).flags?.nps, false);
});

test('Strapi AI is off, so no upload request carries more than one file', () => {
  // Strapi AI sends content to a provider outside this deployment, and its
  // upload dialog is the one admin path that puts several files into one
  // request. The body limit (config/middlewares.ts) counts all files of a
  // request together, so that dialog would refuse files the plain one takes.
  // Strapi's own default for `admin.ai.enabled` is true.
  assert.equal(adminConfig({ env: fakeEnv({}) }).ai?.enabled, false);
});

test('admin refresh cookie enforces secure over HTTPS public deployments and sameSite lax', () => {
  const httpsProd = adminConfig({
    env: fakeEnv({ NODE_ENV: 'production', PUBLIC_URL: 'https://koethen-cms.sturahsa.de' }),
  });
  assert.equal(httpsProd.auth?.cookie?.secure, true);
  assert.equal(httpsProd.auth?.cookie?.sameSite, 'lax');

  const localHttp = adminConfig({
    env: fakeEnv({ NODE_ENV: 'production' }),
  });
  assert.equal(localHttp.auth?.cookie?.secure, false);
  assert.equal(localHttp.auth?.cookie?.sameSite, 'lax');
});
