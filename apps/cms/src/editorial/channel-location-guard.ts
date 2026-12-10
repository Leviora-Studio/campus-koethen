// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import type { Core } from '@strapi/strapi';
import { errors } from '@strapi/utils';

import {
  CHANNEL_UID,
  GuardContext,
  LOCATION_UID,
  PUBLIC_CALENDAR_UID,
  extractStrapiRelationRef,
  toRelationItems,
} from './post-guard';

type LinkedUid = typeof CHANNEL_UID | typeof PUBLIC_CALENDAR_UID;

/** A location as the guard names it in its messages. */
export interface LocationRef {
  documentId: string;
  name: string | null;
}

/** One side of a channel ↔ calendar pair. */
export interface PairSide {
  documentId: string;
  rowId?: number;
  name: string | null;
  location: LocationRef | null;
}

/** A channel or calendar together with the calendar or channel it is linked to. */
export interface LinkedState extends PairSide {
  locale?: string;
  partner: PairSide | null;
}

/**
 * Reads the draft state, which is what editors change and what a later
 * publication copies. A reference is whatever a relation payload named: a
 * `documentId`, or a numeric row id.
 */
export interface ChannelLocationLookup {
  transaction?<T>(work: () => Promise<T>): Promise<T>;
  state(uid: LinkedUid, ref: string | number, locale?: string): Promise<LinkedState | null>;
  states?(uid: LinkedUid, ref: string | number, locale?: string | string[]): Promise<LinkedState[]>;
  publishedState?(
    uid: LinkedUid,
    ref: string | number,
    locale?: string,
  ): Promise<LinkedState | null>;
  publishedStates?(
    uid: LinkedUid,
    ref: string | number,
    locale?: string | string[],
  ): Promise<LinkedState[]>;
  location(ref: string | number): Promise<LocationRef | null>;
}

interface RelationTarget {
  ref: string | number;
  locale?: string;
  invalidLocale?: boolean;
  status?: 'draft' | 'published';
}

/** What a write does to a to-one relation. */
type RelationChange =
  | { kind: 'unchanged' }
  | { kind: 'cleared' }
  | { kind: 'disconnect'; targets: RelationTarget[] }
  | { kind: 'set'; targets: RelationTarget[] };

const UNCHANGED: RelationChange = { kind: 'unchanged' };
const CLEARED: RelationChange = { kind: 'cleared' };

/**
 * A channel and its public calendar belong to the same location.
 *
 *  - Linking a calendar to a channel needs both to name the same location
 *    already (or in the same write). Missing or different locations refuse
 *    the link with a message that says what to set first.
 *  - A linked channel or calendar cannot move to a location other than the one
 *    its partner names. A partner without location does not block: that is how
 *    pairs from before locations existed get theirs, one side after the other.
 *  - The same applies when channels or calendars are assigned from the
 *    location's own edit view.
 *
 * Removing a location, unlinking, and every write that touches neither the
 * location nor the link pass unchanged, so pairs without location stay
 * editable until an editor assigns one.
 */
