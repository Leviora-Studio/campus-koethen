import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

const fromStrapi = createRequire(require.resolve('@strapi/strapi'));
const fromAdmin = createRequire(fromStrapi.resolve('@strapi/admin/strapi-admin'));
const fromReactRouter = createRequire(fromAdmin.resolve('react-router'));
const routerPath = fromReactRouter.resolve('@remix-run/router');

test('Strapi uses the linear trailing-slash handling in its router bundles', () => {
  for (const bundle of ['router.cjs.js', 'router.js']) {
    const source = readFileSync(path.join(path.dirname(routerPath), bundle), 'utf8');
    assert.match(source, /removeTrailingSlash\(matchedPathname, 1\)/);
    assert.match(source, /removeTrailingSlash\(pathname\)/);
  }

  const router = fromReactRouter('@remix-run/router') as {
    matchPath: (pattern: string, pathname: string) => { pathnameBase: string } | null;
    normalizePathname: (input: string) => string;
  };
  assert.equal(
    router.matchPath('/admin/content/*', '/admin/content/posts/')?.pathnameBase,
    '/admin/content',
  );
  assert.equal(router.matchPath('/', '/')?.pathnameBase, '/');
  assert.equal(router.normalizePathname('/admin/settings///'), '/admin/settings');
});
