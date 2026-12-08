// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { rm } from 'node:fs/promises';

/**
 * Removes every file `strapi::body` parsed, once the request is done.
 *
 * Strapi parses a multipart body on every request, before routing and
 * authentication, and removes only the files of a field named `files`, and
 * only when nothing after it throws. Every other temporary file stayed in the
 * container's memory-backed /tmp until a restart, so anonymous posts to any
 * path could fill it and stop editors' uploads. The upload plugin has read a
 * file by the time the request is answered, exactly as Strapi's own cleanup
 * assumes.
 */
type ParsedFiles = Record<string, unknown> | undefined;
type Context = { request: { files?: ParsedFiles } };

function filePaths(files: ParsedFiles): string[] {
  if (!files) return [];
  return Object.values(files)
    .flatMap((value) => (Array.isArray(value) ? value : [value]))
    .map((file) => (file as { filepath?: unknown } | null)?.filepath)
    .filter((filepath): filepath is string => typeof filepath === 'string');
}

const multipartCleanup = () => async (ctx: Context, next: () => Promise<void>) => {
  try {
    await next();
  } finally {
    await Promise.all(
      filePaths(ctx.request.files).map((filepath) =>
        rm(filepath, { force: true }).catch(() => undefined),
      ),
    );
  }
};

export default multipartCleanup;