export function createChannelLocationGuard(lookup: ChannelLocationLookup) {
  return async function channelLocationGuard<T>(
    context: GuardContext,
    next: () => Promise<T>,
  ): Promise<T> {
    const isLinkedUid = context.uid === CHANNEL_UID || context.uid === PUBLIC_CALENDAR_UID;
    const data = context.params.data;
    const record =
      data && typeof data === 'object' && !Array.isArray(data)
        ? (data as Record<string, unknown>)
        : null;

    const isWrite =
      (isLinkedUid || context.uid === LOCATION_UID) &&
      (context.action === 'create' || context.action === 'update') &&
      record !== null;
    const isClone =
      (isLinkedUid || (context.uid === LOCATION_UID && record !== null)) &&
      context.action === 'clone';
    const isLifecycle =
      isLinkedUid && (context.action === 'publish' || context.action === 'discardDraft');

    if (!isWrite && !isClone && !isLifecycle) return next();

    const run = async () => {
      if (isWrite) {
        if (context.uid === LOCATION_UID) {
          await checkLocationWrite(lookup, context.params.documentId ?? null, record);
        } else {
          await checkLinkedWrite(
            lookup,
            context.uid as LinkedUid,
            context.params.documentId,
            record,
            context.params.locale,
            context.params.status,
          );
        }
      } else if (isClone) {
        if (context.uid === LOCATION_UID && record !== null) {
          // On Location clone, Strapi's clone-relations.js only bypasses
          // Lodash _.merge for omitted fields, primitives/null, or explicit
          // { set/connect/disconnect } relation operation wrappers. A bare
          // array or non-wrapper object merges with the source Location's
          // channels/calendars and can silently detach linked pairs.
          for (const field of ['channels', 'calendars'] as const) {
            const value = record[field];
            if (
              value !== undefined &&
              value !== null &&
              typeof value === 'object' &&
              !isLocationRelationOpWrapper(value)
            ) {
              throw new errors.ValidationError(
                `Ungültige Relationsangabe für „${field}“ beim Duplizieren eines Standorts.`,
              );
            }
          }
          // Cloning a Location creates a brand-new documentId, so self is null.
          await checkLocationWrite(lookup, null, record);
        } else {
          await checkLinkedWrite(
            lookup,
            context.uid as LinkedUid,
            context.params.documentId,
            record ?? {},
            context.params.locale,
            context.params.status,
            true,
          );
        }
      } else if (isLifecycle && context.params.documentId) {
        await checkLinkedLifecycle(
          lookup,
          context.uid as LinkedUid,
          context.params.documentId,
          context.action as 'publish' | 'discardDraft',
          context.params.locale,
        );
      }
      return next();
    };
    return lookup.transaction ? lookup.transaction(run) : run();
  };
}

async function readLocaleStates(
  lookup: ChannelLocationLookup,
  uid: LinkedUid,
  ref: string | number,
  locale: string | string[] | undefined,
  published: boolean,
): Promise<LinkedState[]> {
  if (locale === '*' || Array.isArray(locale)) {
    const multi = published ? lookup.publishedStates : lookup.states;
    if (multi) return multi(uid, ref, locale);
    const single = published ? lookup.publishedState : lookup.state;
    if (!single) return [];
    if (Array.isArray(locale)) {
      const results = await Promise.all(locale.map((loc) => single(uid, ref, loc)));
      return results.filter((item): item is LinkedState => item !== null);
    }
    const one = await single(uid, ref);
    return one ? [one] : [];
  }
  const single = published ? lookup.publishedState : lookup.state;
  if (single) {
    const one = await single(uid, ref, locale);
    return one ? [one] : [];
  }
  const multi = published ? lookup.publishedStates : lookup.states;
  if (multi) {
    const rows = await multi(uid, ref, locale);
    return locale ? rows.filter((row) => !row.locale || row.locale === locale) : rows;
  }
  return [];
}

