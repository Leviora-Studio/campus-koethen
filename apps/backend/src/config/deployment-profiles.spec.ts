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
});
