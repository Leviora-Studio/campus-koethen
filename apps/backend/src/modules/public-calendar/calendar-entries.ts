import { z } from 'zod';
import { safeHttpsUrl } from '../../common/validation/safe-url';
import { isAllowedAttachmentType, isAllowedMediaType, publicMediaUrl } from '../media/media.path';
import { allDayMarkers, campusDayStart, campusToday } from '../../common/time/campus-date';
import { computeEventKey } from './public-calendar.service';
import { PublicCalendarEventDto } from './public-calendar.types';

const zone = z
  .string()
  .max(80)
  .refine((value) => {
    try {
      new Intl.DateTimeFormat('en', { timeZone: value });
      return true;
    } catch {
      return false;
    }
  });
const link = z.object({
  label: z.string().min(1).max(160),
  url: z
    .string()
    .max(2048)
    .refine((value) => safeHttpsUrl(value) !== null),
});
const media = z.object({
  url: z.string(),
  name: z.string().nullish(),
  mime: z.string().nullish(),
});
export const editorialEntrySchema = z
  .object({
    slug: z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/),
    title: z.string().min(1).max(200),
    description: z.string().max(20000).nullish(),
    location: z.string().max(500).nullish(),
    start: z.string().datetime({ offset: true }),
    end: z.string().datetime({ offset: true }),
    timeZone: zone,
    allDay: z.boolean().default(false),
    image: media.nullish(),
    links: z.array(link).max(50).nullish(),
    attachments: z.array(media).max(50).nullish(),
  })
  .refine((v) => Date.parse(v.end) > Date.parse(v.start))
  .refine(
    (v) =>
      !v.allDay ||
      [v.start, v.end].every((date) => new Date(date).toISOString().endsWith('T00:00:00.000Z')),
  );

export function parseEditorialEntry(
  raw: unknown,
  calendarSlug: string,
  calendarId: string,
): PublicCalendarEventDto | null {
  const parsed = editorialEntrySchema.safeParse(raw);
  if (!parsed.success) return null;
  const v = parsed.data;
  return {
    id: computeEventKey(calendarSlug, `editorial:${v.slug}`),
    calendarSlug,
    calendarId,
    title: v.title,
    description: v.description ?? null,
    location: v.location ?? null,
    start: new Date(v.start).toISOString(),
    end: new Date(v.end).toISOString(),
    allDay: v.allDay,
    status: 'confirmed',
    source: 'editorial',
    timeZone: v.timeZone,
    imageUrl:
      v.image?.mime && !isAllowedMediaType(v.image.mime) ? null : publicMediaUrl(v.image?.url),
    links: v.links ?? [],
    attachments: (v.attachments ?? []).flatMap((file) => {
      const url = publicMediaUrl(file.url);
      return url && isAllowedAttachmentType(file.mime ?? null)
        ? [
            {
              url: url.replace('/media/uploads/', '/media/files/'),
              name: file.name ?? '',
              mimeType: file.mime ?? 'application/octet-stream',
            },
          ]
        : [];
    }),
  };
}

const DAY_MS = 86_400_000;

/**
 * The civil date an all-day boundary stands for, as a UTC-midnight marker.
 *
 * A UTC-midnight value already is such a marker (Google, editorial calendar
 * entries) and is kept. Any other instant is a Berlin time — an event post's
 * 00:00 arrives as 22:00Z/23:00Z the evening before, whose UTC date was a day
 * early — and is read as the Berlin day it falls on. An end inside its day
 * (23:59) includes that day; an end at a Berlin midnight is exclusive already.
 */
function civilBoundary(value: Date, end: boolean): Date {
  const marker = new Date(
    Date.UTC(value.getUTCFullYear(), value.getUTCMonth(), value.getUTCDate()),
  );
  if (marker.getTime() === value.getTime()) return value;
  const day = campusToday(value);
  const civil = new Date(`${day}T00:00:00.000Z`);
  if (!end || campusDayStart(day).getTime() === value.getTime()) return civil;
  return new Date(civil.getTime() + DAY_MS);
}

/** All-day dates are civil dates; a missing/zero end means one full day. */
export function calendarPeriod(start: string, end: string, allDay: boolean) {
  let from = new Date(start),
    to = new Date(end);
  if (allDay) {
    from = civilBoundary(from, false);
    to = civilBoundary(to, true);
    if (to <= from) to = new Date(from.getTime() + DAY_MS);
  }
  return { start: from.toISOString(), end: to.toISOString() };
}

/**
 * One entry per calendar and exact UTC period, whatever the titles say: the
 * event post wins, then the editorial calendar entry, then Google.
 */
export function mergeCalendarEntries(entries: PublicCalendarEventDto[]): PublicCalendarEventDto[] {
  const ranks = { post: 0, editorial: 1, google: 2 };
  const sorted = [...entries].sort(
    (a, b) => ranks[a.source ?? 'google'] - ranks[b.source ?? 'google'] || a.id.localeCompare(b.id),
  );
  const kept = new Map<string, PublicCalendarEventDto>();
  for (const e of sorted) {
    const period = calendarPeriod(e.start, e.end, e.allDay);
    const key = JSON.stringify([
      e.calendarSlug,
      Date.parse(period.start),
      Date.parse(period.end),
      e.allDay,
    ]);
    if (!kept.has(key)) kept.set(key, e);
  }
  return [...kept.values()].sort(
    (a, b) => a.start.localeCompare(b.start) || a.id.localeCompare(b.id),
  );
}

/** Whether an entry falls within [from, to]: a timed one by its instants, an all-day one by its civil days. */
export function overlapsCampusRange(
  entry: Pick<PublicCalendarEventDto, 'start' | 'end' | 'allDay'>,
  from: Date,
  to: Date,
): boolean {
  if (!entry.allDay) {
    const startMs = Date.parse(entry.start);
    const endMs = Date.parse(entry.end);
    return (
      startMs <= to.getTime() &&
      (endMs > from.getTime() || (startMs === endMs && startMs >= from.getTime()))
    );
  }
  const days = allDayMarkers(from, to);
  return (
    Date.parse(entry.start) < days.endExclusive.getTime() &&
    Date.parse(entry.end) > days.start.getTime()
  );
}
