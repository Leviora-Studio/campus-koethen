// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';

/**
 * AGENTS.md § 2.1, Nextcloud Talk: no Talk content, no membership, no Talk
 * identifier except the editorial `joinUrl` and no Talk credentials reach a
 * Campus Köthen backend or Strapi (`docs/community-groups.md`).
 *
 * The Campus API only *serves* editorial data (categories, flags,
 * guidelines); it never receives anything from the app. This static check
 * fails on the commit that would open such a path — a write route on the
 * community module, a Talk API path, a credential field or a Talk chat or
 * participant field anywhere in backend or CMS sources.
 */
const repo = path.resolve(__dirname, '..', '..', '..', '..', '..');
const roots = [path.join(repo, 'apps', 'backend', 'src'), path.join(repo, 'apps', 'cms', 'src')];

const forbidden: ReadonlyArray<[RegExp, string]> = [
  [/spreed/i, 'Talk API path'],
  [/\/ocs\/v[12]\.php/, 'OCS API path'],
  [/remote\.php/, 'WebDAV path'],
  [/app[-_ ]?password/i, 'app password'],
  [/loginName/, 'Nextcloud login name'],
  [/\bactorId\b|\bactorType\b/, 'Talk message author'],
  [/\bparticipantType\b|\battendeeId\b/, 'Talk membership'],
  [/\bunreadMessages\b|\blastMessage\b/, 'Talk chat state'],
];

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((entry) => {
    const full = path.join(dir, entry);
    if (statSync(full).isDirectory()) return sources(full);
    return /\.(ts|js|json)$/.test(entry) && !entry.endsWith('.spec.ts') ? [full] : [];
  });
}

describe('Talk boundary (community groups)', () => {
  it('no backend or CMS source touches Talk APIs, credentials or chat data', () => {
    const hits: string[] = [];
    const files = roots.flatMap(sources);
    // Guards against a vacuous pass if the roots ever move.
    expect(files.length).toBeGreaterThan(50);
    expect(files.some((f) => f.endsWith('community.service.ts'))).toBe(true);
    for (const file of files) {
      const text = readFileSync(file, 'utf8');
      for (const [pattern, what] of forbidden) {
        if (pattern.test(text)) hits.push(`${path.relative(repo, file)}: ${what}`);
      }
    }
    expect(hits).toEqual([]);
  });

  it('the community controller only answers GET requests', () => {
    const controller = readFileSync(path.join(__dirname, 'community.controller.ts'), 'utf8');
    expect(controller).toMatch(/@Get\(/);
    expect(controller).not.toMatch(/@(Post|Put|Patch|Delete|All|Body)\(/);
  });

  it('Strapi stores only editorial fields for community groups', () => {
    const api = path.join(repo, 'apps', 'cms', 'src', 'api');
    const attributes = (name: string): string[] =>
      Object.keys(
        (
          JSON.parse(
            readFileSync(path.join(api, name, 'content-types', name, 'schema.json'), 'utf8'),
          ) as { attributes: Record<string, unknown> }
        ).attributes,
      ).sort();
    expect(attributes('community-group-flag')).toEqual(
      ['editorLabel', 'joinUrl', 'kind', 'note', 'sortOrder'].sort(),
    );
    expect(attributes('community-category')).toEqual(['isActive', 'name', 'slug', 'sortOrder']);
    expect(attributes('community-guidelines')).toEqual(['body', 'title']);
  });
});
