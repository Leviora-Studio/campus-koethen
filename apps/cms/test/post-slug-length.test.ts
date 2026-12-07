// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';

/**
 * Reactions and poll votes are stored per post slug in `VarChar(100)`, the
 * Campus API accepts at most 100 characters per slug there, and the edge
 * routes only `[a-z0-9-]{1,100}`. A longer slug made one batch request of
 * the app fail for every post in it, and no one could react on that post.
 */
test('a post slug fits the reactions and polls of the Campus API', () => {
  const schema = JSON.parse(
    readFileSync(
      join(__dirname, '..', 'src', 'api', 'post', 'content-types', 'post', 'schema.json'),
      'utf8',
    ),
  ) as { attributes: { slug: { maxLength?: number } } };

  const maxLength = schema.attributes.slug.maxLength;
  assert.ok(maxLength !== undefined && maxLength <= 100, `maxLength is ${maxLength}`);
});
