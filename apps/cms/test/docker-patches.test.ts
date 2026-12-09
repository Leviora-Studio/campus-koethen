import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const root = path.resolve(__dirname, '../../..');
const workspace = readFileSync(path.join(root, 'pnpm-workspace.yaml'), 'utf8');
const patches = [...workspace.matchAll(/^\s+[^#\n]+:\s+(patches\/[^\s]+\.patch)$/gm)].map(
  (match) => match[1]!,
);

for (const component of ['backend', 'cms']) {
  test(`${component} dependency image includes every configured package patch before installation`, () => {
    assert.ok(patches.length > 0, 'The check must discover the workspace patch configuration.');
    const dockerfile = readFileSync(path.join(root, `apps/${component}/Dockerfile`), 'utf8');
    const beforeInstall = dockerfile.split(/^RUN pnpm install/m)[0]!;
    const copies = [...beforeInstall.matchAll(/^COPY\s+(\S+)\s+(\S+)\s*$/gm)];
    for (const patch of patches) {
      assert.ok(existsSync(path.join(root, patch)), `Configured patch does not exist: ${patch}`);
      assert.ok(
        copies.some(
          ([, source, destination]) =>
            (source === patch && destination === 'patches/') ||
            (source === 'patches/' && destination === 'patches/') ||
            (source === '.' && destination === '.'),
        ),
        `Missing ${patch} in ${component}'s dependency build context`,
      );
    }
  });
}

// pnpm runs every install of the image build with full access to the build
// context. A version number names it; only a content hash says which bytes
// that is — the same reasoning as the base image's digest.
for (const component of ['backend', 'cms']) {
  test(`${component} image installs pnpm by content, at the version the workspace pins`, () => {
    const dockerfile = readFileSync(path.join(root, `apps/${component}/Dockerfile`), 'utf8');
    const manifest = JSON.parse(readFileSync(path.join(root, 'package.json'), 'utf8')) as {
      packageManager: string;
    };

    const version = /^ARG PNPM_VERSION=(\S+)$/m.exec(dockerfile)?.[1];
    assert.equal(`pnpm@${version}`, manifest.packageManager);
    assert.match(dockerfile, /^ARG PNPM_INTEGRITY=sha512-[A-Za-z0-9+/]{86}==$/m);
    // Never straight from the registry by name: that skips the check.
    assert.doesNotMatch(dockerfile, /npm install[^\n]*\bpnpm@/);
    assert.match(dockerfile, /npm install[^\n]*"\.\/pnpm-\$\{PNPM_VERSION\}\.tgz"/);
  });
}