async function checkLinkedLifecycle(
  lookup: ChannelLocationLookup,
  uid: LinkedUid,
  documentId: string,
  action: 'publish' | 'discardDraft',
  locale?: string | string[],
): Promise<void> {
  const partnerUid: LinkedUid = uid === CHANNEL_UID ? PUBLIC_CALENDAR_UID : CHANNEL_UID;
  const assertSame = (selfSide: PairSide, partnerSide: PairSide | null): void => {
    if (
      !partnerSide?.location ||
      !selfSide.location ||
      selfSide.location.documentId === partnerSide.location.documentId
    ) {
      return;
    }
    const [channel, calendar] =
      uid === CHANNEL_UID ? [selfSide, partnerSide] : [partnerSide, selfSide];
    throw differentLocations(channel, calendar, true);
  };

  if (action === 'publish') {
    const drafts = await readLocaleStates(lookup, uid, documentId, locale, false);
    for (const draft of drafts) {
      if (!draft.partner) continue;
      assertSame(draft, draft.partner);
      if (lookup.publishedState) {
        const publishedPartner = await lookup.publishedState(
          partnerUid,
          draft.partner.documentId,
          draft.locale ?? (typeof locale === 'string' && locale !== '*' ? locale : undefined),
        );
        assertSame(draft, publishedPartner);
      }
    }
    return;
  }

  // discardDraft restores the published version back into draft: refuse if its
  // location conflicts with the partner's current draft location.
  if (!lookup.publishedState && !lookup.publishedStates) return;
  const publishedRows = await readLocaleStates(lookup, uid, documentId, locale, true);
  for (const published of publishedRows) {
    if (!published.partner) continue;
    const partnerDraft = await lookup.state(
      partnerUid,
      published.partner.documentId,
      published.locale ?? (typeof locale === 'string' && locale !== '*' ? locale : undefined),
    );
    assertSame(published, partnerDraft);
  }
}

function parseNumericId(ref: string | number): number | null {
  const numericId =
    typeof ref === 'number'
      ? ref
      : typeof ref === 'string' && /^\d+$/.test(ref)
        ? Number(ref)
        : null;
  return numericId !== null && Number.isSafeInteger(numericId) ? numericId : null;
}

async function matchesLocationDisconnect(
  targets: RelationTarget[],
  targetDocumentId: string | undefined,
  lookup: ChannelLocationLookup,
): Promise<boolean> {
  if (!targetDocumentId) return false;
  for (const target of targets) {
    if (target.ref === targetDocumentId) return true;
    const location = await lookup.location(target.ref);
    if (location?.documentId === targetDocumentId) return true;
  }
  return false;
}

function matchesPartnerDisconnect(
  targets: RelationTarget[],
  partner: PairSide | null | undefined,
): boolean {
  if (!partner) return false;
  for (const target of targets) {
    const numericId = parseNumericId(target.ref);
    if (numericId !== null) {
      // Numeric row ids in Strapi 5 operate directly on that exact DB row id,
      // never via documentId -> (locale, status) expansion.
      if (partner.rowId !== undefined && partner.rowId === numericId) return true;
      continue;
    }
    // Both channel and public-calendar have DP + i18n enabled, so Strapi ignores
    // relation.locale and relation.status and resolves documentId against the
    // source row's own (locale, draft).
    if (target.ref === partner.documentId) return true;
  }
  return false;
}

