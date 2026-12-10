import { Script, createContext } from 'node:vm';

import ICAL from 'ical.js';

/**
 * RFC-5545 parsing + normalisation for public Google calendars.
 *
 * This is NOT a naive line splitter — it delegates the hard RFC-5545 work
 * (content-line folding, escaping, parameters, VTIMEZONE, RRULE/RDATE/EXDATE,
 * RECURRENCE-ID) to Mozilla's `ical.js` (the Thunderbird calendar engine,
 * MPL-2.0, zero runtime dependencies). `ical.js` never touches the network;
 * this module only ever receives the already-downloaded, size-bounded text.
 *
 * On top of ical.js this module:
 *  - expands recurrences ONLY inside the requested window, with hard caps
 *    that stop a "recurrence bomb" from exhausting CPU/memory: how many
 *    occurrences of one event may REACH the window, how many occurrences the
 *    iterator may yield for the whole feed while getting there, and how long
 *    the whole parse may take — the one cap that also ends a rule no date
 *    satisfies, which ical.js searches forever inside a single step,
 *  - normalises every occurrence to absolute instants, with correct all-day
 *    (VALUE=DATE, exclusive DTEND) and time-zone (VTIMEZONE / UTC / floating)
 *    semantics,
 *  - drops every privacy-sensitive property (ATTENDEE, ORGANIZER, CONTACT,
 *    ATTACH, conferencing, alarms, X-*) by simply never reading them,
 *  - keeps DESCRIPTION/LOCATION only when the calendar allows it, as plain text.
 */

export type IcsParseErrorKind =
  'invalidCalendar' | 'unsupportedTimeZone' | 'recurrenceLimitExceeded' | 'eventLimitExceeded';

export class IcsParseError extends Error {
  constructor(
    public readonly kind: IcsParseErrorKind,
    message: string,
  ) {
    super(message);
    this.name = 'IcsParseError';
  }
}

export type EventStatus = 'confirmed' | 'tentative' | 'cancelled';

export interface ParsedEvent {
  uid: string;
  /** ISO of the occurrence's RECURRENCE-ID slot, or null for a single event. */
  recurrenceId: string | null;
  sequence: number | null;
  title: string;
  description: string | null;
  location: string | null;
  /** Absolute instant. For all-day events, the UTC midnight of the local date. */
  start: Date;
  /** Absolute instant, EXCLUSIVE for all-day events. */
  end: Date;
  allDay: boolean;
  status: EventStatus;
  sourceUpdatedAt: Date | null;
  /** Stable identity of this occurrence WITHIN one calendar. */
  occurrenceKey: string;
}

/** The expanded window plus what the feed itself carried. */
export interface ParsedFeed {
  /** Occurrences inside the requested window. */
  events: ParsedEvent[];
  /**
   * Usable VEVENTs (those with a UID) in the whole feed, regardless of the
   * window. It tells an empty feed apart from one whose events merely lie
   * outside the window: only the first is suspect, the second is a calendar
   * that simply has nothing coming up.
   */
  sourceEventCount: number;
}

export interface ParseOptions {
  windowStart: Date;
  windowEnd: Date;
  fallbackTimeZone: string;
  includeDescription: boolean;
  includeLocation: boolean;
  maxEvents: number;
  maxOccurrences: number;
  /**
   * Cap on the occurrences of ONE event that actually reach the window.
   * Occurrences that end before `windowStart` are skipped, not charged — the
   * iterator has no choice but to start at DTSTART, so charging them would make
   * an ordinary long-running weekly series indistinguishable from a bomb.
   */
  maxOccurrencesPerEvent: number;
  /**
   * Cap on the TOTAL iterator steps across the whole feed, skipped ones
   * included. This is what bounds the CPU cost of fast-forwarding to the
   * window, and therefore what stops a high-frequency rule that starts long
   * before it.
   */
  maxScannedOccurrences: number;
  maxTextLength: number;
  /**
   * Wall-clock limit for parsing and expanding the whole feed. ical.js tests
   * candidate dates inside ONE iterator step until the rule's filters match;
   * for a rule no date satisfies (`FREQ=DAILY;BYMONTH=2;BYMONTHDAY=30`) that
   * step never ends, and none of the counts above is ever reached.
   */
  maxParseMilliseconds: number;
}

