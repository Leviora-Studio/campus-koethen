import { validateCronExpression } from 'cron';
import { z } from 'zod';

/**
 * Single source of truth for every environment variable the backend reads.
 *
 * Environment is the ONLY thing that differs between DEV and PROD — there is no
 * environment-specific source code and no hardcoded host anywhere. Validation
 * happens once at boot so a misconfigured deployment fails immediately and
 * loudly instead of erroring on the first request.
 */

const booleanFromEnv = z
  .enum(['true', 'false', '1', '0'])
  .transform((value) => value === 'true' || value === '1');

const csv = z.string().transform((value) =>
  value
    .split(',')
    .map((entry) => entry.trim())
    .filter((entry) => entry.length > 0),
);

const ianaTimeZone = z
  .string()
  .min(1)
  .refine(
    (value) => {
      try {
        new Intl.DateTimeFormat('en-US', { timeZone: value }).format();
        return true;
      } catch {
        return false;
      }
    },
    { message: 'must be a valid IANA time zone' },
  );

/**
 * A schedule the worker can run. Checked here rather than when the job is
 * built: a typo used to surface only at the worker's first boot after a
 * deploy, and took every other job down with it. The message never repeats
 * the value.
 */
const cronExpression = z
  .string()
  .min(1)
  .refine((value) => validateCronExpression(value).valid, {
    message: 'must be a valid cron expression',
  });

