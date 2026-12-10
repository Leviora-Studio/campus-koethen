import { EnvValidationError, validateEnv } from './env.schema';

const BASE = {
  DATABASE_URL: 'postgresql://user:pw@localhost:5432/db',
};

describe('validateEnv', () => {
  it('applies documented defaults', () => {
    const env = validateEnv({ ...BASE });
    expect(env.PORT).toBe(3000);
    expect(env.HOST).toBe('0.0.0.0');
    expect(env.CANTEEN_SYNC_CRON).toBe('0 */2 * * *');
    expect(env.CANTEEN_SYNC_ON_BOOT).toBe(true);
    expect(env.CANTEEN_STALE_AFTER_MINUTES).toBe(240);
    expect(env.WORKER_TIME_ZONE).toBe('UTC');
    expect(env.USER_TEST_DATA_ENABLED).toBe(false);
    expect(env.PUBLIC_CALENDAR_LOOKAHEAD_DAYS).toBe(400);
    expect(env.PUBLIC_CALENDAR_API_MAX_RANGE_DAYS).toBe(400);
    expect(env.PUBLIC_CALENDAR_MAX_OCCURRENCES_PER_EVENT).toBe(2000);
    expect(env.PUBLIC_CALENDAR_MAX_OCCURRENCES).toBe(25000);
    expect(env.PUBLIC_CALENDAR_SYNC_ON_BOOT).toBe(true);
    expect(env.PUBLIC_CALENDAR_MAX_PARSE_MS).toBe(15000);
    expect(env.WEBUNTIS_GROUP_SYNC_CRON).toBe('0 2 * * *');
    expect(env.WEBUNTIS_ENTRY_SYNC_CRON).toBe('15 2 * * *');
    expect(env.WEBUNTIS_STALE_AFTER_MINUTES).toBe(1800);
    expect(env.WEBUNTIS_SYNC_ON_BOOT).toBe(true);
  });

  it('caps the occurrences of one calendar below what one statement can name', () => {
    expect(
      validateEnv({ ...BASE, PUBLIC_CALENDAR_MAX_OCCURRENCES: '30000' })
        .PUBLIC_CALENDAR_MAX_OCCURRENCES,
    ).toBe(30000);
    expect(() => validateEnv({ ...BASE, PUBLIC_CALENDAR_MAX_OCCURRENCES: '30001' })).toThrow(
      EnvValidationError,
    );
  });

  it('sends a neutral public-calendar User-Agent without a made-up contact URL', () => {
    const agent = validateEnv({ ...BASE }).PUBLIC_CALENDAR_USER_AGENT;
    expect(agent).toBe('CampiAnhalt');
    expect(agent).not.toMatch(/https?:|\d+\.\d+/);
    expect(
      validateEnv({ ...BASE, PUBLIC_CALENDAR_USER_AGENT: 'CampiAnhalt (+https://example.org)' })
        .PUBLIC_CALENDAR_USER_AGENT,
    ).toBe('CampiAnhalt (+https://example.org)');
  });

  it('sizes the calendars per request for three locations', () => {
    // The app splits its calendar queries into chunks of this size, at most
    // 100. Three locations bring well over a hundred calendars into one
    // selection; at 50 the same selection took twice the requests.
    expect(validateEnv({ ...BASE }).PUBLIC_CALENDAR_API_MAX_CALENDARS).toBe(100);
    expect(() => validateEnv({ ...BASE, PUBLIC_CALENDAR_API_MAX_CALENDARS: '101' })).toThrow();
  });

  it('tidies the engagement of deleted posts once a night, unless switched off', () => {
    const env = validateEnv({ ...BASE });
    expect(env.POST_ENGAGEMENT_CLEANUP_ENABLED).toBe(true);
    expect(env.POST_ENGAGEMENT_CLEANUP_CRON).toBe('40 3 * * *');
    expect(
      validateEnv({ ...BASE, POST_ENGAGEMENT_CLEANUP_ENABLED: 'false' })
        .POST_ENGAGEMENT_CLEANUP_ENABLED,
    ).toBe(false);
  });

  // A cron the worker cannot read threw only when its job was built, at the
  // first boot after a deploy, and took down every other job with it.
  it('rejects a cron expression the worker could not schedule, naming only the key', () => {
    let error: unknown;
    try {
      validateEnv({ ...BASE, CANTEEN_SYNC_CRON: 'every two hours' });
    } catch (caught) {
      error = caught;
    }
    expect(error).toBeInstanceOf(EnvValidationError);
    expect((error as Error).message).toContain('CANTEEN_SYNC_CRON');
    expect((error as Error).message).not.toContain('every two hours');
  });

  it.each([
    'CANTEEN_SYNC_CRON',
    'WEBUNTIS_GROUP_SYNC_CRON',
    'WEBUNTIS_ENTRY_SYNC_CRON',
    'PUBLIC_CALENDAR_CATALOG_SYNC_CRON',
    'PUBLIC_CALENDAR_EVENT_SYNC_CRON',
    'SPORTS_SYNC_CRON',
    'POST_ENGAGEMENT_CLEANUP_CRON',
    'SYNC_RUN_RETENTION_CRON',
  ])('validates %s', (key) => {
    expect(() => validateEnv({ ...BASE, [key]: '61 * * * *' })).toThrow(EnvValidationError);
  });

  it('keeps sync runs for 30 days and prunes them once a night', () => {
    const env = validateEnv({ ...BASE });
    expect(env.SYNC_RUN_RETENTION_DAYS).toBe(30);
    expect(env.SYNC_RUN_RETENTION_CRON).toBe('50 3 * * *');
    expect(validateEnv({ ...BASE, SYNC_RUN_RETENTION_DAYS: '90' }).SYNC_RUN_RETENTION_DAYS).toBe(
      90,
    );
    // Less than a week would leave too little to look back on after a holiday.
    expect(() => validateEnv({ ...BASE, SYNC_RUN_RETENTION_DAYS: '3' })).toThrow(
      EnvValidationError,
    );
  });

  it('accepts a 210-day WebUntis horizon for a full semester', () => {
    expect(validateEnv({ ...BASE, WEBUNTIS_LOOKAHEAD_DAYS: '210' }).WEBUNTIS_LOOKAHEAD_DAYS).toBe(
      210,
    );
  });

  it('rejects a WebUntis horizon longer than the supported semester window', () => {
    expect(() => validateEnv({ ...BASE, WEBUNTIS_LOOKAHEAD_DAYS: '211' })).toThrow(
      EnvValidationError,
    );
  });

  it('accepts an explicit IANA timezone for worker schedules', () => {
    expect(validateEnv({ ...BASE, WORKER_TIME_ZONE: 'Europe/Berlin' }).WORKER_TIME_ZONE).toBe(
      'Europe/Berlin',
    );
  });

  it('uses UTC when the worker timezone is present but empty', () => {
    expect(validateEnv({ ...BASE, WORKER_TIME_ZONE: '' }).WORKER_TIME_ZONE).toBe('UTC');
  });

  it('rejects an invalid worker timezone', () => {
    expect(() => validateEnv({ ...BASE, WORKER_TIME_ZONE: 'Europe/Berln' })).toThrow(
      EnvValidationError,
    );
  });

  it('rejects an invalid public-calendar fallback timezone', () => {
    expect(() =>
      validateEnv({
        ...BASE,
        PUBLIC_CALENDAR_FALLBACK_TIME_ZONE: 'Europe/Berln',
      }),
    ).toThrow(EnvValidationError);
  });

  it('rejects a non-PostgreSQL database url', () => {
    expect(() => validateEnv({ ...BASE, DATABASE_URL: 'mysql://x/y' })).toThrow(EnvValidationError);
  });

  it('requires a database url', () => {
    expect(() => validateEnv({})).toThrow(EnvValidationError);
  });

  it('never includes a secret value in the error message', () => {
    const secret = 'super-secret-password-value';
    try {
      validateEnv({ DATABASE_URL: `mysql://user:${secret}@h/db` });
      throw new Error('expected validation to fail');
    } catch (error) {
      expect((error as Error).message).not.toContain(secret);
      expect((error as Error).message).toContain('DATABASE_URL');
    }
  });

  it('parses a CORS allowlist into trimmed entries', () => {
    const env = validateEnv({
      ...BASE,
      CORS_ALLOWED_ORIGINS: 'https://a.example, https://b.example ,',
    });
    expect(env.CORS_ALLOWED_ORIGINS).toEqual(['https://a.example', 'https://b.example']);
  });

  it('rejects a CORS wildcard in production', () => {
    expect(() =>
      validateEnv({
        ...BASE,
        NODE_ENV: 'production',
        CORS_ALLOWED_ORIGINS: '*',
      }),
    ).toThrow(/must not contain/);
  });

  it('allows a wildcard outside production', () => {
    const env = validateEnv({
      ...BASE,
      NODE_ENV: 'development',
      CORS_ALLOWED_ORIGINS: '*',
    });
    expect(env.CORS_ALLOWED_ORIGINS).toEqual(['*']);
  });

  it('treats an empty variable as unset and uses the default', () => {
    const env = validateEnv({ ...BASE, PORT: '' });
    expect(env.PORT).toBe(3000);
  });

  it('keeps an intentionally empty Strapi token without failing', () => {
    const env = validateEnv({ ...BASE, STRAPI_API_TOKEN: '' });
    expect(env.STRAPI_API_TOKEN).toBe('');
  });

  it('rejects a Strapi base url that is not http(s)', () => {
    expect(() => validateEnv({ ...BASE, STRAPI_BASE_URL: 'ftp://cms.example' })).toThrow(
      EnvValidationError,
    );
  });

  it('requires HTTPS for the public upstream sources', () => {
    expect(() =>
      validateEnv({ ...BASE, CANTEEN_SOURCE_URL: 'http://meine-mensa.example/api' }),
    ).toThrow(EnvValidationError);
    expect(() =>
      validateEnv({ ...BASE, WEBUNTIS_BASE_URL: 'http://webuntis.example/api' }),
    ).toThrow(EnvValidationError);
  });

  it('accepts explicitly configured HTTPS upstream sources', () => {
    const env = validateEnv({
      ...BASE,
      CANTEEN_SOURCE_URL: 'https://meine-mensa.example/api',
      WEBUNTIS_BASE_URL: 'https://webuntis.example/api',
    });

    expect(env.CANTEEN_SOURCE_URL).toBe('https://meine-mensa.example/api');
    expect(env.WEBUNTIS_BASE_URL).toBe('https://webuntis.example/api');
  });

  it('coerces and range-checks numeric settings', () => {
    expect(() => validateEnv({ ...BASE, PORT: '70000' })).toThrow();
    expect(validateEnv({ ...BASE, PORT: '8080' }).PORT).toBe(8080);
  });

  it('parses boolean-ish flags', () => {
    expect(validateEnv({ ...BASE, CANTEEN_SYNC_ON_BOOT: 'true' }).CANTEEN_SYNC_ON_BOOT).toBe(true);
    expect(validateEnv({ ...BASE, CANTEEN_SYNC_ON_BOOT: '0' }).CANTEEN_SYNC_ON_BOOT).toBe(false);
    expect(validateEnv({ ...BASE, USER_TEST_DATA_ENABLED: '1' }).USER_TEST_DATA_ENABLED).toBe(true);
  });

  it('bounds what the canteen client may buffer', () => {
    expect(validateEnv(BASE).CANTEEN_MAX_RESPONSE_BYTES).toBe(8_000_000);
    expect(
      validateEnv({ ...BASE, CANTEEN_MAX_RESPONSE_BYTES: '100000' }).CANTEEN_MAX_RESPONSE_BYTES,
    ).toBe(100_000);
    // Not a limit anyone should be able to switch off by widening it.
    expect(() => validateEnv({ ...BASE, CANTEEN_MAX_RESPONSE_BYTES: '1000' })).toThrow();
  });

  describe('Hochschulsport (anny)', () => {
    it('applies the documented defaults from docs/sports.md §7', () => {
      const env = validateEnv({ ...BASE });
      expect(env.SPORTS_ENABLED).toBe(true);
      expect(env.SPORTS_SYNC_CRON).toBe('0 */6 * * *');
      expect(env.SPORTS_SYNC_ON_BOOT).toBe(true);
      expect(env.SPORTS_SOURCE_BASE_URL).toBe('https://b.anny.co/api/v1');
      expect(env.SPORTS_ORGANIZATION_SLUG).toBe('hochschulsport');
      expect(env.SPORTS_BOOKING_BASE_URL).toBe('https://anny.co/b/book');
      expect(env.SPORTS_HTTP_TIMEOUT_MS).toBe(15_000);
      expect(env.SPORTS_RETRY_ATTEMPTS).toBe(2);
      expect(env.SPORTS_REQUEST_SPACING_MS).toBe(500);
      expect(env.SPORTS_MAX_RESPONSE_BYTES).toBe(2_000_000);
      expect(env.SPORTS_STALE_AFTER_MINUTES).toBe(1440);
    });

    it('sends a neutral User-Agent without person or project data', () => {
      const agent = validateEnv({ ...BASE }).SPORTS_USER_AGENT;
      expect(agent.length).toBeGreaterThan(0);
      expect(agent).not.toMatch(/https?:|@|campus|k(ö|oe|o)then|python-urllib/i);
    });

    it('requires HTTPS for the source and the booking links', () => {
      expect(() =>
        validateEnv({ ...BASE, SPORTS_SOURCE_BASE_URL: 'http://b.anny.co/api/v1' }),
      ).toThrow(/SPORTS_SOURCE_BASE_URL/);
      expect(() =>
        validateEnv({ ...BASE, SPORTS_BOOKING_BASE_URL: 'http://anny.co/b/book' }),
      ).toThrow(/SPORTS_BOOKING_BASE_URL/);
    });

    it('only accepts a plain organisation slug', () => {
      expect(() => validateEnv({ ...BASE, SPORTS_ORGANIZATION_SLUG: '../admin' })).toThrow(
        /SPORTS_ORGANIZATION_SLUG/,
      );
    });

    it('can be switched off', () => {
      expect(validateEnv({ ...BASE, SPORTS_ENABLED: 'false' }).SPORTS_ENABLED).toBe(false);
    });

    it('bounds the response size and the request spacing', () => {
      expect(() => validateEnv({ ...BASE, SPORTS_MAX_RESPONSE_BYTES: '100' })).toThrow(
        /SPORTS_MAX_RESPONSE_BYTES/,
      );
      expect(() => validateEnv({ ...BASE, SPORTS_REQUEST_SPACING_MS: '-1' })).toThrow(
        /SPORTS_REQUEST_SPACING_MS/,
      );
    });
  });

  describe('DOCS_ENABLED', () => {
    it('serves the docs page outside production', () => {
      expect(validateEnv({ ...BASE, NODE_ENV: 'development' }).DOCS_ENABLED).toBe(true);
    });

    it('does not serve it in production unless asked to', () => {
      // The page runs under a looser CSP than the API on the same origin, and
      // the contract it renders is already published and versioned.
      expect(
        validateEnv({ ...BASE, NODE_ENV: 'production', CORS_ALLOWED_ORIGINS: 'https://a.example' })
          .DOCS_ENABLED,
      ).toBe(false);
    });

    it('honours an explicit decision in either direction', () => {
      expect(
        validateEnv({
          ...BASE,
          NODE_ENV: 'production',
          CORS_ALLOWED_ORIGINS: 'https://a.example',
          DOCS_ENABLED: 'true',
        }).DOCS_ENABLED,
      ).toBe(true);
      expect(
        validateEnv({ ...BASE, NODE_ENV: 'development', DOCS_ENABLED: 'false' }).DOCS_ENABLED,
      ).toBe(false);
    });
  });

  describe('CORS_ALLOWED_ORIGINS production validation', () => {
    it.each([
      'null',
      'http://public.example',
      'https://a.example/',
      'https://a.example/path',
      'https://user:pass@a.example',
      'not-a-url',
    ])('rejects unsafe origin %s in production', (origin) => {
      expect(() =>
        validateEnv({ ...BASE, NODE_ENV: 'production', CORS_ALLOWED_ORIGINS: origin }),
      ).toThrow(EnvValidationError);
    });

    it('permits explicit https origins and local loopback http origins in production', () => {
      expect(
        validateEnv({
          ...BASE,
          NODE_ENV: 'production',
          CORS_ALLOWED_ORIGINS:
            'https://campus.example,http://localhost:3000,http://127.0.0.1:43000',
        }).CORS_ALLOWED_ORIGINS,
      ).toEqual(['https://campus.example', 'http://localhost:3000', 'http://127.0.0.1:43000']);
    });
  });
});
