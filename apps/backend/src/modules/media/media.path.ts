/**
 * What may be fetched through the media endpoint, and what may not.
 *
 * The endpoint takes a path that ultimately came from Strapi and hands it to
 * `fetch`. That is a server-side request whose target is influenced by input,
 * so the rule is an allowlist, not a blocklist: only files below Strapi's
 * upload directory, nothing else, ever.
 *
 * Kept as a pure function so the decisions can be tested exhaustively without
 * a running Strapi or a HTTP layer.
 */

/** Strapi's local upload provider serves everything under this prefix. */
const UPLOAD_PREFIX = '/uploads/';

/**
 * Filenames Strapi generates: name, hash, extension. Deliberately strict —
 * no directories, no percent-encoding, no whitespace.
 */
const SAFE_SEGMENT = /^[A-Za-z0-9._-]+$/;

/**
 * Normalises a Strapi media URL into the path this API will serve, or `null`
 * when it must not be served at all.
 *
 * Accepts what Strapi actually produces:
 *  - a relative path from the local provider (`/uploads/foo_abc123.png`);
 *  - an absolute URL from a remote provider, whose path is then taken.
 *
 * Refuses, in every case:
 *  - anything outside `/uploads/`;
 *  - `..` in any form, encoded or not — the classic traversal;
 *  - nested directories, query strings and fragments;
 *  - characters outside the conservative set above.
 */
export function normaliseMediaPath(value: unknown): string | null {
  if (typeof value !== 'string') {
    return null;
  }
  const raw = value.trim();
  if (raw.length === 0 || raw.length > 512) {
    return null;
  }

  let path: string;
  if (raw.startsWith('/')) {
    path = raw;
  } else {
    // A remote provider hands back an absolute URL. Only its path matters —
    // the host is decided by configuration, never by the payload.
    let parsed: URL;
    try {
      parsed = new URL(raw);
    } catch {
      return null;
    }
    if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') {
      return null;
    }
    path = parsed.pathname;
  }

  // A query or fragment would be carried into the upstream request.
  if (path.includes('?') || path.includes('#')) {
    return null;
  }

  // Decode once so an encoded traversal cannot slip past the checks below.
  // A path that does not decode cleanly is refused rather than guessed at.
  let decoded: string;
  try {
    decoded = decodeURIComponent(path);
  } catch {
    return null;
  }
  if (decoded !== path) {
    // Strapi's own filenames never need encoding. Anything that changes under
    // decoding was built to look like something it is not.
    return null;
  }

  if (!decoded.startsWith(UPLOAD_PREFIX)) {
    return null;
  }

  const filename = decoded.slice(UPLOAD_PREFIX.length);
  // One segment only: no subdirectories, and therefore no traversal.
  if (filename.length === 0 || !SAFE_SEGMENT.test(filename)) {
    return null;
  }
  if (filename === '.' || filename === '..') {
    return null;
  }

  return `${UPLOAD_PREFIX}${filename}`;
}

/**
 * Strict validation for an incoming HTTP `:filename` route segment.
 *
 * Unlike {@link normaliseMediaPath} (which tolerates surrounding whitespace on
 * Strapi DTO fields), incoming URL segments are never trimmed: accepting
 * `/v1/media/uploads/photo.jpg%20` would mint distinct edge-cache keys for the
 * same asset and bypass proxy cache locks.
 */
export function normaliseRequestedMediaFilename(filename: unknown): string | null {
  if (typeof filename !== 'string' || filename.length === 0 || filename.length > 512) {
    return null;
  }
  if (!SAFE_SEGMENT.test(filename) || filename === '.' || filename === '..') {
    return null;
  }
  return `${UPLOAD_PREFIX}${filename}`;
}

/**
 * The public URL this API publishes for a media file.
 *
 * Always relative: the client resolves it against the Campus API it is already
 * talking to. That keeps Strapi's address out of every public DTO — it is
 * configuration, not payload (AGENTS.md §2.4).
 */