async function checkLinkedWrite(
  lookup: ChannelLocationLookup,
  uid: LinkedUid,
  documentId: string | undefined,
  record: Record<string, unknown>,
  locale?: string | string[],
  status?: string,
  isClone = false,
): Promise<void> {
  const isPublishing = status === 'published';
  const partnerUid: LinkedUid = uid === CHANNEL_UID ? PUBLIC_CALENDAR_UID : CHANNEL_UID;
  const locationChange = relationChange(record['location'], isClone);
  const partnerChange = relationChange(
    record[uid === CHANNEL_UID ? 'publicCalendar' : 'channel'],
    isClone,
  );
  if (!isPublishing && locationChange.kind === 'unchanged' && partnerChange.kind === 'unchanged') {
    return;
  }

  const currents: Array<LinkedState | null> = documentId
    ? await readLocaleStates(lookup, uid, documentId, locale, false)
    : [null];
  const targets = currents.length ? currents : [null];
  const fallbackLocale = typeof locale === 'string' && locale !== '*' ? locale : undefined;

  for (const current of targets) {
    const rowLocale = current?.locale ?? fallbackLocale;
    let candidateLocations: Array<LocationRef | null>;
    if (locationChange.kind === 'unchanged') {
      candidateLocations = [current?.location ?? null];
    } else if (locationChange.kind === 'cleared') {
      candidateLocations = [null];
    } else if (locationChange.kind === 'disconnect') {
      const disconnected = await matchesLocationDisconnect(
        locationChange.targets,
        current?.location?.documentId,
        lookup,
      );
      candidateLocations = [disconnected ? null : (current?.location ?? null)];
    } else {
      candidateLocations = await Promise.all(
        locationChange.targets.map((target) => lookup.location(target.ref)),
      );
    }

    let candidatePartners: Array<{ side: PairSide | null; newLink: boolean; locale?: string }>;
    if (partnerChange.kind === 'unchanged') {
      candidatePartners = [{ side: current?.partner ?? null, newLink: false, locale: rowLocale }];
    } else if (partnerChange.kind === 'cleared') {
      candidatePartners = [{ side: null, newLink: false, locale: rowLocale }];
    } else if (partnerChange.kind === 'disconnect') {
      const disconnected = matchesPartnerDisconnect(partnerChange.targets, current?.partner);
      candidatePartners = [
        {
          side: disconnected ? null : (current?.partner ?? null),
          newLink: false,
          locale: rowLocale,
        },
      ];
    } else {
      candidatePartners = await Promise.all(
        partnerChange.targets.map(async (target) => {
          // Both channel and public-calendar have DP + i18n enabled: Strapi's
          // dp.js/i18n.js ignore relation.status/relation.locale and always link
          // non-numeric targets to the source row's own (rowLocale, draft).
          const side = await lookup.state(partnerUid, target.ref, rowLocale);
          const sameDocument = !!side && side.documentId === current?.partner?.documentId;
          const sameRow =
            side?.rowId === undefined ||
            current?.partner?.rowId === undefined ||
            side.rowId === current.partner.rowId;
          return {
            side,
            newLink: !!side && (!sameDocument || !sameRow),
            locale: rowLocale,
          };
        }),
      );
    }

    for (const location of candidateLocations) {
      for (const { side: partner, newLink, locale: partnerLocale } of candidatePartners) {
        if (!partner) continue;

        const self: PairSide = {
          documentId: documentId ?? '',
          name: typeof record['name'] === 'string' ? record['name'] : (current?.name ?? null),
          location,
        };
        const [channel, calendar] = uid === CHANNEL_UID ? [self, partner] : [partner, self];

        if (newLink) {
          if (!channel.location || !calendar.location) throw missingLocation(channel, calendar);
          if (channel.location.documentId !== calendar.location.documentId) {
            throw differentLocations(channel, calendar, false);
          }
        } else if (
          channel.location &&
          calendar.location &&
          channel.location.documentId !== calendar.location.documentId
        ) {
          throw differentLocations(channel, calendar, true);
        }

        // create/update with status: 'published' publishes internally without
        // re-running document-service middlewares, so enforce published partner
        // consistency here as well.
        if (isPublishing && lookup.publishedState) {
          const publishedPartner = await lookup.publishedState(
            partnerUid,
            partner.documentId,
            partnerLocale,
          );
          if (
            publishedPartner?.location &&
            self.location &&
            self.location.documentId !== publishedPartner.location.documentId
          ) {
            const [pubChannel, pubCalendar] =
              uid === CHANNEL_UID ? [self, publishedPartner] : [publishedPartner, self];
            throw differentLocations(pubChannel, pubCalendar, true);
          }
        }
      }
    }
  }
}