export const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),

  // --- HTTP server ---------------------------------------------------------
  HOST: z.string().min(1).default('0.0.0.0'),
  PORT: z.coerce.number().int().min(1).max(65535).default(3000),

  /**
   * Comma-separated allowlist. A wildcard is rejected in production so a
   * permissive local default can never be promoted to a live deployment.
   */
  // Zod 4: `.default()` takes the OUTPUT type, i.e. the already-split array.
  CORS_ALLOWED_ORIGINS: csv.default(['http://localhost:3000']),

  // --- Database ------------------------------------------------------------
  DATABASE_URL: z
    .string()
    .min(1)
    .refine(
      (value) => value.startsWith('postgresql://') || value.startsWith('postgres://'),
      'DATABASE_URL must be a PostgreSQL connection string',
    ),

  // --- Strapi --------------------------------------------------------------
  /** Never a source constant — the CMS address is configuration, always. */
  STRAPI_BASE_URL: z.url({ protocol: /^https?$/ }).default('http://127.0.0.1:1337'),
  /**
   * Server-side READ-ONLY token. Optional so the stack can boot before the
   * token exists; /health/ready then reports the strapi check as
   * `not_configured` and stays ready, which is the honest signal rather than
   * a hidden failure.
   */
  STRAPI_API_TOKEN: z.string().default(''),
  STRAPI_TIMEOUT_MS: z.coerce.number().int().min(500).max(60_000).default(10_000),
  STRAPI_RETRY_ATTEMPTS: z.coerce.number().int().min(0).max(5).default(2),

  // --- Canteen source ------------------------------------------------------
  CANTEEN_SOURCE_URL: z
    .url({ protocol: /^https$/ })
    .default('https://meine-mensa.de/api/food_plans'),
  CANTEEN_HTTP_TIMEOUT_MS: z.coerce.number().int().min(1000).max(120_000).default(15_000),
  CANTEEN_RETRY_ATTEMPTS: z.coerce.number().int().min(0).max(5).default(3),
  /**
   * Largest response we are willing to buffer, as a crude runaway guard.
   *
   * One sync fetches at most two weeks for a single location, which is a few
   * hundred kilobytes; 8 MB leaves generous headroom while still keeping a
   * misbehaving or hostile source from deciding how much memory this process
   * spends.
   */
  CANTEEN_MAX_RESPONSE_BYTES: z.coerce
    .number()
    .int()
    .min(64_000)
    .max(64_000_000)
    .default(8_000_000),
  /** Politeness delay between per-canteen requests, in milliseconds. */
  CANTEEN_REQUEST_SPACING_MS: z.coerce.number().int().min(0).max(60_000).default(1_000),
  /** Every two hours. Deliberately not aggressive. */
  CANTEEN_SYNC_CRON: cronExpression.default('0 */2 * * *'),
  CANTEEN_SYNC_ON_BOOT: booleanFromEnv.default(true),
  /** Data older than this is reported to the client as `dataStale`. */
  CANTEEN_STALE_AFTER_MINUTES: z.coerce.number().int().min(5).max(10_080).default(240),
  /** How far ahead a sync fetches: current + next week. */
  CANTEEN_SYNC_DAYS_AHEAD: z.coerce.number().int().min(1).max(60).default(14),

  // --- WebUntis timetable --------------------------------------------------
  /**
   * OFF by default, on purpose. The source is an internal interface of a
   * third party's public web UI, and automated use is not cleared yet. The
   * feature ships complete but dormant until that is a deliberate decision.
   */
  WEBUNTIS_ENABLED: booleanFromEnv.default(false),
  WEBUNTIS_BASE_URL: z
    .url({ protocol: /^https$/ })
    .default('https://hsa.webuntis.com/WebUntis/api/rest/view/v1'),
  /**
   * Identifies the tenant for the anonymous public view. Not a credential, but
   * still server-side configuration: it must never reach the app.
   */
  WEBUNTIS_ANONYMOUS_SCHOOL: z.string().min(1).default('hsa'),
  WEBUNTIS_HTTP_TIMEOUT_MS: z.coerce.number().int().min(1000).max(120_000).default(20_000),
  WEBUNTIS_RETRY_ATTEMPTS: z.coerce.number().int().min(0).max(5).default(3),
  /** Politeness delay between consecutive upstream requests. */
  WEBUNTIS_REQUEST_SPACING_MS: z.coerce.number().int().min(0).max(60_000).default(1_500),
  /** Largest response we are willing to buffer, as a crude runaway guard. */
  WEBUNTIS_MAX_RESPONSE_BYTES: z.coerce
    .number()
    .int()
    .min(64_000)
    .max(64_000_000)
    .default(16_000_000),
  /** Daily catalogue refresh, before the per-class entry requests. */
  WEBUNTIS_GROUP_SYNC_CRON: cronExpression.default('0 2 * * *'),
  /** The public view requires one request per class; avoid an hourly full scan. */
  WEBUNTIS_ENTRY_SYNC_CRON: cronExpression.default('15 2 * * *'),
  WEBUNTIS_SYNC_ON_BOOT: booleanFromEnv.default(true),
  WEBUNTIS_LOOKBACK_DAYS: z.coerce.number().int().min(0).max(90).default(7),
  WEBUNTIS_LOOKAHEAD_DAYS: z.coerce.number().int().min(1).max(210).default(28),
  WEBUNTIS_STALE_AFTER_MINUTES: z.coerce.number().int().min(5).max(10_080).default(1800),

  // --- Public Google calendars (public ICS feed) ---------------------------
  /**
   * OFF by default. The feature ships complete but dormant until public
   * calendars are actually configured in Strapi. NO Google API key exists —
   * the worker downloads the public ICS feed directly, so there is deliberately
   * no GOOGLE_API_KEY / OAuth / service-account configuration anywhere.
   */
  PUBLIC_CALENDAR_ENABLED: booleanFromEnv.default(false),
  PUBLIC_CALENDAR_HTTP_TIMEOUT_MS: z.coerce.number().int().min(1000).max(120_000).default(20_000),
  PUBLIC_CALENDAR_RETRY_ATTEMPTS: z.coerce.number().int().min(0).max(5).default(2),
  /** Politeness delay between consecutive feed downloads. */
  PUBLIC_CALENDAR_REQUEST_SPACING_MS: z.coerce.number().int().min(0).max(60_000).default(1_000),
  /**
   * Catalogue (Strapi → read-model): every 10 minutes, so a newly published
   * calendar appears quickly. The reconcile is cheap (a bounded Strapi read).
   */
  PUBLIC_CALENDAR_CATALOG_SYNC_CRON: cronExpression.default('*/10 * * * *'),
  /**
   * Events: every 10 minutes. Kept polite by conditional requests
   * (If-None-Match / If-Modified-Since → 304) and a content-hash short-circuit,
   * so unchanged feeds skip parsing/persistence; the overlap guard prevents
   * runs from piling up.
   */
  PUBLIC_CALENDAR_EVENT_SYNC_CRON: cronExpression.default('*/10 * * * *'),
  PUBLIC_CALENDAR_SYNC_ON_BOOT: booleanFromEnv.default(true),
  /** Largest feed we will buffer, as a runaway guard. */
  PUBLIC_CALENDAR_MAX_FEED_BYTES: z.coerce
    .number()
    .int()
    .min(64_000)
    .max(64_000_000)
    .default(8_000_000),
  PUBLIC_CALENDAR_MAX_EVENTS: z.coerce.number().int().min(10).max(50_000).default(5_000),
  /**
   * Occurrences kept per calendar. The sync names every kept occurrence in
   * one statement, and PostgreSQL takes at most 32,767 values per statement
   * from Prisma — so a higher bound would fail the write of a large calendar
   * on every run instead of capping it.
   */
  PUBLIC_CALENDAR_MAX_OCCURRENCES: z.coerce.number().int().min(10).max(30_000).default(25_000),
  /** Counts only the occurrences of one event that REACH the window. */
  PUBLIC_CALENDAR_MAX_OCCURRENCES_PER_EVENT: z.coerce
    .number()
    .int()
    .min(10)
    .max(20_000)
    .default(2_000),
  /**
   * Total iterator steps a feed may cost, occurrences before the window
   * included. A recurrence is anchored at DTSTART and cannot be seeked, so a
   * series that started years ago has to be walked up to the window; this is
   * the bound on that walk, and the guard against a high-frequency rule that
   * begins long before the window and would otherwise never terminate.
   */
  PUBLIC_CALENDAR_MAX_SCANNED_OCCURRENCES: z.coerce
    .number()
    .int()
    .min(1_000)
    .max(5_000_000)
    .default(250_000),
  PUBLIC_CALENDAR_MAX_TEXT_LENGTH: z.coerce.number().int().min(100).max(10_000).default(2_000),
  /**
   * Wall-clock limit for parsing and expanding one feed. ical.js searches the
   * dates of a rule no date satisfies (`FREQ=DAILY;BYMONTH=2;BYMONTHDAY=30`)
   * forever inside a single iterator step, beyond the reach of every count
   * above. The default scan limit takes under two seconds.
   */
  PUBLIC_CALENDAR_MAX_PARSE_MS: z.coerce.number().int().min(1_000).max(120_000).default(15_000),
  PUBLIC_CALENDAR_LOOKBACK_DAYS: z.coerce.number().int().min(0).max(365).default(30),
  PUBLIC_CALENDAR_LOOKAHEAD_DAYS: z.coerce.number().int().min(1).max(730).default(400),
  PUBLIC_CALENDAR_STALE_AFTER_MINUTES: z.coerce.number().int().min(5).max(43_200).default(720),
  // How long Google may keep refusing a feed (403/404/410) before its events
  // are deleted. One refusal can be a glitch; within this window the last
  // good events stay served as stale. 0 deletes on the first refusal.
  PUBLIC_CALENDAR_REVOCATION_GRACE_HOURS: z.coerce.number().int().min(0).max(168).default(24),
  /** Fallback zone for floating (zone-less) event times only. */
  PUBLIC_CALENDAR_FALLBACK_TIME_ZONE: ianaTimeZone.default('Europe/Berlin'),
  /**
   * Sent to Google with every feed download. The default names the product
   * only: a version would go stale with the next release and a contact URL
   * belongs to the deployment, so operators append their own via the env.
   */
  PUBLIC_CALENDAR_USER_AGENT: z.string().min(1).default('CampiAnhalt'),
  /**
   * API bounds: max calendars per aggregated/combined request, max date range.
   * The app chunks its calendar queries by this value (at most 100 itself).
   */
  PUBLIC_CALENDAR_API_MAX_CALENDARS: z.coerce.number().int().min(1).max(100).default(100),
  PUBLIC_CALENDAR_API_MAX_RANGE_DAYS: z.coerce.number().int().min(1).max(400).default(400),
  /**
   * Hard ceiling on how many events one event response may carry. Calendars and
   * the date range are already bounded, but the RESULT was not: 50 calendars
   * over 400 days is an unbounded row count. Hitting the ceiling is reported as
   * `meta.truncated`, never silently cut.
   */
  PUBLIC_CALENDAR_API_MAX_EVENTS: z.coerce.number().int().min(1).max(20000).default(2000),

  // --- Hochschulsport (anny.co, public Customer API) ----------------------
  /**
   * The course list of the university sports programme. Public campus data
   * read from anny's public Customer API without any token (docs/sports.md).
   * The app never talks to anny itself; it only opens finished booking links.
   */
  SPORTS_ENABLED: booleanFromEnv.default(true),
  /** Every six hours, plus once at worker start. */
  SPORTS_SYNC_CRON: cronExpression.default('0 */6 * * *'),
  SPORTS_SYNC_ON_BOOT: booleanFromEnv.default(true),
  SPORTS_SOURCE_BASE_URL: z.url({ protocol: /^https$/ }).default('https://b.anny.co/api/v1'),
  /** Becomes a path segment of the source URL, so only a plain slug is accepted. */
  SPORTS_ORGANIZATION_SLUG: z
    .string()
    .regex(/^[a-z0-9][a-z0-9-]{0,99}$/, 'must be a plain lowercase slug')
    .default('hochschulsport'),
  /** Prefix of the finished booking link `{base}/{resourceSlug}` the API delivers. */
  SPORTS_BOOKING_BASE_URL: z.url({ protocol: /^https$/ }).default('https://anny.co/b/book'),
  SPORTS_HTTP_TIMEOUT_MS: z.coerce.number().int().min(1000).max(120_000).default(15_000),
  /** Repeats after the first attempt, only for 5xx, 429 and transport failures. */
  SPORTS_RETRY_ATTEMPTS: z.coerce.number().int().min(0).max(5).default(2),
  /**
   * Gap between consecutive requests. One run is about 75 requests; at 500 ms
   * that stays well below anny's published read limit of 150 per minute.
   */
  SPORTS_REQUEST_SPACING_MS: z.coerce.number().int().min(0).max(60_000).default(500),
  /** Largest single response we buffer, enforced while reading. */
  SPORTS_MAX_RESPONSE_BYTES: z.coerce.number().int().min(64_000).max(64_000_000).default(2_000_000),
  SPORTS_STALE_AFTER_MINUTES: z.coerce.number().int().min(5).max(43_200).default(1440),
  /**
   * A neutral identifier of our own. anny refused the default Python agent
   * with 403; the value deliberately names neither a person nor the project.
   */
  SPORTS_USER_AGENT: z.string().min(1).max(200).default('course-list-sync'),

  // --- Post engagement ----------------------------------------------------
  /**
   * Removes the reactions and poll votes of posts Strapi no longer publishes
   * (docs/architecture.md, "Reaktionen und Umfragen im Feed"). Deletes only on a complete,
   * non-empty post list read from Strapi.
   */
  POST_ENGAGEMENT_CLEANUP_ENABLED: booleanFromEnv.default(true),
  /** Once a night, outside the timetable and canteen runs. */
  POST_ENGAGEMENT_CLEANUP_CRON: cronExpression.default('40 3 * * *'),
  /**
   * The most reactions a post takes, and the most votes each of its polls
   * takes. Installation IDs are chosen by the client, so without a ceiling
   * every made-up ID added a row for good. It counts installations, not
   * addresses: students behind one campus NAT address are unaffected. The
   * default is several times the expected audience of 3,000 students.
   */
  POST_ENGAGEMENT_MAX_PER_POST: z.coerce.number().int().min(100).max(1_000_000).default(10_000),

  // --- Worker scheduling --------------------------------------------------
  /** Explicit wall-clock zone for every cron expression. */
  WORKER_TIME_ZONE: ianaTimeZone.default('UTC'),
  /**
   * Days a sync run's record is kept. The records are the only diagnostics
   * there are (no logs); the newest successful run of each source stays
   * whatever its age, because the API reads its freshness from it.
   */
  SYNC_RUN_RETENTION_DAYS: z.coerce.number().int().min(7).max(3650).default(30),
  /** Once a night, after the engagement cleanup. */
  SYNC_RUN_RETENTION_CRON: cronExpression.default('50 3 * * *'),

  // --- Controlled user-test data ------------------------------------------
  /**
   * Explicit safety switch for the local, synthetic user-test seed. The same
   * flag also makes the API advertise the environment to the mobile client.
   * It is OFF everywhere unless a deployment deliberately opts in.
   */
  USER_TEST_DATA_ENABLED: booleanFromEnv.default(false),

  /**
   * Serves the rendered Swagger UI at `/docs` and the document at `/docs-json`.
   *
   * Unset means "on outside production, off in production" — resolved in
   * {@link validateEnv} because the default depends on NODE_ENV. Rationale:
   * `/docs` is a real HTML page on the same origin the media endpoint serves
   * bytes from, and it deliberately runs under a LOOSER CSP than the API
   * (DOCS_CONTENT_SECURITY_POLICY). None of that is worth carrying live for a
   * contract that is already published, versioned, in
   * `packages/openapi/openapi.json`.
   *
   * Setting it to `true` in production is a deliberate, single-variable
   * decision — the point is that it is made, not that it is made one way.
   */
  DOCS_ENABLED: booleanFromEnv.optional(),
});