export function publicMediaUrl(value: unknown): string | null {
  const path = normaliseMediaPath(value);
  return path === null ? null : `/v1/media${path}`;
}

/**
 * Media types this endpoint will pass through.
 *
 * Raster formats only. `image/svg+xml` is deliberately absent: an SVG is an
 * XML document that may carry `<script>` and event handlers, and this endpoint
 * answers with `Content-Disposition: inline`, so a browser would execute it on
 * this API's own origin. `nosniff` does not help — the content type would be
 * correct. Nothing is lost by refusing it: no client of this project renders
 * remote SVG (RemoteImage uses `Image.network`, whose codec has no SVG support;
 * `flutter_svg` is only ever used on bundled, versioned map assets).
 */
const ALLOWED_TYPES = new Set(['image/png', 'image/jpeg', 'image/webp', 'image/gif', 'image/avif']);

const ALLOWED_ATTACHMENT_TYPES = new Set([
  ...ALLOWED_TYPES,
  'application/pdf',
  'text/plain',
  'text/calendar',
  'text/csv',
  'application/zip',
  'application/msword',
  'application/vnd.ms-excel',
  'application/vnd.ms-powerpoint',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/vnd.oasis.opendocument.text',
  'application/vnd.oasis.opendocument.spreadsheet',
  'application/vnd.oasis.opendocument.presentation',
]);

function bareMediaType(value: string | null | undefined): string | null {
  if (!value) {
    return null;
  }
  const type = value.split(';', 1)[0]?.trim().toLowerCase() ?? '';
  return type.length > 0 ? type : null;
}

/** Canonical bare allowlisted raster MIME type, or `null` when refused. */
export function canonicalMediaType(value: string | null | undefined): string | null {
  const type = bareMediaType(value);
  return type !== null && ALLOWED_TYPES.has(type) ? type : null;
}

/**
 * Whether an upstream content type may be forwarded.
 *
 * Raster images only. This endpoint exists so contact photos and news banners
 * can be shown; letting it serve arbitrary uploads would turn it into a general
 * file proxy for anything an editor ever put into the media library.
 */
export function isAllowedMediaType(value: string | null | undefined): boolean {
  return canonicalMediaType(value) !== null;
}

/** Canonical bare allowlisted attachment MIME type, or `null` when refused. */
export function canonicalAttachmentType(value: string | null | undefined): string | null {
  const type = bareMediaType(value);
  return type !== null && ALLOWED_ATTACHMENT_TYPES.has(type) ? type : null;
}

/** Downloads only: active documents are never served inline on the API origin. */
export function isAllowedAttachmentType(value: string | null): boolean {
  return canonicalAttachmentType(value) !== null;
}

const ALLOWED_MEDIA_EXTENSIONS = new Set([
  '.png',
  '.jpg',
  '.jpeg',
  '.jpe',
  '.webp',
  '.gif',
  '.avif',
]);

const ALLOWED_ATTACHMENT_EXTENSIONS = new Set([
  ...ALLOWED_MEDIA_EXTENSIONS,
  '.pdf',
  '.txt',
  '.ics',
  '.csv',
  '.zip',
  '.doc',
  '.xls',
  '.ppt',
  '.docx',
  '.xlsx',
  '.pptx',
  '.odt',
  '.ods',
  '.odp',
]);

/**
 * Fallback media-type guard for upstream `304 Not Modified` responses that omit
 * `Content-Type` (RFC 9110 §15.4.5): prevents a cached attachment ETag (e.g. a
 * PDF) or disallowed upload (e.g. an SVG) from revalidating via the inline
 * image endpoint.
 */
export function hasAllowedMediaExtension(path: string, attachment: boolean): boolean {
  const dot = path.lastIndexOf('.');
  if (dot < 0) {
    return false;
  }
  const ext = path.slice(dot).toLowerCase();
  return attachment ? ALLOWED_ATTACHMENT_EXTENSIONS.has(ext) : ALLOWED_MEDIA_EXTENSIONS.has(ext);
}