const dtfCache = new Map<string, Intl.DateTimeFormat>();

function getDateTimeFormat(tz: string): Intl.DateTimeFormat {
  let dtf = dtfCache.get(tz);
  if (!dtf) {
    dtf = new Intl.DateTimeFormat('en-US', {
      timeZone: tz,
      hour12: false,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });
    dtfCache.set(tz, dtf);
  }
  return dtf;
}

/** Removes control characters (keeping tab/newline), trims and truncates. */
/**
 * Longest UID an event may carry. RFC 7986 recommends at most 255 octets and
 * real feeds stay far below; the bound keeps the unique index over
 * `occurrenceKey` (UID plus recurrence slot) inside what PostgreSQL can index.
 */
const MAX_UID_LENGTH = 512;

/**
 * Whether a UID can serve as the stored identity of an event.
 *
 * The UID is a key, so it cannot be cleaned up the way a title is: cutting or
 * stripping it could make two different events share one. PostgreSQL refuses a
 * NUL byte in text and an oversized index entry, and either refusal fails the
 * write of the WHOLE calendar on every run. One such event is skipped instead,
 * exactly like one without a UID.
 */
function isStorableUid(uid: string): boolean {
  if (uid.length === 0 || uid.length > MAX_UID_LENGTH) return false;
  for (let index = 0; index < uid.length; index += 1) {
    const code = uid.charCodeAt(index);
    if (code < 0x20 || code === 0x7f) return false;
  }
  return true;
}

function sanitizeText(value: string | null | undefined, maxLength: number): string | null {
  if (value === null || value === undefined) return null;
  // eslint-disable-next-line no-control-regex
  const cleaned = value.replace(/[\x00-\x08\x0B-\x1F\x7F]/g, '');
  let cut = cleaned.slice(0, maxLength);
  // The limit counts UTF-16 code units and an emoji occupies two of them, so
  // the cut can land between the halves of one character. What is left is a
  // lone high surrogate: not valid text, stored by PostgreSQL as the
  // replacement character and escaped into the JSON response as a code unit no
  // client can render. Dropping the orphaned half is the only truncation that
  // yields a string.
  const last = cut.charCodeAt(cut.length - 1);
  if (cut.length > 0 && last >= 0xd800 && last <= 0xdbff) {
    cut = cut.slice(0, -1);
  }
  const trimmed = cut.trimEnd();
  return trimmed.length > 0 ? trimmed : null;
}

/** Milliseconds to add to a UTC instant to obtain the wall clock in `tz`. */
function tzOffsetMs(instant: Date, tz: string): number {
  const dtf = getDateTimeFormat(tz);
  const parts = dtf.formatToParts(instant);
  let year = 0;
  let month = 0;
  let day = 0;
  let hour = 0;
  let minute = 0;
  let second = 0;
  for (const part of parts) {
    switch (part.type) {
      case 'year':
        year = Number(part.value);
        break;
      case 'month':
        month = Number(part.value);
        break;
      case 'day':
        day = Number(part.value);
        break;
      case 'hour':
        hour = Number(part.value);
        break;
      case 'minute':
        minute = Number(part.value);
        break;
      case 'second':
        second = Number(part.value);
        break;
    }
  }
  if (hour === 24) hour = 0;
  const asUtc = Date.UTC(year, month - 1, day, hour, minute, second);
  return asUtc - instant.getTime();
}

const DAY_MS = 86_400_000;

/**
 * Interprets a wall-clock time in `tz` as an absolute instant (DST-correct).
 *
 * A single offset lookup at "the wall clock read as UTC" is wrong whenever the
 * zone changes its offset between that reading and the real instant — in
 * Europe/Berlin 01:00–01:59 local on both change days. Instead the offsets in
 * force a day before and a day after are both tried, and an offset only counts
 * if the instant it yields really carries it. Per RFC 5545 §3.3.5 a wall clock
 * that occurs twice means the FIRST occurrence, and one inside a gap is read
 * with the offset from before the gap.
 */
