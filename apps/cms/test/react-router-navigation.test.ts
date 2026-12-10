import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';

// Strapi requires React Router 6; the fixes for GHSA-wrjc-x8rr-h8h6, GHSA-7m2v-44vx-v55w
// and GHSA-337j-9hxr-rhxg exist upstream only from 7.18. These tests check the local
// backports in the copies Strapi's admin actually resolves.
const fromStrapi = createRequire(require.resolve('@strapi/strapi'));
const fromAdmin = createRequire(fromStrapi.resolve('@strapi/admin/strapi-admin'));
const reactRouterPath = fromAdmin.resolve('react-router');
const reactRouterDomPath = fromAdmin.resolve('react-router-dom');
const fromReactRouter = createRequire(reactRouterPath);
const routerPath = fromReactRouter.resolve('@remix-run/router');

type Router = {
  initialize(): Router;
  navigate(to: string): Promise<void>;
  state: { location: { pathname: string }; errors: Record<string, unknown> | null };
};
type RemixRouter = {
  createRouter(init: unknown): Router;
  createMemoryHistory(options?: { initialEntries?: string[] }): unknown;
  redirect(location: string): Response;
  resolvePath(to: string, fromPathname?: string): { pathname: string };
  joinPaths(paths: string[]): string;
};
const router = fromReactRouter('@remix-run/router') as RemixRouter;

const bundle = (entry: string, file: string) =>
  readFileSync(path.join(path.dirname(entry), file), 'utf8');

/** The source of `function <name>(…) { … }`, found by matching its braces. */
function functionSource(source: string, name: string): string {
  const start = source.indexOf(`function ${name}(`);
  assert.ok(start >= 0, `${name} is in the bundle`);
  let depth = 0;
  for (let i = source.indexOf('{', start); i < source.length; i++) {
    if (source[i] === '{') depth++;
    if (source[i] === '}' && --depth === 0) return source.slice(start, i + 1);
  }
  throw new Error(`${name} has no end`);
}

function memoryRouter(redirectTo: string): Router {
  return router
    .createRouter({
      history: router.createMemoryHistory({ initialEntries: ['/'] }),
      routes: [
        {
          id: 'root',
          path: '/',
          loader: () => null,
          children: [
            { id: 'go', path: 'go', loader: () => router.redirect(redirectTo) },
            { id: 'rest', path: '*', loader: () => null },
          ],
        },
      ],
    })
    .initialize();
}

test('a path with a backslash after a slash cannot leave the origin', () => {
  // A browser reads "/\evil" as "//evil", a protocol-relative URL to another host.
  assert.equal(router.resolvePath('/\\evil.example').pathname, '/evil.example');
  assert.equal(router.resolvePath('\\\\evil.example').pathname, '/evil.example');
  assert.equal(router.resolvePath('\\evil.example').pathname, '/evil.example');
  assert.equal(router.joinPaths(['/admin', '\\\\evil.example']), '/admin/evil.example');
  assert.equal(router.resolvePath('/admin/content').pathname, '/admin/content');
});

test('the data router refuses a navigation that only turns external once a tab is dropped', async () => {
  const r = memoryRouter('/admin');
  await assert.rejects(r.navigate('/\t/evil.example'), /External navigation is not allowed/);
  await r.navigate('/admin/content');
  assert.equal(r.state.location.pathname, '/admin/content');
});

test('a loader redirect to "/\\t/evil" is refused, an explicit one is not', async () => {
  const hostile = memoryRouter('/\t/evil.example');
  await assert.rejects(hostile.navigate('/go'), /External navigation is not allowed/);
  assert.notEqual(hostile.state.location.pathname, '/\t/evil.example');

  const inside = memoryRouter('/admin/settings');
  await inside.navigate('/go');
  assert.equal(inside.state.location.pathname, '/admin/settings');
});

test('every router bundle carries the navigation checks', async () => {
  for (const file of ['router.js', 'router.cjs.js', 'router.umd.js']) {
    const source = bundle(routerPath, file);
    assert.match(
      source,
      /ABSOLUTE_URL_REGEX = \/\^\(\?:\[a-z\]\[a-z0-9\+\.-\]\*:\|\[\\\\\/\]\{2\}\)\/i/,
    );
    assert.match(source, /path\.replace\(\/\[\\\\\/\]\{2,\}\/g, "\/"\)/);
    assert.match(
      source,
      /validateNavigationTarget\(originalLocation, location, redirectFromUrl, "allow-explicit"\)/,
    );
    assert.match(source, /init\.history\.createURL\("\/"\), "reject"\)/);
  }

  // Minified UMD production bundle must carry identical runtime behaviour.
  const umdMin = bundle(routerPath, 'router.umd.min.js');
  const mod = { exports: {} as Partial<RemixRouter> };
  vm.runInNewContext(umdMin, {
    module: mod,
    exports: mod.exports,
    URL,
    Headers,
    Response,
    Request,
    AbortController,
  });
  const minRouter = mod.exports as RemixRouter;
  assert.equal(minRouter.resolvePath('/\\evil.example').pathname, '/evil.example');
  assert.equal(minRouter.joinPaths(['/admin', '\\\\evil.example']), '/admin/evil.example');
  const hostile = minRouter
    .createRouter({
      history: minRouter.createMemoryHistory({ initialEntries: ['/'] }),
      routes: [
        {
          id: 'root',
          path: '/',
          loader: () => null,
          children: [
            { id: 'go', path: 'go', loader: () => minRouter.redirect('/\t/evil.example') },
            { id: 'rest', path: '*', loader: () => null },
          ],
        },
      ],
    })
    .initialize();
  await assert.rejects(hostile.navigate('/\t/evil.example'), /External navigation is not allowed/);
  await assert.rejects(hostile.navigate('/go'), /External navigation is not allowed/);
});

