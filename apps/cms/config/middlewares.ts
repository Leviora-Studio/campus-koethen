import type { Core } from '@strapi/strapi';
import { corsOrigins } from '../src/security/cors-origins';
import { UPLOAD_SIZE_LIMIT_BYTES, validatedUploadSizeLimit } from './plugins';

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
  'strapi::security',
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
    // Formidable's default allows 200 MiB and 20 MiB of text fields. Restrict
    // both file and field budgets tightly, and only accept file parts named
    // `files` (Strapi's own upload field) so stray fields never touch /tmp.
    config: {
      formidable: {
        maxFileSize: validatedUploadSizeLimit(
          env.int('UPLOAD_SIZE_LIMIT_BYTES', UPLOAD_SIZE_LIMIT_BYTES),
        ),
        maxFields: 50,
        maxFieldsSize: 256 * 1024,
        filter: ({ name }: { name?: string | null }) => name === 'files',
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