function zonedWallClockToUtc(
  y: number,
  month1: number,
  d: number,
  h: number,
  mi: number,
  s: number,
  tz: string,
): Date {
  const wall = Date.UTC(y, month1 - 1, d, h, mi, s);
  const before = tzOffsetMs(new Date(wall - DAY_MS), tz);
  const after = tzOffsetMs(new Date(wall + DAY_MS), tz);
  // No change around this day: the one offset is the answer.
  if (before === after) return new Date(wall - before);

  let earliest: number | null = null;
  for (const offset of [before, after]) {
    const instant = wall - offset;
    if (tzOffsetMs(new Date(instant), tz) === offset) {
      earliest = earliest === null ? instant : Math.min(earliest, instant);
    }
  }
  // Neither offset fits: the wall clock falls into the gap.
  return new Date(earliest ?? wall - before);
}

interface AbsoluteTime {
  date: Date;
  allDay: boolean;
}

function toAbsolute(time: ICAL.Time, fallbackTimeZone: string): AbsoluteTime {
  if (!(time instanceof ICAL.Time)) {
    throw new IcsParseError('invalidCalendar', 'An event carries a non-date time value.');
  }
  let resolved: AbsoluteTime;
  if (time.isDate) {
    // VALUE=DATE is a local calendar date, never a UTC instant. Represent it as
    // the UTC midnight of that date so no device/UTC-midnight shift is possible.
    resolved = { date: new Date(Date.UTC(time.year, time.month - 1, time.day)), allDay: true };
  } else {
    const zoneId: string | undefined = time.zone?.tzid;
    if (zoneId && zoneId !== 'floating') {
      // UTC or a registered VTIMEZONE: ical.js applies the offset for us.
      resolved = { date: time.toJSDate(), allDay: false };
    } else {
      // Floating date-time: interpret the wall clock in the configured fallback.
      resolved = {
        date: zonedWallClockToUtc(
          time.year,
          time.month,
          time.day,
          time.hour,
          time.minute,
          time.second,
          fallbackTimeZone,
        ),
        allDay: false,
      };
    }
  }
  if (!Number.isFinite(resolved.date.getTime())) {
    throw new IcsParseError('invalidCalendar', 'An event carries an invalid date-time value.');
  }
  return resolved;
}

function resolveEventEnd(
  startTime: ICAL.Time,
  endTime: ICAL.Time,
  abs: AbsoluteTime,
  event: ICAL.Event,
  fallbackTimeZone: string,
): AbsoluteTime | null {
  const absEnd = toAbsolute(endTime, fallbackTimeZone);
  if (absEnd.date.getTime() >= abs.date.getTime()) {
    return absEnd;
  }
  const sameZone =
    !startTime.isDate &&
    !endTime.isDate &&
    (startTime.zone?.tzid ?? 'floating') === (endTime.zone?.tzid ?? 'floating');
  if (!sameZone || endTime.compare(startTime) < 0) {
    return null;
  }
  // Same zone with `endTime >= startTime` in wall-clock order, yet `absEnd < abs`
  // in UTC: `startTime` sat inside a spring-forward DST gap (shifted forward per
  // RFC 5545 §3.3.5) and `endTime` sits just past it.
  if (!event.component.hasProperty('dtend') && event.component.hasProperty('duration')) {
    const durationMs = Math.max(0, event.duration.toSeconds() * 1000);
    return { date: new Date(abs.date.getTime() + durationMs), allDay: absEnd.allDay };
  }
  return { date: new Date(abs.date.getTime()), allDay: absEnd.allDay };
}

function normalizeStatus(raw: unknown): EventStatus {
  const value = typeof raw === 'string' ? raw.toUpperCase() : '';
  if (value === 'CANCELLED') return 'cancelled';
  if (value === 'TENTATIVE') return 'tentative';
  return 'confirmed';
}

/**
 * Every property that may carry a `TZID`, and therefore every property whose
 * zone the feed has to have defined.
 *
 * `DTSTART`/`DTEND` decide when an event is. The other three decide WHICH
 * occurrence of a series a line is about, and that is the part a missing zone
 * breaks silently: ical.js reads the value in another zone, the exception no
 * longer lands on its slot, and the occurrence is published with the master's
 * time and status. A cancelled or moved single date then still shows up as an
 * ordinary event — a false statement about a campus event rather than a
 * visible failure.
 *
 * `EXDATE` and `RDATE` may appear more than once in one VEVENT, so every
 * occurrence of the property is checked, not just the first.
 */
const TZID_BEARING_PROPERTIES = ['dtstart', 'dtend', 'recurrence-id', 'exdate', 'rdate'] as const;

