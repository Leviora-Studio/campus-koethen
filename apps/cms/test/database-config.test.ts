// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { Core } from '@strapi/strapi';

import databaseConfig from '../config/database';

type Env = Core.Config.Shared.ConfigParams['env'];

// Minimal stand-in for Strapi's `env` helper: only the accessors config/database.ts uses.
function fakeEnv(values: Record<string, string>): Env {
  const has = (key: string) => Object.prototype.hasOwnProperty.call(values, key);
  const read = (key: string, fallback?: unknown) => (has(key) ? values[key] : fallback);
  return Object.assign(read, {
    int: (key: string, fallback?: number) => (has(key) ? Number(values[key]) : fallback),
    bool: (key: string, fallback?: boolean) => (has(key) ? values[key] === 'true' : fallback),
  }) as unknown as Env;
}

function load(values: Record<string, string>): { connection: { client: string } } {
  return databaseConfig({ env: fakeEnv(values) }) as unknown as { connection: { client: string } };
}

// The editorial guards take a PostgreSQL advisory lock
// (`pg_advisory_xact_lock`), and `pg` is the only database driver this
// package installs. The Strapi template's SQLite default could never start,
// and where it did, every channel and calendar save failed on that lock.
test('the CMS runs on PostgreSQL when nothing is configured', () => {
  assert.equal(load({}).connection.client, 'postgres');
  assert.equal(load({ DATABASE_CLIENT: 'postgres' }).connection.client, 'postgres');
});

for (const client of ['sqlite', 'mysql', 'better-sqlite3', '']) {
  test(`DATABASE_CLIENT="${client}" is refused before Strapi starts`, () => {
    assert.throws(() => load({ DATABASE_CLIENT: client }), /PostgreSQL/);
  });
}