test('useNavigate outside a data router checks the target before it pushes', () => {
  for (const file of [
    'index.js',
    'react-router.development.js',
    'umd/react-router.development.js',
  ]) {
    const source = bundle(reactRouterPath, file);
    assert.match(
      source,
      /validateNavigationTarget\(navigationTargetPath\(to\), navigator\.createHref\(path\), getNavigatorCurrentUrl\(navigator\), "reject"\);\s*\(!!options\.replace \? navigator\.replace : navigator\.push\)/,
      file,
    );
  }
  for (const file of ['react-router.production.min.js', 'umd/react-router.production.min.js']) {
    const source = bundle(reactRouterPath, file);
    assert.match(source, /External navigation is not allowed/, file);
    assert.match(source, /validateNavigationTarget\(/, file);
  }

  const source = bundle(reactRouterPath, 'index.js');
  const helpers = [
    'isSameNavigationOrigin',
    'isExplicitNavigationUrl',
    'validateNavigationTarget',
    'navigationTargetPath',
    'getNavigatorCurrentUrl',
  ]
    .map((name) => functionSource(source, name))
    .join('\n');
  const context = vm.createContext({ URL });
  vm.runInContext(helpers, context);
  const check = (to: unknown) =>
    vm.runInContext(
      'validateNavigationTarget(navigationTargetPath(to), navigationTargetPath(to), getNavigatorCurrentUrl({ createHref: (p) => p }), "reject")',
      Object.assign(context, { to }),
    );
  assert.throws(() => check('/\t/evil.example'), /External navigation is not allowed/);
  assert.throws(() => check('//evil.example'), /External navigation is not allowed/);
  assert.doesNotThrow(() => check('/admin/content?x=1#y'));
  assert.doesNotThrow(() => check({ pathname: '/admin', search: 'tab=2' }));
});

test('<Link> treats a target that starts with "\\\\" as protocol-relative', () => {
  for (const file of [
    'index.js',
    'react-router-dom.development.js',
    'umd/react-router-dom.development.js',
  ]) {
    const source = bundle(reactRouterDomPath, file);
    const literal = /const ABSOLUTE_URL_REGEX = (\/.+\/i);/.exec(source)?.[1];
    assert.ok(literal, file);
    const absolute = vm.runInNewContext(literal) as RegExp;
    assert.ok(absolute.test('\\\\evil.example'), file);
    assert.ok(absolute.test('/\\evil.example'), file);
    assert.ok(absolute.test('https://cms.example/admin'), file);
    assert.ok(!absolute.test('/admin/content'), file);
    assert.match(
      source,
      /\/\^\[\\\\\/\]\{2\}\/\.test\(to\) \? new URL\(currentUrl\.protocol \+ to\.replace/,
      file,
    );
  }
  for (const file of [
    'react-router-dom.production.min.js',
    'umd/react-router-dom.production.min.js',
  ]) {
    const source = bundle(reactRouterDomPath, file);
    assert.match(source, /\^\(\?:\[a-z\]\[a-z0-9\+\.-\]\*:\|\[\\\\\/\]\{2\}\)\/i/, file);
    assert.match(source, /\/\^\[\\\\\/\]\{2\}\/\.test\(/, file);
    assert.match(
      source,
      /EvalError.*RangeError.*ReferenceError.*SyntaxError.*TypeError.*URIError/,
      file,
    );
  }
});

test('hydration errors rebuild only the built-in Error types', () => {
  for (const file of [
    'index.js',
    'react-router-dom.development.js',
    'umd/react-router-dom.development.js',
  ]) {
    const source = bundle(reactRouterDomPath, file);
    const deserialize = functionSource(source, 'deserializeErrors');
    let constructed = false;
    const context = vm.createContext({
      window: {
        TypeError,
        Image: function Image() {
          constructed = true;
        },
      },
      UNSAFE_ErrorResponseImpl: class {},
      router: { UNSAFE_ErrorResponseImpl: class {} },
    });
    vm.runInContext(deserialize, context);
    const errors = vm.runInContext(
      `deserializeErrors({
        a: { __type: "Error", __subType: "Image", message: "x" },
        b: { __type: "Error", __subType: "TypeError", message: "y" },
      })`,
      context,
    ) as Record<string, Error>;
    assert.equal(constructed, false, file);
    assert.equal(errors.a.message, 'x', file);
    assert.ok(errors.b instanceof TypeError, file);
  }
});