async function checkLocationWrite(
  lookup: ChannelLocationLookup,
  self: string | null,
  record: Record<string, unknown>,
): Promise<void> {
  const attached: Record<LinkedUid, RelationTarget[]> = {
    [CHANNEL_UID]: connectedTargets(record['channels']),
    [PUBLIC_CALENDAR_UID]: connectedTargets(record['calendars']),
  };
  if (!attached[CHANNEL_UID].length && !attached[PUBLIC_CALENDAR_UID].length) return;

  const name = typeof record['name'] === 'string' ? record['name'] : null;
  const target: LocationRef = self
    ? ((await lookup.location(self)) ?? { documentId: self, name })
    : { documentId: '', name };

  let hasInvalidLocale = false;
  // Location is unlocalized and has draftAndPublish: false, so Strapi honors
  // per-target `status` (omitted -> both draft and published) and `locale`
  // (omitted -> default locale `de`) on non-numeric targets, and exact row id
  // on numeric targets.
  for (const published of [false, true] as const) {
    const states: Record<LinkedUid, LinkedState[]> = {
      [CHANNEL_UID]: [],
      [PUBLIC_CALENDAR_UID]: [],
    };
    for (const uid of [CHANNEL_UID, PUBLIC_CALENDAR_UID] as const) {
      for (const relTarget of attached[uid]) {
        if (parseNumericId(relTarget.ref) !== null) {
          const rows = await readLocaleStates(lookup, uid, relTarget.ref, '*', published);
          states[uid].push(...rows);
          continue;
        }
        if (relTarget.invalidLocale) {
          hasInvalidLocale = true;
          continue;
        }
        // Mirrors Strapi dp.js:26-47: explicit `published` targets only
        // published rows; any other truthy `status` targets only draft rows;
        // omitted/falsy `status` targets both.
        if (relTarget.status) {
          const wantsPublished = relTarget.status === 'published';
          if (wantsPublished !== published) continue;
        }
        const rows = await readLocaleStates(
          lookup,
          uid,
          relTarget.ref,
          relTarget.locale ?? 'de',
          published,
        );
        states[uid].push(...rows);
      }
    }

    for (const uid of [CHANNEL_UID, PUBLIC_CALENDAR_UID] as const) {
      const partnerUid: LinkedUid = uid === CHANNEL_UID ? PUBLIC_CALENDAR_UID : CHANNEL_UID;
      const isMovingTogether = (owner: LinkedState, partner: PairSide): boolean =>
        states[partnerUid].some((candidate) => {
          if (partner.rowId !== undefined && candidate.rowId !== undefined) {
            return candidate.rowId === partner.rowId;
          }
          if (candidate.documentId !== partner.documentId) return false;
          if (owner.locale && candidate.locale && owner.locale !== candidate.locale) {
            return false;
          }
          return true;
        });
      for (const state of states[uid]) {
        const partner = state.partner;
        if (!partner?.location || partner.location.documentId === target.documentId) continue;
        if (isMovingTogether(state, partner)) continue;
        const moved: PairSide = { ...state, location: target };
        const [channel, calendar] = uid === CHANNEL_UID ? [moved, partner] : [partner, moved];
        throw differentLocations(channel, calendar, true);
      }
    }
  }
  // Fail closed on non-string truthy locale payloads (e.g. ['de', 'en'] or 1)
  // that cannot be validated reliably against Strapi's SQL locale matcher.
  if (hasInvalidLocale) {
    throw new errors.ValidationError('Ungültige Sprachangabe in der Standort-Verknüpfung.');
  }
}

function isLocationRelationOpWrapper(value: unknown): boolean {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return false;
  const rec = value as Record<string, unknown>;
  if ('id' in rec || 'documentId' in rec) return false;
  if (!('set' in rec || 'connect' in rec || 'disconnect' in rec)) return false;
  return Object.getOwnPropertyNames(rec).every(
    (key) => key === 'set' || key === 'connect' || key === 'disconnect' || key === 'options',
  );
}

function asItems(value: unknown): unknown[] {
  if (value === undefined || value === null) return [];
  return Array.isArray(value) ? value.flat(Infinity) : [value];
}

function hasRawOpItems(value: unknown): boolean {
  return Array.isArray(value) ? value.length > 0 : value != null;
}

