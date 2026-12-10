import {
  calendarPeriod,
  mergeCalendarEntries,
  overlapsCampusRange,
  parseEditorialEntry,
} from './calendar-entries';

describe('editorial calendar entries', () => {
  const raw = {
    slug: 'demo-event',
    title: 'Demo event',
    start: '2026-11-16T10:00:00Z',
    end: '2026-11-16T11:00:00Z',
    timeZone: 'Europe/Berlin',
    allDay: false,
  };
  it('validates dates, IANA zones and safe links at the trust boundary', () => {
    expect(parseEditorialEntry(raw, 'demo', 'cal')?.timeZone).toBe('Europe/Berlin');
    expect(parseEditorialEntry({ ...raw, end: raw.start }, 'demo', 'cal')).toBeNull();
    expect(parseEditorialEntry({ ...raw, timeZone: 'invalid' }, 'demo', 'cal')).toBeNull();
    expect(
      parseEditorialEntry(
        { ...raw, links: [{ label: 'Demo', url: 'javascript:alert(1)' }] },
        'demo',
        'cal',
      ),
    ).toBeNull();
  });
  it('keeps one entry per calendar and full period, whatever the titles say', () => {
    const editorial = parseEditorialEntry(raw, 'demo', 'cal')!;
    const google = { ...editorial, id: 'google', source: 'google' as const, title: 'Google demo' };
    const post = { ...editorial, id: 'post', source: 'post' as const, title: 'Post demo' };
    expect(mergeCalendarEntries([google, editorial, post])).toEqual([post]);
    expect(mergeCalendarEntries([google, editorial])).toEqual([editorial]);
    expect(mergeCalendarEntries([google, { ...editorial, title: 'Other demo' }])).toEqual([
      { ...editorial, title: 'Other demo' },
    ]);
    expect(
      mergeCalendarEntries([google, { ...editorial, end: '2026-11-16T12:00:00.000Z' }]),
    ).toHaveLength(2);
    expect(mergeCalendarEntries([google, { ...editorial, calendarSlug: 'other' }])).toHaveLength(2);
  });
  it('deduplicates all-day civil dates with implicit one-day post endings', () => {
    const editorial = parseEditorialEntry(
      { ...raw, start: '2026-11-16T00:00:00Z', end: '2026-11-17T00:00:00Z', allDay: true },
      'demo',
      'cal',
    )!;
    const post = {
      ...editorial,
      id: 'post',
      source: 'post' as const,
      start: '2026-11-16T12:00:00Z',
      end: '2026-11-16T12:00:00Z',
    };
    expect(mergeCalendarEntries([editorial, post])).toEqual([post]);
  });
  describe('an all-day post entered as a Berlin time', () => {
    // Strapi stores the 00:00 the editors enter as 22:00Z (CEST) or 23:00Z
    // (CET) the evening before; its UTC date was a day early.
    it.each([
      ['CEST', '2026-06-30T22:00:00.000Z', '2026-07-01', '2026-07-02'],
      ['CET', '2026-11-30T23:00:00.000Z', '2026-12-01', '2026-12-02'],
    ])('lands on its own day (%s)', (_zone, start, day, next) => {
      expect(calendarPeriod(start, start, true)).toEqual({
        start: `${day}T00:00:00.000Z`,
        end: `${next}T00:00:00.000Z`,
      });
    });

    it('keeps the last day of an event ending 23:59', () => {
      expect(calendarPeriod('2026-06-30T22:00:00.000Z', '2026-07-02T21:59:00.000Z', true)).toEqual({
        start: '2026-07-01T00:00:00.000Z',
        end: '2026-07-03T00:00:00.000Z',
      });
    });

    it('reads an end at the next Berlin midnight as exclusive', () => {
      expect(calendarPeriod('2026-06-30T22:00:00.000Z', '2026-07-02T22:00:00.000Z', true)).toEqual({
        start: '2026-07-01T00:00:00.000Z',
        end: '2026-07-03T00:00:00.000Z',
      });
    });

    it('keeps a UTC-midnight date marker as it is', () => {
      expect(calendarPeriod('2026-11-16T00:00:00Z', '2026-11-17T00:00:00Z', true)).toEqual({
        start: '2026-11-16T00:00:00.000Z',
        end: '2026-11-17T00:00:00.000Z',
      });
    });

    it('matches its public-calendar twin', () => {
      const google = parseEditorialEntry(
        { ...raw, start: '2026-07-01T00:00:00Z', end: '2026-07-02T00:00:00Z', allDay: true },
        'demo',
        'cal',
      )!;
      const post = {
        ...google,
        id: 'post',
        source: 'post' as const,
        ...calendarPeriod('2026-06-30T22:00:00.000Z', '2026-06-30T22:00:00.000Z', true),
      };
      expect(mergeCalendarEntries([google, post])).toEqual([post]);
    });
  });
  it('maps media through the Campus API and never exposes Strapi internals', () => {
    const entry = parseEditorialEntry(
      {
        ...raw,
        documentId: 'internal',
        image: { url: '/uploads/demo.png' },
        attachments: [
          { url: '/uploads/demo.pdf', name: 'Demo PDF', mime: 'APPLICATION/PDF; charset=utf-8' },
        ],
      },
      'demo',
      'cal',
    )!;
    expect(entry.imageUrl).toBe('/v1/media/uploads/demo.png');
    expect(entry.attachments![0]!.url).toBe('/v1/media/files/demo.pdf');
    expect(entry.attachments![0]!.mimeType).toBe('application/pdf');
    expect(entry).not.toHaveProperty('documentId');
  });

  it('includes a zero-duration timed event starting exactly at the range start', () => {
    const from = new Date('2026-05-31T22:00:00.000Z'); // 2026-06-01 00:00 Berlin CEST
    const to = new Date('2026-06-30T21:59:59.999Z');
    expect(
      overlapsCampusRange(
        { start: from.toISOString(), end: from.toISOString(), allDay: false },
        from,
        to,
      ),
    ).toBe(true);
    // A positive-duration event ending exactly at `from` remains excluded.
    expect(
      overlapsCampusRange(
        {
          start: new Date(from.getTime() - 3_600_000).toISOString(),
          end: from.toISOString(),
          allDay: false,
        },
        from,
        to,
      ),
    ).toBe(false);
  });
});
