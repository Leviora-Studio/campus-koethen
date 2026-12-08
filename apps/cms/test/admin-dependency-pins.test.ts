import assert from 'node:assert/strict';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

const fromStrapi = createRequire(require.resolve('@strapi/strapi'));
const fromAdmin = createRequire(fromStrapi.resolve('@strapi/admin/strapi-admin'));

function packageJsonOf(entry: string): { name: string; version: string } {
  for (let dir = path.dirname(entry); dir !== path.dirname(dir); dir = path.dirname(dir)) {
    const file = path.join(dir, 'package.json');
    if (existsSync(file)) {
      const json = JSON.parse(readFileSync(file, 'utf8')) as { name?: string; version: string };
      if (json.name) return json as { name: string; version: string };
    }
  }
  throw new Error(`no package.json above ${entry}`);
}

test('broadcast-channel clears its temp folder without rimraf (and so without glob 7)', async () => {
  const fromReactQuery = createRequire(fromAdmin.resolve('react-query'));
  const entry = fromReactQuery.resolve('broadcast-channel');
  const root = path.resolve(path.dirname(entry), '../..');
  // Under Node the method chooser loads src/methods/node.js; the dist copies follow it.
  for (const file of [
    'src/methods/node.js',
    'dist/lib/methods/node.js',
    'dist/es/methods/node.js',
  ]) {
    assert.doesNotMatch(
      readFileSync(path.join(root, file), 'utf8'),
      /require\(['"]rimraf['"]\)/,
      file,
    );
  }

  // The module reads os.tmpdir() once, when it loads.
  const tmp = mkdtempSync(path.join(os.tmpdir(), 'bc-'));
  const previous = process.env.TMPDIR;
  process.env.TMPDIR = tmp;
  try {
    const folder = path.join(tmp, 'pubkey.bc', 'channel', 'readers');
    mkdirSync(folder, { recursive: true });
    writeFileSync(path.join(folder, 'reader'), '');
    const channel = fromReactQuery('broadcast-channel') as {
      clearNodeFolder(options: { type: 'node' }): Promise<boolean>;
    };
    assert.equal(await channel.clearNodeFolder({ type: 'node' }), true);
    assert.equal(existsSync(path.join(tmp, 'pubkey.bc', 'channel')), false);
  } finally {
    if (previous === undefined) delete process.env.TMPDIR;
    else process.env.TMPDIR = previous;
    rmSync(tmp, { recursive: true, force: true });
  }
});

test("Strapi's MCP transport runs on a fixed @hono/node-server 2.x", async () => {
  const fromCore = createRequire(fromStrapi.resolve('@strapi/core'));
  const fromMcp = createRequire(fromCore.resolve('@modelcontextprotocol/node'));
  const entry = fromMcp.resolve('@hono/node-server');
  const { version } = packageJsonOf(entry);
  const [major, minor, patch] = version.split('.').map(Number);
  // 2.1.6 fixes GHSA-rmxm-3fg6-px4f, GHSA-jpvv-r467-5p4w and GHSA-qv5m-9pm6-hqp3.
  assert.ok(major === 2 && (minor > 1 || (minor === 1 && patch >= 6)), version);

  // The one API the transport uses keeps its v1 shape.
  const { getRequestListener } = fromMcp('@hono/node-server') as {
    getRequestListener(
      fetch: (request: Request) => Promise<Response>,
      options?: { overrideGlobalObjects?: boolean },
    ): Parameters<typeof createServer>[1];
  };
  const server = createServer(
    getRequestListener(
      async (request) => new Response(`${request.method} ${new URL(request.url).pathname}`),
      {
        overrideGlobalObjects: false,
      },
    ),
  );
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    const { port } = server.address() as AddressInfo;
    const response = await fetch(`http://127.0.0.1:${port}/mcp`, { method: 'POST', body: '{}' });
    assert.equal(await response.text(), 'POST /mcp');
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