function toRelationTarget(item: unknown): RelationTarget | null {
  const ref = extractStrapiRelationRef(item)?.value ?? null;
  if (ref === null) return null;
  if (typeof item === 'object' && item !== null) {
    const rec = item as Record<string, unknown>;
    const rawLocale = rec['locale'];
    // Mirrors Strapi id-map.js + where.js: a single-element string array like
    // `['de']` builds `WHERE locale IN ('de')` and encodes its key as `'de'`.
    const singleArrayLocale =
      Array.isArray(rawLocale) &&
      rawLocale.length === 1 &&
      typeof rawLocale[0] === 'string' &&
      rawLocale[0].length > 0
        ? rawLocale[0]
        : undefined;
    const locale =
      typeof rawLocale === 'string' && rawLocale.length > 0 ? rawLocale : singleArrayLocale;
    // Mirrors Strapi default-locale.js:35: any other truthy non-string locale
    // skips default-locale assignment and must fail closed in checkLocationWrite.
    const invalidLocale = Boolean(rawLocale) && locale === undefined;
    // Mirrors Strapi dp.js:26-38: any truthy status other than 'published'
    // (including numbers/booleans like 1/true) restricts targeting to 'draft'.
    const status: 'draft' | 'published' | undefined = rec['status']
      ? rec['status'] === 'published'
        ? 'published'
        : 'draft'
      : undefined;
    return { ref, locale, invalidLocale, status };
  }
  return { ref };
}

/** Interprets a to-one relation payload in any shape Strapi accepts. */
function relationChange(value: unknown, isClone = false): RelationChange {
  if (value === undefined) return UNCHANGED;
  if (value === null) return CLEARED;
  if (typeof value === 'string' && value.length === 0) return CLEARED;
  if (Array.isArray(value)) return lastOf(value, true);
  if (typeof value === 'object') {
    const record = value as Record<string, unknown>;
    const isWrapper =
      !('id' in record) &&
      !('documentId' in record) &&
      ('set' in record || 'connect' in record || 'disconnect' in record);
    if (isWrapper) {
      // Mirrors Strapi's toAssocs: truthy `set` (including `[]`) overrides and
      // discards `connect` / `disconnect`.
      if (record['set']) return lastOf(record['set'], true);
      const hasRawConnect = 'connect' in record && hasRawOpItems(record['connect']);
      if (hasRawConnect) {
        const targets = asItems(record['connect'])
          .map(toRelationTarget)
          .filter((target): target is RelationTarget => target !== null);
        if (targets.length) return { kind: 'set', targets };
        // On clone, clone-relations.js checks raw `connect.length > 0` before
        // mapRelation strips falsy entries, skipping the source relation copy.
        if (isClone) return CLEARED;
      }
      const hasRawDisconnect = 'disconnect' in record && hasRawOpItems(record['disconnect']);
      // On clone, Strapi's clone-relations.js treats `{ set: null }` (any own
      // `set` property) or non-empty `disconnect` on a join-table relation as an
      // override and passes it directly to entries.create -> attachRelations,
      // which inserts zero rows (clearing the cloned relation).
      if (isClone && ('set' in record || hasRawDisconnect)) {
        return CLEARED;
      }
      if (hasRawDisconnect) {
        const targets = asItems(record['disconnect'])
          .map(toRelationTarget)
          .filter((target): target is RelationTarget => target !== null);
        return targets.length ? { kind: 'disconnect', targets } : UNCHANGED;
      }
      return UNCHANGED;
    }
    // Non-wrapper plain objects without any valid Strapi identifier ({}, { foo: 1 },
    // { slug: 'x' }, { documentId: '' }) are no-ops on update and preserve the source
    // relation via Lodash `_.merge` on clone.
    if (extractStrapiRelationRef(record) === null) {
      return UNCHANGED;
    }
  }
  return lastOf(value, isClone);
}

