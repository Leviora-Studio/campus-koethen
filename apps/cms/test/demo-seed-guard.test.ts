// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';

import { shouldRunDemoSeed } from '../src/bootstrap/demo-seed-guard';

test('demo seed is off unless explicitly enabled', () => {
  assert.equal(shouldRunDemoSeed({}), false);
  assert.equal(shouldRunDemoSeed({ SEED_DEMO_CONTENT: 'false' }), false);
});

test('allows demo seed in local development and local docker without public deployment URL', () => {
  assert.equal(shouldRunDemoSeed({ SEED_DEMO_CONTENT: 'true', NODE_ENV: 'development' }), true);
  assert.equal(shouldRunDemoSeed({ SEED_DEMO_CONTENT: 'true', NODE_ENV: 'production' }), true);
  assert.equal(
    shouldRunDemoSeed({
      SEED_DEMO_CONTENT: 'true',
      NODE_ENV: 'production',
      PUBLIC_URL: 'http://localhost:21337',
    }),
    true,
  );
});

test('refuses demo seed whenever a non-loopback PUBLIC_URL is configured, regardless of NODE_ENV', () => {
  for (const env of [
    {
      SEED_DEMO_CONTENT: 'true',
      NODE_ENV: 'production',
      PUBLIC_URL: 'https://koethen-cms.sturahsa.de',
    },
    {
      SEED_DEMO_CONTENT: 'true',
      NODE_ENV: 'staging',
      PUBLIC_URL: 'https://koethen-cms.sturahsa.de',
    },
    { SEED_DEMO_CONTENT: 'true', PUBLIC_URL: 'https://koethen-cms.sturahsa.de' },
  ]) {
    assert.throws(() => shouldRunDemoSeed(env), /SEED_DEMO_CONTENT/);
  }
});
