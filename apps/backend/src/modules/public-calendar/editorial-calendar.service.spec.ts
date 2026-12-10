import { EditorialCalendarService } from './editorial-calendar.service';
import { StrapiClient, StrapiRequestError } from '../strapi/strapi.client';
import { PublicCalendarService } from './public-calendar.service';
import { PostsService } from '../posts/posts.service';
import { Env } from '../../config/env.schema';
import { campusDayEnd, campusDayStart } from '../../common/time/campus-date';

const locale = { requestedLocale: 'de' as const, resolvedLocale: 'de' as const };
const calendar = {
  slug: 'demo',
  name: 'Demo calendar',
  isActive: true,
  googleShareUrl: null,
  channel: { slug: 'demo-channel', colorHex: '#123456' },
};
const appointment = {
  slug: 'demo-appointment',
  title: 'Demo appointment',
  start: '2026-11-16T10:00:00Z',
  end: '2026-11-16T11:00:00Z',
  timeZone: 'Europe/Berlin',
  calendar: { slug: 'demo' },
};
function fixture() {
  const get = jest.fn(async (path: string) => ({
    data: path.includes('calendar-entries') ? [appointment] : [calendar],
    meta: { pagination: { pageCount: 1 } },
  }));
  const google = {
    listCalendars: jest.fn(async () => ({ data: [], translationFallback: false })),
    getAggregatedEvents: jest.fn(async () => ({ events: [], truncated: false })),
  };
  const posts = {
    getEvents: jest.fn(async () => ({
      data: [],
      pagination: { totalPages: 1 },
      translationFallback: false,
    })),
  };
  const service = new EditorialCalendarService(
    { get } as unknown as StrapiClient,
    google as unknown as PublicCalendarService,
    posts as unknown as PostsService,
    { PUBLIC_CALENDAR_API_MAX_EVENTS: 100 } as Env,
  );
  return { service, get, google, posts };
}
describe('editorial calendars', () => {
  it('serves a calendar and its appointments without any Google sync', async () => {
    const { service, google } = fixture();
    expect((await service.listCalendars(locale)).data[0]).toMatchObject({
      slug: 'demo',
      googleOpenUrl: '',
      dataStale: false,
    });
    const result = await service.events(
      ['demo'],
      new Date('2026-11-16'),
      new Date('2026-11-17'),
      locale,
    );
    expect(result.events).toHaveLength(1);
    expect(result.events[0]).toMatchObject({ source: 'editorial', title: 'Demo appointment' });
    expect(google.getAggregatedEvents).toHaveBeenCalledWith(
      [],
      expect.any(Date),
      expect.any(Date),
      {},
    );
  });
  // All-day entries are civil dates at UTC midnight; the range starts at the
  // Berlin midnight an hour earlier. The entry of the day before ended after
  // that instant and was served on the first day of the range.
  it('serves the all-day entries of the requested days only', async () => {
    const { service, get } = fixture();
    const allDay = (slug: string, start: string, end: string) => ({
      ...appointment,
      slug,
      title: slug,
      start,
      end,
      allDay: true,
    });
    get.mockImplementation(async (path: string) => ({
      data: path.includes('calendar-entries')
        ? [
            allDay('day-before', '2026-11-15T00:00:00Z', '2026-11-16T00:00:00Z'),
            allDay('first-day', '2026-11-16T00:00:00Z', '2026-11-17T00:00:00Z'),
            allDay('last-day', '2026-11-17T00:00:00Z', '2026-11-18T00:00:00Z'),
            allDay('day-after', '2026-11-18T00:00:00Z', '2026-11-19T00:00:00Z'),
          ]
        : [calendar],
      meta: { pagination: { pageCount: 1 } },
    }));

    const result = await service.events(
      ['demo'],
      campusDayStart('2026-11-16'),
      campusDayEnd('2026-11-17'),
      locale,
    );

    expect(result.events.map((e) => e.title)).toEqual(['first-day', 'last-day']);
  });
  it('serves the location of a calendar and keeps calendars whose location is unusable', async () => {
    const { service, get } = fixture();
    get.mockImplementation(async (path: string) => ({
      data: path.includes('calendar-entries')
        ? []
        : [
            { ...calendar, location: { slug: 'demo-ort', name: 'Demo-Ort', isActive: true } },
            { ...calendar, slug: 'demo-b', location: { slug: 'Kaputt', name: 'Kaputt' } },
            {
              ...calendar,
              slug: 'demo-c',
              location: { slug: 'alt', name: 'Alt', isActive: false },
            },
            { ...calendar, slug: 'demo-d' },
          ],
      meta: { pagination: { pageCount: 1 } },
    }));

    const { data } = await service.listCalendars(locale);

    expect(data.map((c) => [c.slug, c.location])).toEqual([
      ['demo', { slug: 'demo-ort', name: 'Demo-Ort' }],
      ['demo-b', null],
      ['demo-c', null],
      ['demo-d', null],
    ]);
    const [, query] = get.mock.calls[0]! as unknown as [string, Record<string, unknown>];
    expect(query['populate']).toMatchObject({
      location: { fields: ['slug', 'name', 'isActive'] },
    });
  });
  it('exposes the effective colour for linked and standalone calendars', async () => {
    const { service, get } = fixture();
    get.mockResolvedValue({
      data: [
        { ...calendar, colorHex: '#34ab78' },
        { ...calendar, slug: 'standalone', channel: null, colorHex: '#34ab78' },
        { ...calendar, slug: 'legacy', channel: null },
      ],
      meta: { pagination: { pageCount: 1 } },
    } as never);
    const { data } = await service.listCalendars(locale, true);
    expect(data.map((entry) => [entry.slug, entry.colorHex])).toEqual([
      ['demo', '#123456'],
      ['standalone', '#34AB78'],
      ['legacy', '#5B3FD0'],
    ]);
  });
  it('never queries all editorial entries for an empty selection', async () => {
    const { service, get } = fixture();
    expect((await service.events([], new Date(), new Date(), locale)).events).toEqual([]);
    expect(get).not.toHaveBeenCalled();
  });
  it('merges all three sources, with the event post winning', async () => {
    const { service, google, posts } = fixture();
    const post = {
      slug: 'demo-post',
      title: appointment.title,
      eventStart: appointment.start,
      eventEnd: appointment.end,
      eventAllDay: false,
      primaryChannel: { slug: 'another-demo-channel' },
      channels: [{ slug: 'demo-channel' }],
      content: [],
      heroImage: null,
    };
    posts.getEvents.mockResolvedValue({
      data: [post],
      pagination: { totalPages: 1 },
      translationFallback: false,
    } as never);
    google.getAggregatedEvents.mockResolvedValue({
      events: [
        {
          id: 'google',
          calendarId: 'demo-id',
          calendarSlug: 'demo',
          title: appointment.title,
          start: appointment.start,
          end: appointment.end,
          allDay: false,
          status: 'confirmed',
        },
      ],
      truncated: false,
    } as never);
    const result = await service.events(
      ['demo'],
      new Date('2026-11-16'),
      new Date('2026-11-17'),
      locale,
      true,
    );
    expect(result.events).toHaveLength(1);
    expect(result.events[0]?.source).toBe('post');
  });

  it('isolates the calendar catalogue cache from parameterized date-range queries', async () => {
    const { service, get } = fixture();

    await service.listCalendars(locale);
    const catalogCallsBefore = get.mock.calls.filter(([p]) => p === '/api/public-calendars').length;

    // Fire 12 distinct date-range queries (exceeding the old shared 8-slot cache).
    for (let day = 1; day <= 12; day += 1) {
      const from = new Date(Date.UTC(2026, 10, day));
      const to = new Date(Date.UTC(2026, 10, day + 1));
      await service.events(['demo'], from, to, locale);
    }

    const catalogCallsAfter = get.mock.calls.filter(([p]) => p === '/api/public-calendars').length;
    expect(catalogCallsAfter).toBe(catalogCallsBefore);
  });

  it('refuses further Strapi reads once its ceiling of simultaneous ones is reached', async () => {
    // Every distinct date range is its own cache key, so a burst of them
    // used to open as many Strapi reads at once as there were requests.
    const { service, get } = fixture();
    await service.listCalendars(locale);

    let release!: () => void;
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    get.mockImplementation(async (path: string) => {
      if (path.includes('calendar-entries')) await gate;
      return {
        data: path.includes('calendar-entries') ? [appointment] : [calendar],
        meta: { pagination: { pageCount: 1 } },
      };
    });

    const range = (day: number): [Date, Date] => [
      new Date(Date.UTC(2026, 10, day)),
      new Date(Date.UTC(2026, 10, day + 1)),
    ];
    const running = Array.from({ length: EditorialCalendarService.maxConcurrentReads }, (_, i) =>
      service.events(['demo'], ...range(i + 1), locale),
    );
    // Let every read reach Strapi.
    await new Promise((resolve) => setImmediate(resolve));

    await expect(service.events(['demo'], ...range(25), locale)).rejects.toMatchObject({
      code: 'UPSTREAM_UNAVAILABLE',
    });

    release();
    await expect(Promise.all(running)).resolves.toHaveLength(
      EditorialCalendarService.maxConcurrentReads,
    );
    // The slots are free again afterwards.
    await expect(service.events(['demo'], ...range(26), locale)).resolves.toMatchObject({
      truncated: false,
    });
  });

  it('reports a Strapi timeout as a timeout, like every other module', async () => {
    const { service, get } = fixture();
    get.mockRejectedValueOnce(new StrapiRequestError('timeout', 'Strapi request timed out'));
    await expect(service.listCalendars(locale)).rejects.toMatchObject({
      code: 'UPSTREAM_TIMEOUT',
    });

    get.mockRejectedValueOnce(new StrapiRequestError('unavailable', 'Strapi request failed'));
    await expect(service.listCalendars(locale)).rejects.toMatchObject({
      code: 'UPSTREAM_UNAVAILABLE',
    });
  });

  it('filters out all-day event posts that end before the requested campus days', async () => {
    const { service, get, posts } = fixture();
    get.mockImplementation(async (path: string) => ({
      data: path.includes('calendar-entries') ? [] : [calendar],
      meta: { pagination: { pageCount: 1 } },
    }));
    posts.getEvents.mockResolvedValue({
      data: [
        {
          slug: 'previous-day-allday',
          title: 'Previous day',
          eventStart: '2026-11-15T00:00:00.000Z',
          eventEnd: '2026-11-16T00:00:00.000Z',
          eventAllDay: true,
          primaryChannel: { slug: 'demo-channel' },
          channels: [{ slug: 'demo-channel' }],
          content: [],
          heroImage: null,
        },
        {
          slug: 'requested-day-allday',
          title: 'Requested day',
          eventStart: '2026-11-16T00:00:00.000Z',
          eventEnd: '2026-11-17T00:00:00.000Z',
          eventAllDay: true,
          primaryChannel: { slug: 'demo-channel' },
          channels: [{ slug: 'demo-channel' }],
          content: [],
          heroImage: null,
        },
      ],
      pagination: { totalPages: 1 },
      translationFallback: false,
    } as never);

    const result = await service.events(
      ['demo'],
      campusDayStart('2026-11-16'),
      campusDayEnd('2026-11-17'),
      locale,
      true,
    );

    expect(result.events.map((event) => event.title)).toEqual(['Requested day']);
  });

  it('does not mark events as translationFallback because of an unrelated untranslated calendar', async () => {
    const { service, get } = fixture();
    const en = { requestedLocale: 'en' as const, resolvedLocale: 'en' as const };
    const secondCalendar = { ...calendar, slug: 'untranslated', channel: null };
    get.mockImplementation((async (path: string, query?: Record<string, unknown>) => {
      if (path.includes('calendar-entries')) {
        return {
          data: [
            query?.['locale'] === 'en'
              ? { ...appointment, title: 'Demo appointment EN' }
              : appointment,
          ],
          meta: { pagination: { pageCount: 1 } },
        };
      }
      if (query?.['locale'] === 'en') {
        return {
          data: [{ slug: 'demo', name: 'Demo calendar EN' }],
          meta: { pagination: { pageCount: 1 } },
        };
      }
      return {
        data: [calendar, secondCalendar],
        meta: { pagination: { pageCount: 1 } },
      };
    }) as never);

    const selectedTranslated = await service.events(
      ['demo'],
      new Date('2026-11-16'),
      new Date('2026-11-17'),
      en,
    );
    expect(selectedTranslated.translationFallback).toBe(false);

    const selectedUntranslated = await service.events(
      ['untranslated'],
      new Date('2026-11-16'),
      new Date('2026-11-17'),
      en,
    );
    expect(selectedUntranslated.translationFallback).toBe(true);
  });

  it('loads English calendar-entry translations by slug without requiring a localized calendar relation', async () => {
    const { service, get } = fixture();
    const en = { requestedLocale: 'en' as const, resolvedLocale: 'en' as const };
    get.mockImplementation((async (path: string, query?: Record<string, unknown>) => {
      if (path.includes('calendar-entries')) {
        if (query?.['locale'] === 'en') {
          const filters = (query?.['filters'] ?? {}) as Record<string, unknown>;
          // Strapi 5 drops en entries when filtering by a de-only calendar relation.
          if ('calendar' in filters) {
            return { data: [], meta: { pagination: { pageCount: 1 } } };
          }
          return {
            data: [{ slug: appointment.slug, title: 'Demo appointment EN', links: [] }],
            meta: { pagination: { pageCount: 1 } },
          };
        }
        return { data: [appointment], meta: { pagination: { pageCount: 1 } } };
      }
      if (query?.['locale'] === 'en') {
        return {
          data: [{ slug: 'demo', name: 'Demo calendar EN' }],
          meta: { pagination: { pageCount: 1 } },
        };
      }
      return { data: [calendar], meta: { pagination: { pageCount: 1 } } };
    }) as never);

    const result = await service.events(
      ['demo'],
      new Date('2026-11-16'),
      new Date('2026-11-17'),
      en,
    );

    expect(result.events).toHaveLength(1);
    expect(result.events[0]!.title).toBe('Demo appointment EN');
    expect(result.translationFallback).toBe(false);
  });
});