function lastOf(value: unknown, clearWhenInvalid = true): RelationChange {
  // Mirrors Strapi's normalizeXToOneRelationValue (picks the last element of
  // arrays / `set` arrays) followed by mapRelation's `.flat().filter(Boolean)`.
  const raw = Array.isArray(value)
    ? value.length > 0
      ? asItems(value[value.length - 1])
      : []
    : asItems(value);
  const targets = raw
    .map(toRelationTarget)
    .filter((target): target is RelationTarget => target !== null);
  if (targets.length) return { kind: 'set', targets };
  return clearWhenInvalid ? CLEARED : UNCHANGED;
}

/** The documents a to-many relation payload connects; a disconnect names none. */
function connectedTargets(value: unknown): RelationTarget[] {
  return toRelationItems(value)
    .map(toRelationTarget)
    .filter((target): target is RelationTarget => target !== null);
}

function quoted(name: string | null, fallback: string): string {
  return `„${name ?? fallback}“`;
}

function locationLabel(location: LocationRef | null): string {
  return location ? `Standort ${quoted(location.name, location.documentId)}` : 'noch kein Standort';
}

function missingLocation(channel: PairSide, calendar: PairSide): errors.ValidationError {
  return new errors.ValidationError(
    `Kanal ${quoted(channel.name, 'ohne Namen')} und Kalender ${quoted(calendar.name, 'ohne Namen')} ` +
      'können erst verknüpft werden, wenn beide denselben Standort haben ' +
      `(Kanal: ${locationLabel(channel.location)}, Kalender: ${locationLabel(calendar.location)}). ` +
      'Bitte wähle zuerst für den Kanal und für den Kalender denselben Standort aus und verknüpfe sie danach.',
  );
}

function differentLocations(
  channel: PairSide,
  calendar: PairSide,
  linked: boolean,
): errors.ValidationError {
  const pair =
    `Kanal ${quoted(channel.name, 'ohne Namen')} (${locationLabel(channel.location)}) und ` +
    `Kalender ${quoted(calendar.name, 'ohne Namen')} (${locationLabel(calendar.location)})`;
  return new errors.ValidationError(
    linked
      ? `${pair} sind miteinander verknüpft und müssen denselben Standort haben. ` +
          'Wähle für beide denselben Standort – oder entferne zuerst die Verknüpfung zwischen Kanal und Kalender.'
      : `${pair} haben verschiedene Standorte. ` +
          'Ein Kanal kann nur mit einem Kalender desselben Standorts verknüpft werden.',
  );
}

