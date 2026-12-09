import { validateEnv } from '../src/config/env.schema';
import {
  IcsClientError,
  IcsFetchResult,
} from '../src/modules/public-calendar/google-public-ics.client';
import { PublicCalendarSyncService } from '../src/modules/public-calendar/public-calendar-sync.service';
import { PublicCalendarService } from '../src/modules/public-calendar/public-calendar.service';
import type { PrismaService } from '../src/prisma/prisma.service';
import {
  addCalendarDays,
  campusDayEnd,
  campusDayStart,
  campusToday,
} from '../src/common/time/campus-date';
import { createTestPrisma, resetDatabase } from './helpers/database';

// Real PostgreSQL setup and cleanup can exceed Jest's 5s default on shared CI.
jest.setTimeout(60_000);

/**
 * Integration tests for the public-calendar sync against a REAL Postgres.
 * All fixtures are synthetic (fictional calendars, no real Google ids).
 */

const CID = Buffer.from('beispielkalender-a@group.calendar.google.com', 'utf8').toString(
  'base64url',
);
const SHARE = `https://calendar.google.com/calendar/u/0?cid=${CID}`;

function strapiEntry(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    slug: 'beispielkalender-a',
    name: 'Beispielkalender A',
    description: 'Öffentliche Veranstaltungen',
    googleShareUrl: SHARE,
    iconKey: 'calendar',
    sortOrder: 1,
    isActive: true,
    defaultSubscribed: true,
    includeEventDescription: true,
    includeEventLocation: true,
    channel: { slug: 'campus-events', colorHex: '#5B3FD0' },
    ...overrides,
  };
}

function icsWith(events: Array<{ uid: string; dayOffset: number; summary: string }>): string {
  const lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Synthetic//Test//EN'];
  for (const e of events) {
    const d = new Date(Date.now() + e.dayOffset * 86_400_000);
    const stamp = d
      .toISOString()
      .replace(/[-:]/g, '')
      .replace(/\.\d{3}Z$/, 'Z');
    lines.push(
      'BEGIN:VEVENT',
      `UID:${e.uid}`,
      'DTSTAMP:20260101T000000Z',
      `DTSTART:${stamp}`,
      `DTEND:${stamp}`,
      `SUMMARY:${e.summary}`,
      'END:VEVENT',
    );
  }
  lines.push('END:VCALENDAR');
  return lines.join('\r\n') + '\r\n';
}

class FakeStrapi {
  de: unknown[] = [];
  en: unknown[] = [];
  error: Error | null = null;
  get = async (_path: string, query?: Record<string, unknown>): Promise<unknown> => {
    if (this.error) throw this.error;
    const data = query?.locale === 'en' ? this.en : this.de;
    return {
      data,
      meta: { pagination: { page: 1, pageSize: 100, pageCount: 1, total: data.length } },
    };
  };
}

class FakeIcs {
  next: IcsFetchResult | Error = { kind: 'ok', body: '', etag: null, lastModified: null };
  fetchCalendar = async (): Promise<IcsFetchResult> => {
    if (this.next instanceof Error) throw this.next;
    return this.next;
  };
}