function assertTimeZonesResolvable(vevent: ICAL.Component): void {
  for (const name of TZID_BEARING_PROPERTIES) {
    for (const prop of vevent.getAllProperties(name)) {
      const tzid = prop.getParameter('tzid');
      if (typeof tzid === 'string' && tzid !== 'UTC' && !ICAL.TimezoneService.has(tzid)) {
        throw new IcsParseError(
          'unsupportedTimeZone',
          'A referenced time zone is not defined by the feed.',
        );
      }
    }
  }
}

function assertDatePropertiesValid(vevent: ICAL.Component): void {
  const dtend = vevent.getFirstProperty('dtend');
  if (dtend && !(dtend.getFirstValue() instanceof ICAL.Time)) {
    throw new IcsParseError('invalidCalendar', 'An event carries a malformed DTEND.');
  }
  const duration = vevent.getFirstProperty('duration');
  if (duration && !(duration.getFirstValue() instanceof ICAL.Duration)) {
    throw new IcsParseError('invalidCalendar', 'An event carries a malformed DURATION.');
  }
  const recurrenceId = vevent.getFirstProperty('recurrence-id');
  if (recurrenceId && !(recurrenceId.getFirstValue() instanceof ICAL.Time)) {
    throw new IcsParseError('invalidCalendar', 'An event carries a malformed RECURRENCE-ID.');
  }
  for (const name of ['exdate', 'rdate'] as const) {
    for (const prop of vevent.getAllProperties(name)) {
      for (const value of prop.getValues()) {
        if (!(value instanceof ICAL.Time)) {
          throw new IcsParseError(
            'invalidCalendar',
            `An event carries a malformed ${name.toUpperCase()}.`,
          );
        }
      }
    }
  }
}

export function parseIcs(raw: string, options: ParseOptions): ParsedEvent[] {
  return parseIcsFeed(raw, options).events;
}

/**
 * Calls the `parse` of the context it runs in. Run with a timeout, V8 stops
 * the parse wherever it is — also inside a loop of ical.js, which no count of
 * ours reaches — and the worker's event loop carries on.
 */
const BOUNDED_PARSE = new Script('parse()');

export function parseIcsFeed(raw: string, options: ParseOptions): ParsedFeed {
  const context = createContext({ parse: () => parseWithinLimits(raw, options) });
  let parsed: unknown;
  try {
    parsed = BOUNDED_PARSE.runInContext(context, { timeout: options.maxParseMilliseconds });
  } catch (error) {
    if (isScriptTimeout(error)) {
      throw new IcsParseError(
        'recurrenceLimitExceeded',
        'Parsing and expanding this feed passed its time limit.',
      );
    }
    if (error instanceof IcsParseError) {
      throw error;
    }
    throw new IcsParseError('invalidCalendar', 'The iCalendar feed contains malformed event data.');
  }
  return parsed as ParsedFeed;
}

function isScriptTimeout(error: unknown): boolean {
  return (
    typeof error === 'object' &&
    error !== null &&
    'code' in error &&
    error.code === 'ERR_SCRIPT_EXECUTION_TIMEOUT'
  );
}

