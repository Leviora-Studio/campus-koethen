// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';

import categorySchema from '../src/api/community-category/content-types/community-category/schema.json';
import flagSchema from '../src/api/community-group-flag/content-types/community-group-flag/schema.json';
import guidelinesSchema from '../src/api/community-guidelines/content-types/community-guidelines/schema.json';

type Attribute = {
  type: string;
  required?: boolean;
  unique?: boolean;
  regex?: string;
  maxLength?: number;
  default?: unknown;
  enum?: string[];
  private?: boolean;
  pluginOptions?: { i18n?: { localized?: boolean } };
};

type Schema = {
  kind: string;
  info: { singularName: string };
  options: { draftAndPublish: boolean };
  pluginOptions?: { i18n?: { localized?: boolean } };
  attributes: Record<string, Attribute>;
};

const category = categorySchema as Schema;
const flag = flagSchema as Schema;
const guidelines = guidelinesSchema as Schema;

test('community-category: localised name, stable slug, active state and sort order only', () => {
  assert.equal(category.kind, 'collectionType');
  assert.equal(category.options.draftAndPublish, true);
  assert.equal(category.pluginOptions?.i18n?.localized, true);
  assert.deepEqual(Object.keys(category.attributes), ['name', 'slug', 'isActive', 'sortOrder']);

  const { name, slug, isActive, sortOrder } = category.attributes;
  assert.equal(name!.type, 'string');
  assert.equal(name!.required, true);
  assert.equal(name!.maxLength, 80);
  assert.equal(name!.pluginOptions?.i18n?.localized, true);

  assert.equal(slug!.required, true);
  assert.equal(slug!.unique, true);
  assert.equal(slug!.pluginOptions?.i18n?.localized, false);
  assert.match('lerngruppe', new RegExp(slug!.regex!));
  assert.doesNotMatch('Lern Gruppe', new RegExp(slug!.regex!));

  assert.equal(isActive!.type, 'boolean');
  assert.equal(isActive!.default, true);
  assert.equal(isActive!.pluginOptions?.i18n?.localized, false);
  assert.equal(sortOrder!.type, 'integer');
  assert.equal(sortOrder!.default, 0);
  assert.equal(sortOrder!.pluginOptions?.i18n?.localized, false);
});

test('community-group-flag: not localised, draft and publish, internal fields stay private', () => {
  assert.equal(flag.kind, 'collectionType');
  assert.equal(flag.options.draftAndPublish, true);
  assert.equal(flag.pluginOptions?.i18n?.localized ?? false, false);
  assert.deepEqual(Object.keys(flag.attributes), [
    'joinUrl',
    'kind',
    'editorLabel',
    'note',
    'sortOrder',
  ]);
  const { joinUrl, kind, editorLabel, note, sortOrder } = flag.attributes;
  assert.equal(joinUrl!.required, true);
  assert.equal(joinUrl!.unique, true);
  assert.equal(kind!.type, 'enumeration');
  assert.deepEqual(kind!.enum, ['recommended', 'hidden']);
  assert.equal(kind!.required, true);
  assert.equal(editorLabel!.maxLength, 120);
  // `private` keeps both fields out of every Content API response, so even a
  // token with broader rights could never hand them to the Campus API.
  assert.equal(editorLabel!.private, true);
  assert.equal(note!.type, 'text');
  assert.equal(note!.private, true);
  assert.equal(sortOrder!.type, 'integer');
  assert.equal(sortOrder!.default, 0);
});

test('community-group-flag: joinUrl accepts only Talk links of cloud.hs-anhalt.de', () => {
  const pattern = new RegExp(flag.attributes.joinUrl!.regex!);
  for (const valid of [
    'https://cloud.hs-anhalt.de/call/abcd2345',
    'https://cloud.hs-anhalt.de/call/x7k9m2pq',
    'https://cloud.hs-anhalt.de/call/AbC23dEf',
  ]) {
    assert.match(valid, pattern, valid);
  }
  for (const invalid of [
    'http://cloud.hs-anhalt.de/call/abcd2345',
    'https://cloud.hs-anhalt.de.evil.example/call/abcd2345',
    'https://evil.example/call/abcd2345',
    'https://cloud.hs-anhalt.de:8443/call/abcd2345',
    'https://user@cloud.hs-anhalt.de/call/abcd2345',
    'https://cloud.hs-anhalt.de/call/abcd2345/',
    'https://cloud.hs-anhalt.de/call/abcd2345?x=1',
    'https://cloud.hs-anhalt.de/call/abcd2345#chat',
    'https://cloud.hs-anhalt.de/index.php/call/abcd2345',
    'https://cloud.hs-anhalt.de/s/abcd2345',
    'https://cloud.hs-anhalt.de/call/',
    'https://cloud.hs-anhalt.de/call/../apps',
    ' https://cloud.hs-anhalt.de/call/abcd2345',
  ]) {
    assert.doesNotMatch(invalid, pattern, invalid);
  }
});

test('community-guidelines: localised single type with title and blocks body', () => {
  assert.equal(guidelines.kind, 'singleType');
  assert.equal(guidelines.options.draftAndPublish, true);
  assert.equal(guidelines.pluginOptions?.i18n?.localized, true);
  assert.deepEqual(Object.keys(guidelines.attributes), ['title', 'body']);
  assert.equal(guidelines.attributes.title!.type, 'string');
  assert.equal(guidelines.attributes.title!.required, true);
  assert.equal(guidelines.attributes.title!.pluginOptions?.i18n?.localized, true);
  assert.equal(guidelines.attributes.body!.type, 'blocks');
  assert.equal(guidelines.attributes.body!.required, true);
  assert.equal(guidelines.attributes.body!.pluginOptions?.i18n?.localized, true);
});

test('no bootstrap step grants rights on the community types', () => {
  // Only the super admin sees the new types until roles are granted by hand.
  const sources = ['src/index.ts', 'src/bootstrap/seed.ts', 'src/bootstrap/locales.ts'].map(
    (file) => readFileSync(join(__dirname, '..', file), 'utf8'),
  );
  for (const source of sources) {
    assert.doesNotMatch(source, /community-(category|group-flag|guidelines)/);
  }
});
