import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { validateEnv } from './env.schema';

/**
 * The deployment profiles in `infrastructure/` must not quietly run the
 * timetable sync on another schedule than the one the code and the docs
 * describe. The public view costs one upstream request per class, so the
 * catalogue and the entries run once a day, one after the other — not both
 * at the top of every hour — and the plan only counts as stale once a daily
 * run has been missed.
 */

const repositoryRoot = join(__dirname, '../../../..');

const keys = [
  'WEBUNTIS_GROUP_SYNC_CRON',
  'WEBUNTIS_ENTRY_SYNC_CRON',
  'WEBUNTIS_STALE_AFTER_MINUTES',
] as const;

const profiles = [
  'infrastructure/vps/compose.yaml',
  'infrastructure/vps/.env.example',
  'infrastructure/vps/campus-production.example',
  'infrastructure/vps/campus-test-api.example',
  'infrastructure/local/compose.yaml',
  'infrastructure/local/.env.example',
  'infrastructure/myaioffice-dev/compose.yaml',
  'infrastructure/myaioffice-dev/.env.example',
];

/** Every value a profile gives [key]: an env assignment or a compose default. */
function valuesOf(text: string, key: string): string[] {
  const values: string[] = [];
  const assignment = new RegExp(`^${key}="?([^"\\n]*)"?$`, 'gm');
  const composeDefault = new RegExp(`${key}:\\s*'?\\$\\{${key}:-([^}]*)\\}'?`, 'g');
  for (const match of text.matchAll(assignment)) values.push(match[1]!.trim());
  for (const match of text.matchAll(composeDefault)) values.push(match[1]!.trim());
  return values;
}