function parseWithinLimits(raw: string, options: ParseOptions): ParsedFeed {
  // Validate the fallback zone up front; an invalid one is a config error.
  try {
    getDateTimeFormat(options.fallbackTimeZone);
  } catch {
    throw new IcsParseError('unsupportedTimeZone', 'The fallback time zone is invalid.');
  }

  let root: ICAL.Component;
  try {
    // ical.js `parse` is typed as `any`; the jCal result is fed straight into
    // Component, which is the intended, documented usage.
    // eslint-disable-next-line @typescript-eslint/no-unsafe-assignment
    const jcal = ICAL.parse(raw);
    // eslint-disable-next-line @typescript-eslint/no-unsafe-argument
    root = new ICAL.Component(jcal);
  } catch {
    throw new IcsParseError('invalidCalendar', 'The body is not a valid iCalendar object.');
  }
  if (root.name !== 'vcalendar') {
    throw new IcsParseError('invalidCalendar', 'The body is not a VCALENDAR.');
  }

  // Register the feed's own VTIMEZONEs in an isolated, per-call registry so one
  // calendar's zones can never bleed into another's.
  ICAL.TimezoneService.reset();
  for (const vtz of root.getAllSubcomponents('vtimezone')) {
    try {
      ICAL.TimezoneService.register(vtz);
    } catch {
      // A malformed VTIMEZONE is ignored; a referencing event is caught below.
    }
  }

  const vevents = root.getAllSubcomponents('vevent');
  if (vevents.length > options.maxEvents) {
    throw new IcsParseError('eventLimitExceeded', 'The feed contains too many events.');
  }

  // Group by UID: the component without a RECURRENCE-ID is the master; the rest
  // are overrides of individual occurrences.
  const masters = new Map<string, ICAL.Component>();
  const overrides = new Map<string, ICAL.Component[]>();
  const orphanOverrides: ICAL.Component[] = [];
  let sourceEventCount = 0;

  for (const vevent of vevents) {
    const uid = vevent.getFirstPropertyValue('uid');
    if (typeof uid !== 'string' || !isStorableUid(uid)) continue;
    // RFC 5545 requires DTSTART in a published VEVENT. Without it there is no
    // occurrence to place, and ical.js hands back `null` as the start — one
    // such component must not fail, and thereby freeze, the whole calendar.
    if (!(vevent.getFirstPropertyValue('dtstart') instanceof ICAL.Time)) continue;
    sourceEventCount += 1;
    assertDatePropertiesValid(vevent);
    assertTimeZonesResolvable(vevent);
    if (vevent.getFirstProperty('recurrence-id')) {
      const list = overrides.get(uid) ?? [];
      list.push(vevent);
      overrides.set(uid, list);
    } else {
      masters.set(uid, vevent);
    }
  }
  for (const [uid, list] of overrides) {
    if (!masters.has(uid)) orphanOverrides.push(...list);
  }

  const windowStart = options.windowStart.getTime();
  const windowEnd = options.windowEnd.getTime();
  const result: ParsedEvent[] = [];
  /** Position of each occurrence key in [result]. */
  const indexByKey = new Map<string, number>();
  /** Iterator steps across the whole feed, including those skipped before the window. */
  let scanned = 0;

  /**
   * Appends one occurrence, given its already-resolved absolute bounds.
   *
   * The bounds are passed IN rather than derived here because the recurrence
   * loop below has to resolve them anyway to decide whether an occurrence
   * reaches the window at all. Deriving them a second time meant four
   * conversions per delivered occurrence where two suffice — and for a floating
   * (zone-less) time each conversion goes through
   * `Intl.DateTimeFormat.formatToParts()`, the expensive path, up to
   * `maxOccurrences` times per feed.
   */
  /**
   * Everything an occurrence inherits unchanged from its source component.
   *
   * `sourceUpdatedAt` is held as epoch milliseconds rather than as a `Date`: a
   * cached `Date` would be one mutable object shared by every occurrence of the
   * same series.
   */
  interface ComponentText {
    uid: string;
    title: string;
    description: string | null;
    location: string | null;
    sequence: number | null;
    status: EventStatus;
    sourceUpdatedAtMs: number | null;
  }

  /**
   * Per-component derivation, resolved once per `parseIcs()` call.
   *
   * Title, description, location, SEQUENCE, STATUS and LAST-MODIFIED are
   * properties of the VEVENT, not of the individual occurrence: a series
   * without an override hands `emit()` the very same component for every one of
   * its occurrences. Deriving them there meant running the sanitiser over the
   * same description — up to `maxTextLength` characters — and scanning the
   * component's property list again for every occurrence of a series that can
   * span a 430-day window.
   *
   * An override IS its own component (`details.item` is the exception's event
   * when one exists), so a moved, renamed or cancelled single occurrence keeps
   * its own entry and its own text.
   *
   * The map lives and dies with this call, so nothing is ever carried between
   * two feeds.
   */
  const componentTexts = new Map<ICAL.Component, ComponentText>();

  const textsFor = (event: ICAL.Event): ComponentText => {
    const comp = event.component;
    const cached = componentTexts.get(comp);
    if (cached !== undefined) {
      return cached;
    }

    const sequenceRaw = comp.getFirstPropertyValue('sequence');
    const lastModified = comp.getFirstPropertyValue('last-modified');
    const derived: ComponentText = {
      uid: String(event.uid),
      title: sanitizeText(stringOrNull(event.summary), options.maxTextLength) ?? '',
      description: options.includeDescription
        ? sanitizeText(stringOrNull(event.description), options.maxTextLength)
        : null,
      location: options.includeLocation
        ? sanitizeText(stringOrNull(event.location), options.maxTextLength)
        : null,
      sequence:
        typeof sequenceRaw === 'number' &&
        Number.isInteger(sequenceRaw) &&
        sequenceRaw >= 0 &&
        sequenceRaw <= 2_147_483_647
          ? sequenceRaw
          : null,
      status: normalizeStatus(comp.getFirstPropertyValue('status')),
      sourceUpdatedAtMs:
        lastModified instanceof ICAL.Time ? lastModified.toJSDate().getTime() : null,
    };
    componentTexts.set(comp, derived);
    return derived;
  };

  const emit = (
    event: ICAL.Event,
    abs: AbsoluteTime,
    absEnd: AbsoluteTime,
    recurrenceId: ICAL.Time | null,
  ): void => {
    if (absEnd.date.getTime() < abs.date.getTime()) return;
    if (absEnd.date.getTime() <= windowStart || abs.date.getTime() >= windowEnd) return;

    const texts = textsFor(event);
    const uid = texts.uid;
    const recurrenceIso = recurrenceId
      ? toAbsolute(recurrenceId, options.fallbackTimeZone).date.toISOString()
      : null;

    const occurrenceKey = recurrenceIso ? `${uid}::${recurrenceIso}` : uid;
    const occurrence: ParsedEvent = {
      uid,
      recurrenceId: recurrenceIso,
      sequence: texts.sequence,
      title: texts.title,
      description: texts.description,
      location: texts.location,
      start: abs.date,
      end: absEnd.date,
      allDay: abs.allDay,
      status: texts.status,
      sourceUpdatedAt: texts.sourceUpdatedAtMs === null ? null : new Date(texts.sourceUpdatedAtMs),
      occurrenceKey,
    };

    // The store keeps the key unique per calendar, inside one transaction per
    // sync: a repeated key would fail every sync until the feed changed. An
    // RDATE on a slot of the RRULE hands the slot over twice, and two overrides
    // without a master can name the same one. The later one wins, as ical.js
    // decides for overrides of a master.
    const earlier = indexByKey.get(occurrenceKey);
    if (earlier !== undefined) {
      result[earlier] = occurrence;
      return;
    }
    indexByKey.set(occurrenceKey, result.length);
    result.push(occurrence);

    if (result.length > options.maxOccurrences) {
      throw new IcsParseError('recurrenceLimitExceeded', 'Too many expanded occurrences in total.');
    }
  };

  for (const [uid, masterComp] of masters) {
    // The overrides are handed over explicitly. Without the option ical.js
    // relates EVERY RECURRENCE-ID component of the calendar to this master,
    // whatever its UID, so two series sharing a slot time would both pick up
    // the one override — a foreign move or cancellation, under a duplicate
    // occurrence key.
    const event = new ICAL.Event(masterComp, { exceptions: overrides.get(uid) ?? [] });

    if (!event.isRecurring()) {
      const abs = toAbsolute(event.startDate, options.fallbackTimeZone);
      const absEnd = resolveEventEnd(
        event.startDate,
        event.endDate,
        abs,
        event,
        options.fallbackTimeZone,
      );
      if (absEnd !== null) {
        emit(event, abs, absEnd, null);
      }
      continue;
    }

    // The iterator ALWAYS starts at DTSTART; it cannot be seeked, because the
    // rule is anchored there (INTERVAL, BYDAY and friends are relative to it).
    // A series that began years ago therefore has to be walked up to the
    // window, and those steps must not count against the per-event budget.
    const iterator = event.iterator();
    let relevant = 0;
    const countRelevant = (): void => {
      relevant += 1;
      if (relevant > options.maxOccurrencesPerEvent) {
        throw new IcsParseError(
          'recurrenceLimitExceeded',
          'A recurrence rule expanded past the per-event limit.',
        );
      }
    };
    // RFC 5545 §3.8.5.2: DTSTART is always part of the recurrence set unless
    // excluded by EXDATE. ical.js's iterator omits DTSTART for RDATE-only
    // events (no RRULE), so handle DTSTART explicitly before walking RDATEs.
    let handledRdateOnlyStartSlot: number | null = null;
    if (!masterComp.getFirstProperty('rrule') && masterComp.getFirstProperty('rdate')) {
      const excluded = new Set<number>();
      for (const prop of masterComp.getAllProperties('exdate')) {
        for (const value of prop.getValues()) {
          if (value instanceof ICAL.Time) {
            excluded.add(toAbsolute(value, options.fallbackTimeZone).date.getTime());
          }
        }
      }
      const dtStartSlot = toAbsolute(event.startDate, options.fallbackTimeZone).date.getTime();
      if (!excluded.has(dtStartSlot) && dtStartSlot < windowEnd) {
        handledRdateOnlyStartSlot = dtStartSlot;
        const details = event.getOccurrenceDetails(event.startDate);
        const abs = toAbsolute(details.startDate, options.fallbackTimeZone);
        if (abs.date.getTime() < windowEnd) {
          const absEnd = resolveEventEnd(
            details.startDate,
            details.endDate,
            abs,
            details.item,
            options.fallbackTimeZone,
          );
          if (absEnd !== null && absEnd.date.getTime() > windowStart) {
            countRelevant();
            emit(details.item, abs, absEnd, details.recurrenceId);
          }
        }
      }
    }

    let next: ICAL.Time | null;
    while ((next = iterator.next())) {
      scanned += 1;
      if (scanned > options.maxScannedOccurrences) {
        throw new IcsParseError(
          'recurrenceLimitExceeded',
          'Expanding the recurrences of this feed passed the total scan limit.',
        );
      }
      const details = event.getOccurrenceDetails(next);
      const abs = toAbsolute(details.startDate, options.fallbackTimeZone);
      // The iteration is monotonic in the ORIGINAL slot, not in the start an
      // override may have moved it to. Only the slot may end the walk; a
      // single occurrence moved past the window must not take every later
      // regular one with it. A regular occurrence starts on its slot, so the
      // conversion is only repeated for a moved one.
      const slot =
        details.startDate === next
          ? abs.date.getTime()
          : toAbsolute(next, options.fallbackTimeZone).date.getTime();
      if (slot >= windowEnd) break;
      if (handledRdateOnlyStartSlot !== null && slot === handledRdateOnlyStartSlot) continue;
      if (abs.date.getTime() >= windowEnd) continue; // moved past the window
      const absEnd = resolveEventEnd(
        details.startDate,
        details.endDate,
        abs,
        details.item,
        options.fallbackTimeZone,
      );
      if (absEnd === null || absEnd.date.getTime() <= windowStart) continue; // inverted or entirely before the window
      countRelevant();
      // `details.item` is the override for this slot when one exists (moved or
      // cancelled), otherwise the master — so title/status reflect the override.
      emit(details.item, abs, absEnd, details.recurrenceId);
    }

    // The walk above stops at the first slot past the window, so an override
    // whose slot lies there but which was moved INTO the window is never
    // reached. Those are checked against the window on their own. Overrides
    // with an earlier slot were already handled by the walk.
    for (const override of Object.values(event.exceptions)) {
      const slotTime = override.recurrenceId;
      if (toAbsolute(slotTime, options.fallbackTimeZone).date.getTime() < windowEnd) continue;
      const abs = toAbsolute(override.startDate, options.fallbackTimeZone);
      const absEnd = resolveEventEnd(
        override.startDate,
        override.endDate,
        abs,
        override,
        options.fallbackTimeZone,
      );
      if (
        absEnd === null ||
        abs.date.getTime() >= windowEnd ||
        absEnd.date.getTime() <= windowStart
      ) {
        continue;
      }
      countRelevant();
      emit(override, abs, absEnd, slotTime);
    }
  }

  // Overrides whose master is not in the feed: emit them as standalone events.
  for (const override of orphanOverrides) {
    const event = new ICAL.Event(override);
    const abs = toAbsolute(event.startDate, options.fallbackTimeZone);
    const absEnd = resolveEventEnd(
      event.startDate,
      event.endDate,
      abs,
      event,
      options.fallbackTimeZone,
    );
    if (absEnd === null) continue;
    emit(event, abs, absEnd, event.recurrenceId ?? null);
  }

  return { events: result, sourceEventCount };
}

function stringOrNull(value: unknown): string | null {
  return typeof value === 'string' ? value : null;
}
