// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { AsyncLocalStorage } from 'node:async_hooks';
import { rm } from 'node:fs/promises';

/**
 * Removes every temporary file `strapi::body` (formidable) creates during a
 * request — including partial files written before a parse error (e.g. an
 * upload between `maxFileSize` and Nginx's limit, `maxFiles` exceeded, or a
 * client disconnect) where `strapi::body` throws before downstream middleware
 * runs.
 *
 * Registered AHEAD of `strapi::body` with an `AsyncLocalStorage` tracker fed
 * from `formidable.onFileBegin`, so the `finally` block always cleans up both
 * in-progress files and parsed `ctx.request.files`.
 */
type ParsedFiles = Record<string, unknown> | undefined;
type Context = { request: { files?: ParsedFiles } };

const activeMultipartFiles = new AsyncLocalStorage<Set<string>>();

/** Registers a temporary file path opened by `formidable` for the active request. */
export function trackMultipartFile(filepath: unknown): void {
  if (typeof filepath !== 'string' || filepath.length === 0) return;
  activeMultipartFiles.getStore()?.add(filepath);
}

function filePaths(files: ParsedFiles, tracked: Set<string>): string[] {
  const paths = new Set<string>(tracked);
  if (files) {
    for (const value of Object.values(files)) {
      const list = Array.isArray(value) ? value : [value];
      for (const file of list) {
        const filepath = (file as { filepath?: unknown } | null)?.filepath;
        if (typeof filepath === 'string' && filepath.length > 0) {
          paths.add(filepath);
        }
      }
    }
  }
  return [...paths];
}

const multipartCleanup = () => async (ctx: Context, next: () => Promise<void>) => {
  const tracked = new Set<string>();
  await activeMultipartFiles.run(tracked, async () => {
    try {
      await next();
    } finally {
      await Promise.all(
        filePaths(ctx.request.files, tracked).map((filepath) =>
          rm(filepath, { force: true }).catch(() => undefined),
        ),
      );
    }
  });
};

export default multipartCleanup;