/** Reads draft state through Strapi's document service. */
export function strapiChannelLocationLookup(strapi: Core.Strapi): ChannelLocationLookup {
  async function documentIdOf(uid: string, ref: string | number): Promise<string | null> {
    const numericId =
      typeof ref === 'number'
        ? ref
        : typeof ref === 'string' && /^\d+$/.test(ref)
          ? Number(ref)
          : null;
    if (numericId !== null && Number.isSafeInteger(numericId)) {
      const row = (await strapi.db
        .query(uid as never)
        .findOne({ where: { id: numericId }, select: ['documentId'] })) as {
        documentId?: string;
      } | null;
      if (row?.documentId) return row.documentId;
      if (typeof ref === 'number') return null;
    }
    return typeof ref === 'string' ? ref : null;
  }

  function toLocation(value: unknown): LocationRef | null {
    const location = value as { documentId?: string; name?: string } | null | undefined;
    return location?.documentId
      ? { documentId: location.documentId, name: location.name ?? null }
      : null;
  }

  function toLinkedState(
    document: Record<string, unknown>,
    partnerField: 'publicCalendar' | 'channel',
    fallbackDocumentId?: string,
  ): LinkedState | null {
    const documentId =
      typeof document['documentId'] === 'string' ? document['documentId'] : fallbackDocumentId;
    if (!documentId) return null;
    const partner = document[partnerField] as
      { id?: unknown; documentId?: string; name?: string; location?: unknown } | null | undefined;
    return {
      documentId,
      rowId: typeof document['id'] === 'number' ? document['id'] : undefined,
      locale: typeof document['locale'] === 'string' ? document['locale'] : undefined,
      name: typeof document['name'] === 'string' ? document['name'] : null,
      location: toLocation(document['location']),
      partner: partner?.documentId
        ? {
            documentId: partner.documentId,
            rowId: typeof partner.id === 'number' ? partner.id : undefined,
            name: partner.name ?? null,
            location: toLocation(partner.location),
          }
        : null,
    };
  }

  async function readRowById(
    uid: LinkedUid,
    numericId: number,
    status?: 'draft' | 'published',
  ): Promise<LinkedState | null> {
    const partnerField = uid === CHANNEL_UID ? 'publicCalendar' : 'channel';
    const row = (await strapi.db.query(uid as never).findOne({
      where: { id: numericId },
      select: ['id', 'documentId', 'name', 'locale', 'publishedAt'],
      populate: {
        location: { select: ['documentId', 'name'] },
        [partnerField]: {
          select: ['id', 'documentId', 'name'],
          populate: { location: { select: ['documentId', 'name'] } },
        },
      },
    })) as Record<string, unknown> | null;
    if (!row) return null;
    if (status === 'draft' && row['publishedAt'] != null) return null;
    if (status === 'published' && row['publishedAt'] == null) return null;
    return toLinkedState(row, partnerField);
  }

  async function readStates(
    uid: LinkedUid,
    ref: string | number,
    status: 'draft' | 'published',
    locale: string | string[],
  ): Promise<LinkedState[]> {
    const numericId = parseNumericId(ref);
    if (numericId !== null) {
      const exact = await readRowById(uid, numericId, status);
      return exact ? [exact] : [];
    }
    const documentId = await documentIdOf(uid, ref);
    if (!documentId) return [];
    const partnerField = uid === CHANNEL_UID ? 'publicCalendar' : 'channel';
    // Strapi 5 stores relations per locale row even when schema.json marks them
    // non-localized. Query the requested locale explicitly (defaulting to `de`),
    // or all locales (`*`) when validating unlocalized Location writes / bulk actions.
    const documents = (await strapi.documents(uid).findMany({
      filters: { documentId },
      locale: locale as never,
      status,
      fields: ['name', 'locale'],
      populate: {
        location: { fields: ['name'] },
        [partnerField]: { fields: ['name'], populate: { location: { fields: ['name'] } } },
      },
    } as never)) as unknown as Array<Record<string, unknown>>;
    if (!Array.isArray(documents)) return [];
    return documents
      .map((document) => toLinkedState(document, partnerField, documentId))
      .filter((item): item is LinkedState => item !== null);
  }

  return {
    async transaction(work) {
      // Shares the calendar-channel guard's lock: two editors changing the two
      // sides of one pair at once must not both pass against the old state.
      return strapi.db.transaction(async ({ trx }) => {
        await trx.raw('SELECT pg_advisory_xact_lock(?)', [1_926_110_516]);
        return work();
      });
    },
    state: async (uid, ref, locale) => {
      const numericId = parseNumericId(ref);
      if (numericId !== null) return readRowById(uid, numericId);
      return (await readStates(uid, ref, 'draft', locale ?? 'de'))[0] ?? null;
    },
    states: (uid, ref, locale) => readStates(uid, ref, 'draft', locale ?? '*'),
    publishedState: async (uid, ref, locale) =>
      (await readStates(uid, ref, 'published', locale ?? 'de'))[0] ?? null,
    publishedStates: (uid, ref, locale) => readStates(uid, ref, 'published', locale ?? '*'),
    async location(ref) {
      const documentId = await documentIdOf(LOCATION_UID, ref);
      if (!documentId) return null;
      const location = await strapi
        .documents(LOCATION_UID as never)
        .findOne({ documentId, fields: ['name'] } as never);
      return toLocation(location ? { ...(location as object), documentId } : null);
    },
  };
}