export type Env = Omit<z.infer<typeof envSchema>, 'DOCS_ENABLED'> & { DOCS_ENABLED: boolean };

export class EnvValidationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'EnvValidationError';
  }
}

export function validateEnv(raw: NodeJS.ProcessEnv): Env {
  // Empty strings are treated as "unset" so an empty compose variable falls
  // through to the documented default instead of failing validation.
  const cleaned: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(raw)) {
    if (value !== undefined && value !== '') {
      cleaned[key] = value;
    }
  }
  // STRAPI_API_TOKEN is legitimately empty-but-present; keep it explicit.
  if (raw.STRAPI_API_TOKEN !== undefined) {
    cleaned['STRAPI_API_TOKEN'] = raw.STRAPI_API_TOKEN;
  }

  const parsed = envSchema.safeParse(cleaned);

  if (!parsed.success) {
    // Report the offending KEYS and reasons, never the values — a validation
    // error must not print a database password into the logs.
    const issues = parsed.error.issues
      .map((issue) => `  - ${issue.path.join('.') || '(root)'}: ${issue.message}`)
      .join('\n');
    throw new EnvValidationError(`Invalid environment configuration:\n${issues}`);
  }

  // Resolved here rather than as a schema default: the safe value depends on
  // NODE_ENV, which the schema cannot see from inside a single field.
  const env: Env = {
    ...parsed.data,
    DOCS_ENABLED: parsed.data.DOCS_ENABLED ?? parsed.data.NODE_ENV !== 'production',
  };

  if (env.NODE_ENV === 'production') {
    if (env.CORS_ALLOWED_ORIGINS.includes('*')) {
      throw new EnvValidationError(
        'CORS_ALLOWED_ORIGINS must not contain "*" when NODE_ENV=production.',
      );
    }
    if (env.CORS_ALLOWED_ORIGINS.length === 0) {
      throw new EnvValidationError(
        'CORS_ALLOWED_ORIGINS must list at least one origin when NODE_ENV=production.',
      );
    }
    const loopbackHosts = new Set(['localhost', '127.0.0.1', '[::1]']);
    for (const entry of env.CORS_ALLOWED_ORIGINS) {
      let parsed: URL;
      try {
        parsed = new URL(entry);
      } catch {
        throw new EnvValidationError(
          'CORS_ALLOWED_ORIGINS must contain only valid URL origins when NODE_ENV=production.',
        );
      }
      const isLoopback = loopbackHosts.has(parsed.hostname.toLowerCase());
      const validProtocol =
        parsed.protocol === 'https:' || (parsed.protocol === 'http:' && isLoopback);
      if (
        !validProtocol ||
        parsed.origin !== entry ||
        parsed.origin === 'null' ||
        parsed.username.length > 0 ||
        parsed.password.length > 0
      ) {
        throw new EnvValidationError(
          'CORS_ALLOWED_ORIGINS must contain exact https origins (or loopback http origins) without paths or credentials when NODE_ENV=production.',
        );
      }
    }
  }

  return env;
}
