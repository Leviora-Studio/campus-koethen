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
  for (const bundle of ['router.cjs.js', 'router.js', 'router.umd.js', 'router.umd.min.js']) {
    const source = readFileSync(path.join(path.dirname(routerPath), bundle), 'utf8');
    if (bundle !== 'router.umd.min.js') {
      assert.match(source, /removeTrailingSlash\(matchedPathname, 1\)/, bundle);
      assert.match(source, /removeTrailingSlash\(pathname\)/, bundle);
      // Upstream also routes relative resolution through the linear helper.
      assert.match(source, /removeTrailingSlash\(fromPathname\)/, bundle);
    }
    assert.doesNotMatch(source, /\.replace\(\/\\\/\+\$\//, bundle);
    assert.doesNotMatch(source, /\.replace\(\/\(\.\)\\\/\+\$\//, bundle);
  }

  const router = fromReactRouter('@remix-run/router') as {
    matchPath: (pattern: string, pathname: string) => { pathnameBase: string } | null;
    normalizePathname: (input: string) => string;
    resolvePath: (to: string, fromPathname?: string) => { pathname: string };
  };
  assert.equal(
    router.matchPath('/admin/content/*', '/admin/content/posts/')?.pathnameBase,
    '/admin/content',
  );
  assert.equal(router.matchPath('/', '/')?.pathnameBase, '/');
  assert.equal(router.normalizePathname('/admin/settings///'), '/admin/settings');
  assert.equal(router.resolvePath('..', '/admin/settings///').pathname, '/admin');
});

test('resolving against a path full of slashes stays linear', () => {
  const router = fromReactRouter('@remix-run/router') as {
    resolvePath: (to: string, fromPathname?: string) => { pathname: string };
  };
  // The quadratic RegExp needs seconds for this; the linear scan, milliseconds.
  const hostile = '/'.repeat(200_000) + 'x';
  const started = performance.now();
  router.resolvePath('child', hostile);
  assert.ok(performance.now() - started < 500, 'resolvePath must not backtrack on slashes');
});