describe('deployment profiles', () => {
  const defaults = validateEnv({ DATABASE_URL: 'postgresql://u:p@localhost:5432/db' });

  it.each(profiles)('%s schedules the timetable sync as the code does', (profile) => {
    const text = readFileSync(join(repositoryRoot, profile), 'utf8');
    for (const key of keys) {
      const values = valuesOf(text, key);
      expect({ key, found: values.length > 0 }).toEqual({ key, found: true });
      for (const value of values) {
        expect({ key, value }).toEqual({ key, value: String(defaults[key]) });
      }
    }
  });

  // A cron the worker cannot read stops it at boot (env.schema.ts).
  it.each(profiles)('%s sets only cron expressions the worker can run', (profile) => {
    const text = readFileSync(join(repositoryRoot, profile), 'utf8');
    const crons = new Set([...text.matchAll(/\b([A-Z_]+_CRON)\b/g)].map((match) => match[1]!));
    for (const key of crons) {
      for (const value of valuesOf(text, key).filter((found) => found.length > 0)) {
        expect(() =>
          validateEnv({ DATABASE_URL: 'postgresql://u:p@localhost:5432/db', [key]: value }),
        ).not.toThrow();
      }
    }
  });

  /**
   * The compose files that list each variable per service (the VPS profile
   * shares one block). A setting the API reads but only the worker receives
   * leaves the two disagreeing: the worker imports 210 days of timetable and
   * the API goes on advertising 28.
   */
  describe.each([
    'infrastructure/local/compose.yaml',
    'infrastructure/myaioffice-dev/compose.yaml',
  ])('%s', (profile) => {
    const text = readFileSync(join(repositoryRoot, profile), 'utf8');
    const serviceBlock = (name: string): string => {
      const match = new RegExp(`^  ${name}:\\n((?:(?:    .*)?\\n)*)`, 'm').exec(text);
      if (!match) throw new Error(`${profile} has no service ${name}`);
      return match[1]!;
    };

    it.each([
      ['api', 'WEBUNTIS_LOOKAHEAD_DAYS'],
      ['api', 'CANTEEN_STALE_AFTER_MINUTES'],
      ['api', 'SPORTS_STALE_AFTER_MINUTES'],
      ['api', 'PUBLIC_CALENDAR_FALLBACK_TIME_ZONE'],
      ['worker', 'PUBLIC_CALENDAR_FALLBACK_TIME_ZONE'],
    ])('hands the %s the %s it reads', (service, key) => {
      expect(serviceBlock(service)).toMatch(new RegExp(`^ {6}${key}: \\$\\{${key}:-`, 'm'));
    });

    it('gives the API and the worker the same default for a setting both receive', () => {
      const defaultsOf = (service: string): Map<string, string> =>
        new Map(
          [...serviceBlock(service).matchAll(/^ {6}([A-Z_]+): '?\$\{\1:-([^}]*)\}'?$/gm)].map(
            (match) => [match[1]!, match[2]!],
          ),
        );
      const api = defaultsOf('api');
      const worker = defaultsOf('worker');
      expect(api.size).toBeGreaterThan(5);
      for (const [key, value] of api) {
        if (worker.has(key)) expect({ key, value }).toEqual({ key, value: worker.get(key) });
      }
    });
  });

  /**
   * Strapi trusts the forwarding headers of its one proxy hop
   * (`apps/cms/config/server.ts`), and nginx hands on every header a client
   * sent unless told otherwise. Koa prefers `X-Forwarded-Host` over `Host`,
   * so a client could name the host Strapi believes it is served under.
   */
  it.each([
    'infrastructure/vps/edge/koethen-cms.sturahsa.de.conf',
    'infrastructure/vps/edge/campus-test-cms.erikspace.eu.conf',
  ])('%s names the forwarded host itself on every proxied location', (profile) => {
    const text = readFileSync(join(repositoryRoot, profile), 'utf8');
    const proxied = [...text.matchAll(/^\s*proxy_pass http:/gm)].length;
    const pinned = [...text.matchAll(/^\s*proxy_set_header X-Forwarded-Host \$server_name;$/gm)]
      .length;

    expect(proxied).toBeGreaterThan(0);
    expect(pinned).toBe(proxied);
  });

  it('vps compose respects an explicitly empty DOCS_ENABLED= instead of overriding it to true', () => {
    const text = readFileSync(join(repositoryRoot, 'infrastructure/vps/compose.yaml'), 'utf8');
    expect(text).toMatch(/^\s*DOCS_ENABLED:\s*'\$\{DOCS_ENABLED-true\}'$/m);
    expect(text).not.toMatch(/^\s*DOCS_ENABLED:\s*'\$\{DOCS_ENABLED:-true\}'$/m);
  });

  it.each([
    'infrastructure/local/compose.yaml',
    'infrastructure/vps/compose.yaml',
    'infrastructure/myaioffice-dev/compose.yaml',
  ])('%s mounts every tmpfs with noexec, nosuid, and nodev', (profile) => {
    const text = readFileSync(join(repositoryRoot, profile), 'utf8');
    const tmpfsEntries = [...text.matchAll(/^\s*-\s+(\/[^:\s]+:[^\n]+)$/gm)].map((m) => m[1]!);
    expect(tmpfsEntries.length).toBeGreaterThan(0);
    for (const entry of tmpfsEntries) {
      if (entry.includes(':ro') || entry.includes(':/')) continue;
      expect(entry).toContain('noexec');
      expect(entry).toContain('nosuid');
      expect(entry).toContain('nodev');
    }
  });

  it.each([
    'infrastructure/vps/edge/campus-koethen-api.sturahsa.de.conf',
    'infrastructure/vps/edge/campus-test-api.erikspace.eu.conf',
  ])('%s bounds engagement writes with dedicated global rate and connection limits', (profile) => {
    const text = readFileSync(join(repositoryRoot, profile), 'utf8');
    expect(text).toContain('limit_req zone=campus_engagement_global ');
    expect(text).toContain('limit_conn campus_engagement_conn_global ');
    expect(text).toContain('add_header X-Frame-Options "DENY" always;');
    expect(text).toContain(
      "add_header Content-Security-Policy \"default-src 'none'; frame-ancestors 'none'\" always;",
    );
  });

  it.each([
    'infrastructure/vps/edge/koethen-cms.sturahsa.de.conf',
    'infrastructure/vps/edge/campus-test-cms.erikspace.eu.conf',
  ])('%s blocks admin webhooks/transfer at the edge and bounds uploads cleanly', (profile) => {
    const text = readFileSync(join(repositoryRoot, profile), 'utf8');
    expect(text).toMatch(/location ~\* \^\/admin\/\(webhooks\|transfer\)/);
    expect(text).toContain('location = /_health');
    expect(text).toContain('client_max_body_size 13m;');
    expect(text).toContain('proxy_request_buffering off;');
    expect(text).toContain('add_header X-Frame-Options "DENY" always;');
  });
});
