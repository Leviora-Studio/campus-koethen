// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { JOIN_URL_PATTERN, mapCategories, mapGroupFlags, mapGuidelines } from './community.strapi';

const category = (slug: string, name: string, over: Record<string, unknown> = {}) => ({
  id: 7,
  documentId: `doc-${slug}`,
  slug,
  name,
  isActive: true,
  sortOrder: 0,
  locale: 'de',
  ...over,
});

const flag = (token: string, kind: string, over: Record<string, unknown> = {}) => ({
  id: 3,
  documentId: `doc-${token}`,
  joinUrl: `https://cloud.hs-anhalt.de/call/${token}`,
  kind,
  sortOrder: 0,
  editorLabel: 'Nur intern',
  note: 'Interne Notiz',
  ...over,
});

describe('join URL pattern', () => {
  it('accepts only https://cloud.hs-anhalt.de/call/<token>', () => {
    expect(JOIN_URL_PATTERN.test('https://cloud.hs-anhalt.de/call/abcd2345')).toBe(true);
    for (const bad of [
      'http://cloud.hs-anhalt.de/call/abcd2345',
      'https://evil.example/call/abcd2345',
      'https://cloud.hs-anhalt.de.evil.example/call/abcd2345',
      'https://cloud.hs-anhalt.de/call/abcd2345/',
      'https://cloud.hs-anhalt.de/call/abcd2345?x=1',
      'https://cloud.hs-anhalt.de/index.php/call/abcd2345',
      'https://cloud.hs-anhalt.de/call/../x',
    ]) {
      expect(JOIN_URL_PATTERN.test(bad)).toBe(false);
    }
  });
});

describe('mapCategories', () => {
  it('serves slug and name only, sorted by sortOrder then name', () => {
    const result = mapCategories(
      [
        category('sport', 'Sport', { sortOrder: 2 }),
        category('freizeit', 'Freizeit', { sortOrder: 1 }),
        category('ag', 'AG', { sortOrder: 1 }),
      ],
      null,
    );
    expect(result).toEqual({
      data: [
        { slug: 'ag', name: 'AG' },
        { slug: 'freizeit', name: 'Freizeit' },
        { slug: 'sport', name: 'Sport' },
      ],
      translationFallback: false,
    });
    expect(Object.keys(result.data[0]!)).toEqual(['slug', 'name']);
  });

  it('overlays the requested locale and falls back to German per entry', () => {
    const result = mapCategories(
      [category('freizeit', 'Freizeit'), category('lerngruppe', 'Lerngruppe')],
      [category('freizeit', 'Leisure', { locale: 'en' })],
    );
    expect(result.data).toEqual([
      { slug: 'freizeit', name: 'Leisure' },
      { slug: 'lerngruppe', name: 'Lerngruppe' },
    ]);
    expect(result.translationFallback).toBe(true);
  });

  it('drops invalid, inactive and duplicate entries instead of failing the list', () => {
    const result = mapCategories(
      [
        category('freizeit', 'Freizeit'),
        category('Kaputt', 'Kaputt'),
        category('leer', '   '),
        category('alt', 'Alt', { isActive: false }),
        category('freizeit', 'Doppelt'),
        category('lang', 'x'.repeat(81)),
        'kein Objekt',
      ],
      null,
    );
    expect(result.data).toEqual([{ slug: 'freizeit', name: 'Freizeit' }]);
  });
});

describe('mapGroupFlags', () => {
  it('splits recommended and hidden and never serves internal fields', () => {
    const result = mapGroupFlags([
      flag('bbbb2222', 'recommended', { sortOrder: 2 }),
      flag('aaaa1111', 'recommended', { sortOrder: 1 }),
      flag('cccc3333', 'hidden'),
    ]);
    expect(result).toEqual({
      recommended: [
        { joinUrl: 'https://cloud.hs-anhalt.de/call/aaaa1111', sortOrder: 1 },
        { joinUrl: 'https://cloud.hs-anhalt.de/call/bbbb2222', sortOrder: 2 },
      ],
      hidden: [{ joinUrl: 'https://cloud.hs-anhalt.de/call/cccc3333' }],
    });
    const serialised = JSON.stringify(result);
    expect(serialised).not.toContain('Nur intern');
    expect(serialised).not.toContain('Interne Notiz');
    expect(serialised).not.toContain('documentId');
  });

  it('drops entries with a foreign host or an unknown kind', () => {
    const result = mapGroupFlags([
      flag('aaaa1111', 'recommended', { joinUrl: 'https://evil.example/call/aaaa1111' }),
      flag('bbbb2222', 'pinned'),
      { kind: 'hidden' },
    ]);
    expect(result).toEqual({ recommended: [], hidden: [] });
  });

  it('treats a group that is both recommended and hidden as hidden', () => {
    const result = mapGroupFlags([flag('aaaa1111', 'recommended'), flag('aaaa1111', 'hidden')]);
    expect(result.recommended).toEqual([]);
    expect(result.hidden).toEqual([{ joinUrl: 'https://cloud.hs-anhalt.de/call/aaaa1111' }]);
  });
});

describe('mapGuidelines', () => {
  const body = [
    { type: 'paragraph', children: [{ type: 'text', text: 'Seid freundlich.' }] },
    { type: 'code', children: [{ type: 'text', text: 'x' }] },
  ];

  it('maps title and sanitised body', () => {
    const result = mapGuidelines({ id: 1, documentId: 'g', title: 'Regeln', body });
    expect(result).toEqual({
      data: {
        title: 'Regeln',
        body: [{ type: 'paragraph', children: [{ type: 'text', text: 'Seid freundlich.' }] }],
      },
      droppedBlockTypes: ['code'],
    });
  });

  it('serves null for a missing, empty or malformed entry', () => {
    expect(mapGuidelines(null).data).toBeNull();
    expect(mapGuidelines({ title: '', body }).data).toBeNull();
    expect(mapGuidelines({ title: 'Regeln', body: [] }).data).toBeNull();
    expect(mapGuidelines({ title: 'Regeln', body: 'Text' }).data).toBeNull();
  });
});
