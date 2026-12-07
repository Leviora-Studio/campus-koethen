// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { test } from 'node:test';

/** The version of the esbuild a given package of Strapi's build chain loads. */
function esbuildFor(...chain: string[]): string {
  let from = createRequire(createRequire(__filename).resolve('@strapi/strapi'));
  for (const name of chain) from = createRequire(from.resolve(name));
  const manifest = from.resolve('esbuild/package.json');
  return (JSON.parse(readFileSync(manifest, 'utf8')) as { version: string }).version;
}

function atLeast(version: string, minimum: string): boolean {
  const [a, b, c] = version.split('.').map(Number);
  const [x, y, z] = minimum.split('.').map(Number);
  return a! !== x! ? a! > x! : b! !== y! ? b! > y! : c! >= z!;
}

// esbuild before 0.27 ships a binary built with Go 1.23, whose standard library
// carries fixable HIGH/CRITICAL advisories the image scan rejects. The binary
// travels into the CMS runtime image as a dependency of Strapi's Vite.
test("every esbuild in Strapi's build chain is built with a current Go toolchain", () => {
  for (const chain of [['vite'], ['esbuild-loader'], ['esbuild-register']]) {
    const version = esbuildFor(...chain);
    assert.ok(
      atLeast(version, '0.28.2'),
      `${chain.join(' → ')} loads esbuild ${version}; expected 0.28.2 or later`,
    );
  }
  assert.ok(path.isAbsolute(createRequire(__filename).resolve('@strapi/strapi')));
});