describe('PublicCalendarSyncService (integration)', () => {
  const env = validateEnv(process.env);
  let prisma: PrismaService;
  let strapi: FakeStrapi;
  let ics: FakeIcs;
  let sync: PublicCalendarSyncService;
  let read: PublicCalendarService;

  const okBody = (body: string): IcsFetchResult => ({
    kind: 'ok',
    body,
    etag: null,
    lastModified: null,
  });

  beforeAll(() => {
    prisma = createTestPrisma() as unknown as PrismaService;
  });
  afterAll(async () => {
    await (prisma as unknown as { $disconnect: () => Promise<void> }).$disconnect();
  });
  beforeEach(async () => {
    await resetDatabase(prisma);
    strapi = new FakeStrapi();
    ics = new FakeIcs();
    sync = new PublicCalendarSyncService(prisma, strapi as never, ics as never, env);
    read = new PublicCalendarService(prisma, env);
  });

  async function seedReadyCalendar(
    body = icsWith([{ uid: 'a', dayOffset: 2, summary: 'Beispielsitzung' }]),
  ): Promise<void> {
    strapi.de = [strapiEntry()];
    await sync.syncCatalog();
    ics.next = okBody(body);
    await sync.syncCalendarEvents('beispielkalender-a');
  }

  /** Dates the first refusal back past the grace period, as if Google had refused all along. */
  async function expireRevocationGrace(): Promise<void> {
    const hours = env.PUBLIC_CALENDAR_REVOCATION_GRACE_HOURS + 1;
    await prisma.publicCalendar.updateMany({
      where: { revocationSuspectedAt: { not: null } },
      data: { revocationSuspectedAt: new Date(Date.now() - hours * 60 * 60 * 1000) },
    });
  }

  describe('catalogue', () => {
    it('mirrors a valid definition as pending (not yet servable)', async () => {
      strapi.de = [strapiEntry()];
      const outcome = await sync.syncCatalog();
      expect(outcome.status).toBe('success');
      const row = await prisma.publicCalendar.findUnique({ where: { slug: 'beispielkalender-a' } });
      expect(row?.googleCalendarId).toBe('beispielkalender-a@group.calendar.google.com');
      expect(row?.operationalStatus).toBe('pending');
      // Not servable until a first successful event sync.
      const listed = await read.listCalendars({ requestedLocale: 'de', resolvedLocale: 'de' });
      expect(listed.data).toHaveLength(0);
    });

    it('an empty catalogue keeps the last good definitions', async () => {
      strapi.de = [strapiEntry()];
      await sync.syncCatalog();
      strapi.de = [];
      const outcome = await sync.syncCatalog();
      expect(outcome.status).toBe('empty');
      const count = await prisma.publicCalendar.count();
      expect(count).toBe(1);
    });

    it('mirrors channel and colour from Strapi and drops a second calendar of a channel', async () => {
      strapi.de = [
        strapiEntry({ slug: 'cal-1', channel: { slug: 'shared-channel', colorHex: '#c2185b' } }),
        strapiEntry({ slug: 'cal-2', channel: { slug: 'shared-channel', colorHex: '#c2185b' } }),
      ];
      const outcome = await sync.syncCatalog();
      expect(outcome.status).toBe('success');
      expect(outcome.accepted).toBe(1);
      expect(outcome.rejected).toBe(1);

      const cal1 = await prisma.publicCalendar.findUnique({ where: { slug: 'cal-1' } });
      const cal2 = await prisma.publicCalendar.findUnique({ where: { slug: 'cal-2' } });

      expect(cal1?.channelSlug).toBe('shared-channel');
      expect(cal1?.colorHex).toBe('#C2185B');
      expect(cal2).toBeNull();
    });

    it('keeps an independent calendar available for the website', async () => {
      strapi.de = [
        strapiEntry(),
        strapiEntry({ slug: 'cal-2', channel: { slug: 'other', colorHex: '#5B3FD0' } }),
      ];
      await sync.syncCatalog();
      strapi.de = [
        strapiEntry({ channel: null }),
        strapiEntry({ slug: 'cal-2', channel: { slug: 'other', colorHex: '#5B3FD0' } }),
      ];
      const outcome = await sync.syncCatalog();

      expect(outcome.status).toBe('success');
      const row = await prisma.publicCalendar.findUnique({ where: { slug: 'beispielkalender-a' } });
      expect(row?.isActive).toBe(true);
      expect(row?.channelSlug).toBeNull();
    });

    it('never serves a calendar that has no channel', async () => {
      await seedReadyCalendar();
      const before = await read.listCalendars({ requestedLocale: 'de', resolvedLocale: 'de' });
      expect(before.data).toHaveLength(1);
      await prisma.publicCalendar.update({
        where: { slug: 'beispielkalender-a' },
        data: { channelSlug: null },
      });

      const listed = await read.listCalendars({ requestedLocale: 'de', resolvedLocale: 'de' });
      expect(listed.data).toHaveLength(0);
    });

    it('moves a channel to another calendar despite the unique constraint', async () => {
      strapi.de = [
        strapiEntry({ slug: 'cal-1', sortOrder: 1 }),
        strapiEntry({
          slug: 'cal-2',
          sortOrder: 2,
          channel: { slug: 'stura', colorHex: '#5B3FD0' },
        }),
      ];
      await sync.syncCatalog();
      // The channel now belongs to the calendar listed first, and a calendar
      // that is about to be retired still holds the other one.
      strapi.de = [
        strapiEntry({
          slug: 'cal-1',
          sortOrder: 1,
          channel: { slug: 'stura', colorHex: '#5B3FD0' },
        }),
      ];

      const outcome = await sync.syncCatalog();

      expect(outcome.status).toBe('success');
      const cal1 = await prisma.publicCalendar.findUnique({ where: { slug: 'cal-1' } });
      const cal2 = await prisma.publicCalendar.findUnique({ where: { slug: 'cal-2' } });
      expect(cal1?.channelSlug).toBe('stura');
      expect(cal2).toMatchObject({ isActive: false, channelSlug: null });
    });

    it('a Strapi failure keeps the last good definitions', async () => {
      strapi.de = [strapiEntry()];
      await sync.syncCatalog();
      strapi.error = new Error('boom');
      const outcome = await sync.syncCatalog();
      expect(outcome.status).toBe('failed');
      expect(await prisma.publicCalendar.count()).toBe(1);
    });
  });

  describe('events', () => {
    it('a successful sync makes the calendar servable with events', async () => {
      await seedReadyCalendar();
      const row = await prisma.publicCalendar.findUnique({ where: { slug: 'beispielkalender-a' } });
      expect(row?.operationalStatus).toBe('ready');
      expect(await prisma.publicCalendarEvent.count()).toBe(1);
      const listed = await read.listCalendars({ requestedLocale: 'de', resolvedLocale: 'de' });
      expect(listed.data).toHaveLength(1);
      expect(listed.data[0]?.googleOpenUrl).toContain('calendar.google.com/calendar/render');
    });

    it('reconciliation removes stale events within the window', async () => {
      await seedReadyCalendar();
      ics.next = okBody(icsWith([{ uid: 'b', dayOffset: 3, summary: 'Neuer Termin' }]));
      await sync.syncCalendarEvents('beispielkalender-a');
      const events = await prisma.publicCalendarEvent.findMany();
      expect(events).toHaveLength(1);
      expect(events[0]?.uid).toBe('b');
    });

    it('rewrites only the occurrence the feed actually changed', async () => {
      const body = icsWith([
        { uid: 'a', dayOffset: 2, summary: 'Sitzung A' },
        { uid: 'b', dayOffset: 3, summary: 'Sitzung B' },
        { uid: 'c', dayOffset: 4, summary: 'Sitzung C' },
      ]);
      await seedReadyCalendar(body);

      const before = await prisma.publicCalendarEvent.findMany({ orderBy: { uid: 'asc' } });
      expect(before).toHaveLength(3);

      // One appointment was renamed upstream; the rest of the feed is
      // byte-for-byte what the previous run already stored.
      ics.next = okBody(body.replace('SUMMARY:Sitzung B', 'SUMMARY:Sitzung B (verschoben)'));
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      expect(outcome.status).toBe('success');

      const after = await prisma.publicCalendarEvent.findMany({ orderBy: { uid: 'asc' } });
      // Nothing was recreated: reconciliation is an update, not a rewrite.
      expect(after.map((event) => event.id)).toEqual(before.map((event) => event.id));
      expect(after.find((event) => event.uid === 'b')!.title).toBe('Sitzung B (verschoben)');

      for (const uid of ['a', 'c']) {
        const previous = before.find((event) => event.uid === uid)!;
        const current = after.find((event) => event.uid === uid)!;
        expect({ ...current, lastSeenAt: null, updatedAt: null }).toEqual({
          ...previous,
          lastSeenAt: null,
          updatedAt: null,
        });
        // Untouched in content, but still confirmed as seen by this run.
        expect(current.lastSeenAt.getTime()).toBeGreaterThanOrEqual(previous.lastSeenAt.getTime());
      }
    });

    it('a temporary error keeps the last good events and marks the calendar stale', async () => {
      await seedReadyCalendar();
      ics.next = new IcsClientError('timeout', 'The calendar feed request timed out.');
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      expect(outcome.status).toBe('stale');
      expect(await prisma.publicCalendarEvent.count()).toBe(1); // kept
      const row = await prisma.publicCalendar.findUnique({ where: { slug: 'beispielkalender-a' } });
      expect(row?.operationalStatus).toBe('stale');
      // A stale calendar is still served (with the age reported).
      const listed = await read.listCalendars({ requestedLocale: 'de', resolvedLocale: 'de' });
      expect(listed.data).toHaveLength(1);
      expect(listed.data[0]?.dataStale).toBe(true);
    });

    it('a first refusal keeps serving the last good events as stale', async () => {
      await seedReadyCalendar();
      ics.next = new IcsClientError('permissionRevoked', 'The calendar is no longer public.', 410);
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      expect(outcome).toMatchObject({ status: 'stale', errorCode: 'permissionRevoked' });
      expect(await prisma.publicCalendarEvent.count()).toBe(1);
      const row = await prisma.publicCalendar.findUnique({ where: { slug: 'beispielkalender-a' } });
      expect(row?.operationalStatus).toBe('stale');
      expect(row?.revocationSuspectedAt).toBeInstanceOf(Date);
      const listed = await read.listCalendars({ requestedLocale: 'de', resolvedLocale: 'de' });
      expect(listed.data).toHaveLength(1);
      expect(listed.data[0]?.dataStale).toBe(true);
    });

    it('a feed refused for the whole grace period hides the calendar and clears its events', async () => {
      await seedReadyCalendar();
      ics.next = new IcsClientError('permissionRevoked', 'The calendar is no longer public.', 410);
      await sync.syncCalendarEvents('beispielkalender-a');
      await expireRevocationGrace();
      ics.next = new IcsClientError('permissionRevoked', 'The calendar is no longer public.', 410);
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      expect(outcome.status).toBe('revoked');
      expect(await prisma.publicCalendarEvent.count()).toBe(0);
      const row = await prisma.publicCalendar.findUnique({ where: { slug: 'beispielkalender-a' } });
      expect(row?.operationalStatus).toBe('revoked');
      const listed = await read.listCalendars({ requestedLocale: 'de', resolvedLocale: 'de' });
      expect(listed.data).toHaveLength(0);
    });

    it('a feed that comes back unchanged after a 404 is restored, not "ready" and empty', async () => {
      const body = icsWith([{ uid: 'a', dayOffset: 2, summary: 'Beispielsitzung' }]);
      await seedReadyCalendar(body);
      ics.next = new IcsClientError('feedNotFound', 'The calendar feed does not exist.', 404);
      await sync.syncCalendarEvents('beispielkalender-a');
      await expireRevocationGrace();
      ics.next = new IcsClientError('feedNotFound', 'The calendar feed does not exist.', 404);
      await sync.syncCalendarEvents('beispielkalender-a');
      const gone = await prisma.publicCalendar.findUnique({
        where: { slug: 'beispielkalender-a' },
      });
      expect(gone).toMatchObject({
        operationalStatus: 'unavailable',
        lastContentHash: null,
        revocationSuspectedAt: null,
      });

      ics.next = okBody(body);
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      expect(outcome.status).toBe('success');
      expect(await prisma.publicCalendarEvent.count()).toBe(1);
    });

    it('switching a text flag forces a re-parse of an unchanged feed', async () => {
      const body =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:mit-text\r\n' +
        'DTSTAMP:20260101T000000Z\r\n' +
        `DTSTART:${new Date(Date.now() + 2 * 86_400_000)
          .toISOString()
          .replace(/[-:]/g, '')
          .replace(/\.\d{3}Z$/, 'Z')}\r\n` +
        'DURATION:PT1H\r\nSUMMARY:Sitzung\r\nDESCRIPTION:Beschreibung\r\n' +
        'LOCATION:Beispielraum\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      await seedReadyCalendar(body);
      expect((await prisma.publicCalendarEvent.findFirst())?.description).toBe('Beschreibung');

      strapi.de = [strapiEntry({ includeEventDescription: false })];
      await sync.syncCatalog();
      ics.next = okBody(body);
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');

      expect(outcome.status).toBe('success');
      const stored = await prisma.publicCalendarEvent.findFirst();
      expect(stored).toMatchObject({ description: null, location: 'Beispielraum' });
    });

    it('never retires or downloads a seeded user-test calendar', async () => {
      await prisma.publicCalendar.create({
        data: {
          slug: 'user-test-stura',
          googleCalendarId: 'user-test-stura@user-test.invalid',
          nameDe: 'Testkalender',
          colorHex: '#5B3FD0',
          source: 'user-test',
          operationalStatus: 'ready',
          lastSuccessfulSyncAt: new Date(),
        },
      });
      await prisma.publicCalendar.create({
        data: {
          slug: 'perf-kalender',
          googleCalendarId: 'perf-kalender@perf.invalid',
          nameDe: 'Lastkalender',
          colorHex: '#5B3FD0',
        },
      });
      await seedReadyCalendar();

      const outcomes = await sync.syncEvents();

      expect(outcomes.map((outcome) => outcome.slug)).toEqual(['beispielkalender-a']);
      const seeded = await prisma.publicCalendar.findUnique({ where: { slug: 'user-test-stura' } });
      expect(seeded).toMatchObject({ isActive: true, operationalStatus: 'ready' });
    });

    it('an unchanged content hash skips re-processing but stays ready', async () => {
      const body = icsWith([{ uid: 'a', dayOffset: 2, summary: 'Beispielsitzung' }]);
      await seedReadyCalendar(body);
      ics.next = okBody(body);
      // Same body → same hash → notModified fast-path.
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      expect(outcome.status).toBe('notModified');
      expect(await prisma.publicCalendarEvent.count()).toBe(1);
    });

    it('keeps past occurrences outside the import window', async () => {
      await seedReadyCalendar();
      const calendar = await prisma.publicCalendar.findUniqueOrThrow({
        where: { slug: 'beispielkalender-a' },
      });
      const day = 86_400_000;
      const past = (key: string, endedDaysAgo: number) => {
        const endsAt = new Date(Date.now() - endedDaysAgo * day);
        return {
          calendarId: calendar.id,
          occurrenceKey: key,
          uid: key,
          title: key,
          startsAt: new Date(endsAt.getTime() - 3_600_000),
          endsAt,
        };
      };
      await prisma.publicCalendarEvent.createMany({
        data: [past('vor-400-tagen', 400), past('vor-300-tagen', 300)],
      });

      await sync.syncEvents();

      const keys = (await prisma.publicCalendarEvent.findMany({ select: { occurrenceKey: true } }))
        .map((row) => row.occurrenceKey)
        .sort();
      expect(keys).toContain('vor-400-tagen');
      expect(keys).toContain('vor-300-tagen');
    });

    it('removes a withdrawn event that began before the window and still reaches into it', async () => {
      // The feed answers for every occurrence that overlaps the window, also
      // for one that began before it: a lecture period of several weeks. Once
      // the source no longer carries it, it has to go. The API serves rows by
      // overlap and would otherwise show it beside its replacement until the
      // day it ends.
      await seedReadyCalendar();
      const calendar = await prisma.publicCalendar.findUniqueOrThrow({
        where: { slug: 'beispielkalender-a' },
      });
      const day = 86_400_000;
      const beforeWindow = env.PUBLIC_CALENDAR_LOOKBACK_DAYS + 5;
      await prisma.publicCalendarEvent.createMany({
        data: [
          {
            calendarId: calendar.id,
            occurrenceKey: 'laeuft-noch',
            uid: 'laeuft-noch',
            title: 'Zurückgezogener Beispielzeitraum',
            startsAt: new Date(Date.now() - beforeWindow * day),
            endsAt: new Date(Date.now() + 5 * day),
          },
          {
            calendarId: calendar.id,
            occurrenceKey: 'laengst-vorbei',
            uid: 'laengst-vorbei',
            title: 'Vergangener Beispieltermin',
            startsAt: new Date(Date.now() - (beforeWindow + 1) * day),
            endsAt: new Date(Date.now() - beforeWindow * day),
          },
        ],
      });

      ics.next = okBody(icsWith([{ uid: 'b', dayOffset: 3, summary: 'Neuer Termin' }]));
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');

      expect(outcome.status).toBe('success');
      // The seeded appointment and the withdrawn period; what ended before
      // the window is not the feed's to confirm and stays.
      expect(outcome.removed).toBe(2);
      const keys = (await prisma.publicCalendarEvent.findMany({ select: { occurrenceKey: true } }))
        .map((row) => row.occurrenceKey)
        .sort();
      expect(keys).toEqual(['b', 'laengst-vorbei']);
      const served = await read.getAggregatedEvents(
        ['beispielkalender-a'],
        new Date(),
        new Date(Date.now() + 7 * day),
      );
      expect(served.events.map((event) => event.title)).toEqual(['Neuer Termin']);
    });

    it('keeps an event that began before the window while the feed still carries it', async () => {
      const day = 86_400_000;
      const stamp = (offsetDays: number): string =>
        new Date(Date.now() + offsetDays * day)
          .toISOString()
          .replace(/[-:]/g, '')
          .replace(/\.\d{3}Z$/, 'Z');
      const feed = (summary: string): string =>
        [
          'BEGIN:VCALENDAR',
          'VERSION:2.0',
          'PRODID:-//Synthetic//Test//EN',
          'BEGIN:VEVENT',
          'UID:laeuft-noch',
          'DTSTAMP:20260101T000000Z',
          `DTSTART:${stamp(-(env.PUBLIC_CALENDAR_LOOKBACK_DAYS + 5))}`,
          `DTEND:${stamp(5)}`,
          'SUMMARY:Beispielzeitraum',
          'END:VEVENT',
          'BEGIN:VEVENT',
          'UID:b',
          'DTSTAMP:20260101T000000Z',
          `DTSTART:${stamp(3)}`,
          `DTEND:${stamp(3)}`,
          `SUMMARY:${summary}`,
          'END:VEVENT',
          'END:VCALENDAR',
        ].join('\r\n') + '\r\n';

      await seedReadyCalendar(feed('Neuer Termin'));
      ics.next = okBody(feed('Neuer Termin (verschoben)'));
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');

      expect(outcome.status).toBe('success');
      expect(outcome.removed).toBe(0);
      const keys = (await prisma.publicCalendarEvent.findMany({ select: { occurrenceKey: true } }))
        .map((row) => row.occurrenceKey)
        .sort();
      expect(keys).toEqual(['b', 'laeuft-noch']);
    });
  });

  describe('review regressions', () => {
    it('stops importing an explicitly detached Google source while retaining stored events', async () => {
      await seedReadyCalendar();
      strapi.de = [strapiEntry({ googleShareUrl: null })];
      await sync.syncCatalog();
      expect((await prisma.publicCalendar.findFirstOrThrow()).isActive).toBe(false);
      expect(await prisma.publicCalendarEvent.count()).toBe(1);
      expect(await sync.syncEvents()).toEqual([]);
    });
    it('retires a removed Google calendar when only editorial calendars remain', async () => {
      await seedReadyCalendar();
      // The Google calendar is gone from Strapi; another calendar without a
      // feed is still published, so the catalogue is complete and not empty.
      strapi.de = [strapiEntry({ slug: 'nur-redaktionell', googleShareUrl: null })];
      const outcome = await sync.syncCatalog();

      expect(outcome.status).toBe('success');
      const row = await prisma.publicCalendar.findUnique({ where: { slug: 'beispielkalender-a' } });
      expect(row?.isActive).toBe(false);
      expect(await sync.syncEvents()).toEqual([]);
    });
    it('invalidates Google cache validators and readiness after a source change', async () => {
      await seedReadyCalendar();
      await prisma.publicCalendar.updateMany({
        data: { lastEtag: 'demo-etag', lastModified: 'demo-modified' },
      });
      const other = Buffer.from('other-demo@group.calendar.google.com').toString('base64url');
      strapi.de = [
        strapiEntry({ googleShareUrl: `https://calendar.google.com/calendar/u/0?cid=${other}` }),
      ];
      await sync.syncCatalog();
      const row = await prisma.publicCalendar.findFirstOrThrow();
      expect(row).toMatchObject({
        operationalStatus: 'pending',
        lastEtag: null,
        lastModified: null,
        lastContentHash: null,
        lastSuccessfulSyncAt: null,
      });
      expect(
        (
          await read.getAggregatedEvents(
            ['beispielkalender-a'],
            new Date(0),
            new Date('2030-01-01'),
          )
        ).events,
      ).toEqual([]);
    });
    it('forces a fresh import when description/location consent changes', async () => {
      await seedReadyCalendar();
      strapi.de = [strapiEntry({ includeEventDescription: false, includeEventLocation: false })];
      await sync.syncCatalog();
      // The validators go, so the next run imports afresh. The calendar stays
      // servable meanwhile: every read applies the new flags itself, so no
      // withdrawn description or location is served in between.
      expect(await prisma.publicCalendar.findFirstOrThrow()).toMatchObject({
        lastContentHash: null,
        lastEtag: null,
        lastModified: null,
        operationalStatus: 'ready',
      });
    });
    it('does not retire the last good calendar on a partially invalid catalogue', async () => {
      strapi.de = [strapiEntry(), strapiEntry({ slug: 'other-demo', channel: null })];
      await sync.syncCatalog();
      strapi.de = [
        strapiEntry({ channel: { slug: 'demo', colorHex: 'invalid' } }),
        strapiEntry({ slug: 'other-demo', channel: null }),
      ];
      await sync.syncCatalog();
      expect(
        (await prisma.publicCalendar.findUniqueOrThrow({ where: { slug: 'beispielkalender-a' } }))
          .isActive,
      ).toBe(true);
    });

    it('never deletes the last successful event stock on an empty feed', async () => {
      await seedReadyCalendar();
      ics.next = okBody(icsWith([]));
      await sync.syncCalendarEvents('beispielkalender-a');
      expect(await prisma.publicCalendarEvent.count()).toBe(1);
      expect((await prisma.publicCalendar.findFirstOrThrow()).operationalStatus).toBe('stale');
    });
    it('reconciles a valid feed whose events all lie before the window', async () => {
      // A calendar with nothing coming up is a normal state, not a broken feed:
      // the feed still carries events, they have only aged out of the window.
      await seedReadyCalendar();
      ics.next = okBody(
        icsWith([
          {
            uid: 'past',
            dayOffset: -(env.PUBLIC_CALENDAR_LOOKBACK_DAYS + 30),
            summary: 'Vergangener Beispieltermin',
          },
        ]),
      );
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      expect(outcome.status).toBe('empty');
      expect(outcome.removed).toBe(1);
      expect(await prisma.publicCalendarEvent.count()).toBe(0);
      expect((await prisma.publicCalendar.findFirstOrThrow()).operationalStatus).toBe('ready');
    });
    it('does not publish a response fetched before a concurrent source change', async () => {
      await seedReadyCalendar();
      ics.fetchCalendar = async () => {
        strapi.de = [
          strapiEntry({
            googleShareUrl: `https://calendar.google.com/calendar/render?cid=${Buffer.from('changed-demo@group.calendar.google.com').toString('base64url')}`,
          }),
        ];
        await sync.syncCatalog();
        return okBody(
          icsWith([{ uid: 'obsolete', dayOffset: 3, summary: 'Obsolete demo response' }]),
        );
      };
      expect((await sync.syncCalendarEvents('beispielkalender-a')).errorCode).toBe(
        'definitionChanged',
      );
      expect((await prisma.publicCalendar.findFirstOrThrow()).operationalStatus).toBe('pending');
      expect(
        await prisma.publicCalendarEvent.count({ where: { title: 'Obsolete demo response' } }),
      ).toBe(0);
    });
    it('does not delete retained events on an old request failing after a source change', async () => {
      await seedReadyCalendar();
      ics.fetchCalendar = async () => {
        strapi.de = [
          strapiEntry({
            googleShareUrl: `https://calendar.google.com/calendar/render?cid=${Buffer.from('changed-demo@group.calendar.google.com').toString('base64url')}`,
          }),
        ];
        await sync.syncCatalog();
        throw new IcsClientError('permissionRevoked', 'Demo revoked source');
      };
      const outcome = await sync.syncCalendarEvents('beispielkalender-a');
      // The run belongs to the old source: it records nothing over the reset.
      // The old feed's events went with the source change itself (catalogue
      // sync), not with this failing request.
      expect(outcome.errorCode).toBe('definitionChanged');
      expect(await prisma.publicCalendarEvent.count()).toBe(0);
      expect((await prisma.publicCalendar.findFirstOrThrow()).operationalStatus).toBe('pending');
    });
    it('refreshes an unchanged feed after the expansion window moves to a new day', async () => {
      const body = icsWith([{ uid: 'demo', dayOffset: 2, summary: 'Demo event' }]);
      await seedReadyCalendar(body);
      await prisma.publicCalendar.updateMany({
        data: { lastSuccessfulSyncAt: new Date(Date.now() - 86400000) },
      });
      ics.next = okBody(body);
      expect((await sync.syncCalendarEvents('beispielkalender-a')).status).toBe('success');
    });
  });

  describe('read model', () => {
    it('aggregated events with an empty selection returns nothing (never all)', async () => {
      await seedReadyCalendar();
      const from = new Date(Date.now() - 86_400_000);
      const to = new Date(Date.now() + 30 * 86_400_000);
      expect((await read.getAggregatedEvents([], from, to)).events).toHaveLength(0);
      expect(
        (await read.getAggregatedEvents(['beispielkalender-a'], from, to)).events,
      ).toHaveLength(1);
    });

    it('returns an event that starts before from and ends within the window', async () => {
      // Event spanning from -2 days to +1 day
      const ics =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\n' +
        'UID:spanning-event\r\nDTSTAMP:20260101T000000Z\r\n' +
        `DTSTART:${new Date(Date.now() - 2 * 86_400_000)
          .toISOString()
          .replace(/[-:]/g, '')
          .replace(/\.\d{3}Z$/, 'Z')}\r\n` +
        `DTEND:${new Date(Date.now() + 1 * 86_400_000)
          .toISOString()
          .replace(/[-:]/g, '')
          .replace(/\.\d{3}Z$/, 'Z')}\r\n` +
        'SUMMARY:Spanning Event\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';

      await seedReadyCalendar(ics);

      const from = new Date();
      const to = new Date(Date.now() + 3 * 86_400_000);

      const { events, truncated } = await read.getAggregatedEvents(
        ['beispielkalender-a'],
        from,
        to,
      );
      expect(events).toHaveLength(1);
      expect(events[0]?.title).toBe('Spanning Event');
      expect(truncated).toBe(false);
    });

    it('builds a combined Google embed URL for selected calendars', async () => {
      await seedReadyCalendar();
      const url = await read.buildGoogleViewUrl(['beispielkalender-a', 'beispielkalender-a'], 'de');
      expect(url).toContain('https://calendar.google.com/calendar/embed');
      expect(url).toContain('ctz=Europe%2FBerlin');
      // Deduplicated to a single src.
      expect(url.match(/src=/g)).toHaveLength(1);
    });
  });

  // All-day rows are civil dates at UTC midnight; the range bounds are Berlin
  // midnights, an hour or two earlier. The all-day event of the day before
  // the range ended at the UTC midnight after the first Berlin midnight and
  // was served as if it fell on the first day.
  describe('a range of campus days', () => {
    const fromDay = addCalendarDays(campusToday(), 3);
    const toDay = addCalendarDays(fromDay, 2);

    function allDayIcs(days: Array<{ uid: string; day: string }>): string {
      const compact = (day: string) => day.replace(/-/g, '');
      const lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Synthetic//Test//EN'];
      for (const { uid, day } of days) {
        lines.push(
          'BEGIN:VEVENT',
          `UID:${uid}`,
          'DTSTAMP:20260101T000000Z',
          `DTSTART;VALUE=DATE:${compact(day)}`,
          `DTEND;VALUE=DATE:${compact(addCalendarDays(day, 1))}`,
          `SUMMARY:${uid}`,
          'END:VEVENT',
        );
      }
      lines.push('END:VCALENDAR');
      return lines.join('\r\n') + '\r\n';
    }

    beforeEach(async () => {
      await seedReadyCalendar(
        allDayIcs([
          { uid: 'day-before', day: addCalendarDays(fromDay, -1) },
          { uid: 'first-day', day: fromDay },
          { uid: 'last-day', day: toDay },
          { uid: 'day-after', day: addCalendarDays(toDay, 1) },
        ]),
      );
    });

    it('serves exactly the all-day events of its days, for one calendar', async () => {
      const result = await read.getCalendarEvents(
        'beispielkalender-a',
        campusDayStart(fromDay),
        campusDayEnd(toDay),
      );
      expect(result?.events.map((e) => e.title)).toEqual(['first-day', 'last-day']);
    });

    it('serves exactly the all-day events of its days, across calendars', async () => {
      const { events } = await read.getAggregatedEvents(
        ['beispielkalender-a'],
        campusDayStart(fromDay),
        campusDayEnd(toDay),
      );
      expect(events.map((e) => e.title)).toEqual(['first-day', 'last-day']);
    });
  });
});
