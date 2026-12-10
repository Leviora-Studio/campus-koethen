import type { Core } from '@strapi/strapi';
import { errors } from '@strapi/utils';
import { trackMultipartFile } from '../src/middlewares/multipart-cleanup';
import { corsOrigins } from '../src/security/cors-origins';
import { UPLOAD_SIZE_LIMIT_BYTES, validatedUploadSizeLimit } from './plugins';

/** Hard ceiling on file parts per multipart upload request (prevents /tmp inode/FD exhaustion). */
const MAX_UPLOAD_FILES = 10;

interface FormidableFormLike {
  openedFiles?: unknown[];
  _error?: (err: Error) => void;
}

interface FormidableFileLike {
  filepath?: string;
  open: () => void;
  destroy: () => void;
}

function handleUploadFileBegin(
  this: FormidableFormLike,
  _name: string,
  file: FormidableFileLike,
): void {
  if ((this.openedFiles?.length ?? 0) >= MAX_UPLOAD_FILES) {
    // Prevent formidable from opening an extra stream right after emitting `fileBegin`.
    file.open = () => {};
    file.destroy = () => {};
    this._error?.(new errors.PayloadTooLargeError(`Too many files (max ${MAX_UPLOAD_FILES})`));
    return;
  }
  trackMultipartFile(file?.filepath);
}

/**
 * `strapi::cors` is configured explicitly rather than listed by name.
 *
 * Listing it by name accepts the framework default, which is `origin: '*'` with
 * `credentials: true` — and its wildcard branch reflects the caller's own
 * `Origin` header instead of answering with a literal `*`, which is the form
 * browsers accept alongside credentials. AGENTS.md §3 requires the allowlist to
 * come from the environment and forbids a wildcard in production, exactly as
 * the Campus API already does. See src/security/cors-origins.ts.
 *
 * `credentials: false` because nothing here needs a cross-origin credentialed
 * request: the admin panel is served from the same origin it calls, and the
 * Campus API reads this CMS server-to-server with a bearer token, where CORS
 * plays no part at all.
 */
const config = ({ env }: Core.Config.Shared.ConfigParams): Core.Config.Middlewares => {
  const publicUrl = String(env('PUBLIC_URL', '') ?? '').trim();

  return [
    'strapi::errors',
    'global::security-response',
    {
      name: 'strapi::security',
      // Disable Strapi's own CSP because `@strapi/core` merges user directives
      // via `lodash.defaultsDeep`, which backfills shorter arrays by index and
      // re-injects `connect-src: https:` and `https://market-assets.strapi.io`.
      // `global::security-response` emits the exact deterministic CSP instead.
      config: {
        contentSecurityPolicy: false,
        frameguard: { action: 'deny' },
        crossOriginOpenerPolicy: { policy: 'same-origin' },
        crossOriginResourcePolicy: { policy: 'same-origin' },
        referrerPolicy: { policy: 'no-referrer' },
      },
    },
    {
      name: 'strapi::cors',
      config: {
        origin: corsOrigins({
          allowlist: env('CORS_ALLOWED_ORIGINS', ''),
          publicUrl,
          production: env('NODE_ENV', 'development') === 'production',
        }),
        credentials: false,
      },
    },
    // Deliberately omit `strapi::poweredBy`: disclosing the framework and its
    // version gives automated probes information the public CMS does not need
    // to advertise.
    {
      name: 'strapi::query',
      // Strapi's qs default of 100 turns a `filters[…][$in][n]` list with more
      // values into an object the database layer cannot read. The Campus API
      // sends up to its MAX_FILTER_VALUES (300) channels or tags in one list;
      // test/query-array-limit.test.ts keeps the two in step.
      config: { arrayLimit: 300 },
    },
    // Wraps `strapi::body` so temporary files created before a parse error or
    // client abort are still removed from the fixed /tmp tmpfs.
    'global::multipart-cleanup',
    // Refuse non-upload and unauthenticated multipart streams BEFORE strapi::body
    // writes any temporary files to /tmp.
    'global::multipart-guard',
    {
      name: 'strapi::body',
      // Formidable's default allows 200 MiB, 20 MiB of text fields, empty files,
      // and unlimited file parts. Restrict all body, field, and file budgets
      // tightly and only accept file parts named `files` (Strapi's upload field).
      config: {
        jsonLimit: '512kb',
        formLimit: '56kb',
        textLimit: '56kb',
        formidable: {
          maxFileSize: validatedUploadSizeLimit(
            env.int('UPLOAD_SIZE_LIMIT_BYTES', UPLOAD_SIZE_LIMIT_BYTES),
          ),
          maxFiles: MAX_UPLOAD_FILES,
          maxFields: 50,
          maxFieldsSize: 256 * 1024,
          allowEmptyFiles: false,
          filter: ({ name }: { name?: string | null }) => name === 'files',
          onFileBegin: handleUploadFileBegin,
        },
      },
    },
    {
      name: 'strapi::session',
      config: {
        sameSite: 'lax',
      },
    },
    'strapi::favicon',
    'strapi::public',
  ];
};

export default config;
