import type { Core } from '@strapi/strapi';
import { errors } from '@strapi/utils';
import { corsOrigins } from '../src/security/cors-origins';
import { UPLOAD_SIZE_LIMIT_BYTES, validatedUploadSizeLimit } from './plugins';

/** Hard ceiling on file parts per multipart upload request (prevents /tmp inode/FD exhaustion). */
const MAX_UPLOAD_FILES = 10;

interface FormidableFormLike {
  openedFiles?: unknown[];
  _error?: (err: Error) => void;
}

interface FormidableFileLike {
  open: () => void;
  destroy: () => void;
}

function enforceMaxUploadFiles(
  this: FormidableFormLike,
  _name: string,
  file: FormidableFileLike,
): void {
  if ((this.openedFiles?.length ?? 0) >= MAX_UPLOAD_FILES) {
    // Prevent formidable from opening an extra stream right after emitting `fileBegin`.
    file.open = () => {};
    file.destroy = () => {};
    this._error?.(new errors.PayloadTooLargeError(`Too many files (max ${MAX_UPLOAD_FILES})`));
  }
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
const config = ({ env }: Core.Config.Shared.ConfigParams): Core.Config.Middlewares => [
  'strapi::errors',
  'global::security-response',
  {
    name: 'strapi::security',
    // String directives override Strapi's defaults cleanly; arrays would be
    // index-merged by Lodash `defaultsDeep` and silently re-add `https:` and
    // `https://market-assets.strapi.io`.
    config: {
      contentSecurityPolicy: {
        useDefaults: true,
        directives: {
          'connect-src': "'self'",
          'img-src': "'self' data: blob:",
          'media-src': "'self' data: blob:",
          'font-src': ["'self'", 'data:'],
          'style-src': ["'self'", "'unsafe-inline'"],
          upgradeInsecureRequests: null,
        },
      },
    },
  },
  {
    name: 'strapi::cors',
    config: {
      origin: corsOrigins({
        allowlist: env('CORS_ALLOWED_ORIGINS', ''),
        publicUrl: env('PUBLIC_URL', ''),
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
        maxFields: 50,
        maxFieldsSize: 256 * 1024,
        allowEmptyFiles: false,
        filter: ({ name }: { name?: string | null }) => name === 'files',
        onFileBegin: enforceMaxUploadFiles,
      },
    },
  },
  // Strapi cleans up only some parsed files, see the middleware.
  'global::multipart-cleanup',
  {
    name: 'strapi::session',
    config: {
      sameSite: 'lax',
    },
  },
  'strapi::favicon',
  'strapi::public',
];

export default config;
