// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import type { Core } from '@strapi/strapi';
import { errors } from '@strapi/utils';

export const POST_UID = 'api::post.post';
export const CHANNEL_UID = 'api::channel.channel';
export const TAG_UID = 'api::tag.tag';
export const PUBLIC_CALENDAR_UID = 'api::public-calendar.public-calendar';
export const LOCATION_UID = 'api::location.location';

export const RESERVED_POST_SLUGS = ['channels', 'tags', 'events'] as const;

export class EditorialValidationError extends errors.ApplicationError {
  constructor(message: string) {
    super(message);
    Object.defineProperty(this, 'name', {
      value: 'EditorialValidationError',
      configurable: true,
      writable: true,
    });
  }
}

export interface GuardContext {
  uid: string;
  action: string;
  params: {
    documentId?: string;
    locale?: string | string[];
    status?: string;
    data?: unknown;
    [key: string]: unknown;
  };
}

export function validatePostSlug(slug: unknown): void {
  if (typeof slug === 'string') {
    const normalized = slug.trim().toLowerCase();
    if ((RESERVED_POST_SLUGS as readonly string[]).includes(normalized)) {
      throw new EditorialValidationError(
        `The post slug "${slug}" is reserved and cannot be used. Reserved slugs: ${RESERVED_POST_SLUGS.join(', ')}`,
      );
    }
  }
}

export function validateEventDates(eventStart: unknown, eventEnd: unknown): void {
  if (
    eventStart !== undefined &&
    eventStart !== null &&
    eventEnd !== undefined &&
    eventEnd !== null
  ) {
    const start = new Date(eventStart as string).getTime();
    const end = new Date(eventEnd as string).getTime();
    if (!Number.isNaN(start) && !Number.isNaN(end) && end <= start) {
      throw new EditorialValidationError(
        `eventEnd (${eventEnd}) must be strictly after eventStart (${eventStart}).`,
      );
    }
  }
}

export type StrapiRelationRef =
  { kind: 'documentId'; value: string } | { kind: 'id'; value: number | string };

/**
 * Parses a numeric `id` inside a longhand relation object (`{ id: ... }`) to
 * its canonical safe integer, matching Strapi's `NumberField.toFilterValue`
 * (`Number(value.trim())`) and PostgreSQL `int4in` (`'+42'`, `' 42 '`,
 * `'10.0'`, `'0xa'`, `'1e1'`).
 */
export function parseLonghandNumericId(value: unknown): number | null {
  if (typeof value === 'number') {
    return Number.isSafeInteger(value) ? (value === 0 ? 0 : value) : null;
  }
  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (trimmed.length === 0) return null;
    const numeric = Number(trimmed);
    if (Number.isSafeInteger(numeric)) return numeric === 0 ? 0 : numeric;
  }
  return null;
}

/**
 * Extracts the single authoritative identifier Strapi resolves for a relation
 * payload (`documentId` first when non-empty, ignoring `id` and `slug`;
 * otherwise finite numeric/string `id`, ignoring `slug`).
 */
export function extractStrapiRelationRef(rel: unknown): StrapiRelationRef | null {
  if (typeof rel === 'number') {
    return Number.isFinite(rel) ? { kind: 'id', value: rel === 0 ? 0 : rel } : null;
  }
  if (typeof rel === 'string') {
    if (rel.length === 0) return null;
    if (/^\d+$/.test(rel)) {
      const numeric = Number(rel);
      return { kind: 'id', value: Number.isSafeInteger(numeric) ? numeric : rel };
    }
    return { kind: 'documentId', value: rel };
  }
  if (typeof rel === 'object' && rel !== null && !Array.isArray(rel)) {
    const rec = rel as Record<string, unknown>;
    if (typeof rec['documentId'] === 'string' && rec['documentId'].length > 0) {
      return { kind: 'documentId', value: rec['documentId'] };
    }
    const longhandId = parseLonghandNumericId(rec['id']);
    if (longhandId !== null) {
      return { kind: 'id', value: longhandId };
    }
    if (typeof rec['id'] === 'number' && Number.isFinite(rec['id'])) {
      return { kind: 'id', value: rec['id'] };
    }
    if (typeof rec['id'] === 'string' && rec['id'].length > 0) {
      return { kind: 'id', value: rec['id'] };
    }
  }
  return null;
}

export function extractRelationId(rel: unknown): string | number | null {
  const strapiRef = extractStrapiRelationRef(rel);
  if (strapiRef !== null) return strapiRef.value;
  if (typeof rel === 'object' && rel !== null && !Array.isArray(rel)) {
    const rec = rel as Record<string, unknown>;
    if (typeof rec['slug'] === 'string' && rec['slug'].length > 0) return rec['slug'];
  }
  return null;
}

/**
 * Collects every identifier carried by a relation reference (`documentId`,
 * numeric/string `id`, and `slug`) so disconnect checks match regardless of
 * whether the caller sent a `documentId` or a numeric database row `id`.
 */
export function extractAllRelationIds(rel: unknown): Array<string | number> {
  const ids = new Set<string | number>();
  const add = (value: unknown): void => {
    if (typeof value === 'number' && Number.isFinite(value)) {
      ids.add(value);
      ids.add(String(value));
    } else if (typeof value === 'string' && value.length > 0) {
      ids.add(value);
      if (/^\d+$/.test(value)) {
        const numeric = Number(value);
        if (Number.isSafeInteger(numeric)) ids.add(numeric);
      }
    }
  };
  if (typeof rel === 'string' || typeof rel === 'number') {
    add(rel);
  } else if (typeof rel === 'object' && rel !== null) {
    const rec = rel as Record<string, unknown>;
    add(rec['documentId']);
    add(rec['id']);
    add(rec['slug']);
  }
  return [...ids];
}

function toMinimalRelationRef(item: unknown, preferNumericId = false): unknown {
  if (typeof item === 'object' && item !== null) {
    const rec = item as Record<string, unknown>;
    const longhandId = parseLonghandNumericId(rec['id']);
    const docId =
      typeof rec['documentId'] === 'string' && rec['documentId'].length > 0
        ? rec['documentId']
        : null;
    if (preferNumericId && longhandId !== null) {
      return { id: longhandId };
    }
    if (docId !== null) {
      return { documentId: docId };
    }
    if (longhandId !== null) {
      return { id: longhandId };
    }
    if (
      (typeof rec['id'] === 'number' && Number.isFinite(rec['id'])) ||
      (typeof rec['id'] === 'string' && rec['id'].length > 0)
    ) {
      return { id: rec['id'] };
    }
  }
  return item;
}

function asRelationArray(value: unknown): unknown[] {
  if (value === undefined || value === null) return [];
  return Array.isArray(value) ? value.flat(Infinity) : [value];
}

function hasRawRelationOpItems(value: unknown): boolean {
  return Array.isArray(value) ? value.length > 0 : value != null;
}

function hasEffectiveRelationItems(value: unknown): boolean {
  return asRelationArray(value).some((item) => extractStrapiRelationRef(item) !== null);
}

function normalizeToOneArray(value: unknown): unknown[] {
  if (!Array.isArray(value)) return asRelationArray(value);
  if (value.length === 0) return [];
  // Mirrors Strapi's normalizeXToOneRelationValue: on anyToOne relations,
  // arrays and `set` arrays keep only the last element before mapRelation runs.
  return asRelationArray(value[value.length - 1]);
}

const RELATION_OP_ALLOWED_KEYS = new Set(['set', 'connect', 'disconnect', 'options']);

function hasForeignRelationOpKeys(rec: Record<string, unknown>): boolean {
  return Object.getOwnPropertyNames(rec).some((key) => !RELATION_OP_ALLOWED_KEYS.has(key));
}

function isRelationOpWrapper(value: unknown): value is Record<string, unknown> {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return false;
  const rec = value as Record<string, unknown>;
  // Mirrors Strapi's mapRelation: longhand objects carrying `id` or `documentId`
  // are treated as bare relation items, not `{ set, connect, disconnect }` wrappers.
  if ('id' in rec || 'documentId' in rec) return false;
  return 'set' in rec || 'connect' in rec || 'disconnect' in rec;
}

/**
 * Normalises any accepted relation input shape — a bare item, an array of
 * items, or a `{connect, set, disconnect}` wrapper (including scalar values
 * and combined `connect` + `set`) — into a flat array of connected/set items.
 */
export function toRelationItems(value: unknown): unknown[] {
  if (value === undefined || value === null) return [];
  if (Array.isArray(value)) {
    return value.flat(Infinity).filter((item) => extractRelationId(item) !== null);
  }
  if (isRelationOpWrapper(value)) {
    // Mirrors Strapi's toAssocs: a truthy `set` (including `[]`) overrides and
    // discards `connect` / `disconnect`.
    if (value['set']) {
      return asRelationArray(value['set']).filter((item) => extractRelationId(item) !== null);
    }
    return 'connect' in value
      ? asRelationArray(value['connect']).filter((item) => extractRelationId(item) !== null)
      : [];
  }
  return extractRelationId(value) !== null ? [value] : [];
}

function toOneRelationItems(value: unknown): unknown[] {
  if (value === undefined || value === null) return [];
  if (Array.isArray(value)) {
    return normalizeToOneArray(value).filter((item) => extractRelationId(item) !== null);
  }
  if (isRelationOpWrapper(value)) {
    if (value['set']) {
      return normalizeToOneArray(value['set']).filter((item) => extractRelationId(item) !== null);
    }
    return 'connect' in value
      ? asRelationArray(value['connect']).filter((item) => extractRelationId(item) !== null)
      : [];
  }
  return extractRelationId(value) !== null ? [value] : [];
}

function isNoOpRelationObject(value: unknown): boolean {
  return (
    typeof value === 'object' &&
    value !== null &&
    !Array.isArray(value) &&
    !isRelationOpWrapper(value) &&
    extractStrapiRelationRef(value) === null
  );
}

function isNoOpRelationScalar(value: unknown): boolean {
  return typeof value === 'boolean' || (typeof value === 'number' && !Number.isFinite(value));
}

/**
 * Returns true when a relation patch field represents no change on `update`:
 * omitted, a non-wrapper plain object without any valid identifier (`{}`,
 * `{ foo: 1 }`, `{ documentId: '' }`), an invalid scalar (`false`, `true`,
 * `NaN`), or Strapi Admin's empty `{ connect: [], disconnect: [] }` wrapper
 * without a truthy `set`.
 */
export function isUnchangedRelationDelta(value: unknown): boolean {
  if (value === undefined) return true;
  if (isNoOpRelationObject(value) || isNoOpRelationScalar(value)) return true;
  if (!isRelationOpWrapper(value)) return false;
  // Mirrors Strapi's toAssocs: only a truthy `set` (such as `[]` or `[...]`)
  // replaces the relation; `{ set: null }` without effective connect/disconnect
  // is a no-op on update (and handled separately on clone).
  if (value['set']) return false;
  return (
    !hasEffectiveRelationItems(value['connect']) && !hasEffectiveRelationItems(value['disconnect'])
  );
}

function isDisconnectOnlyWrapper(value: unknown): value is Record<string, unknown> {
  return (
    isRelationOpWrapper(value) &&
    !value['set'] &&
    !hasEffectiveRelationItems(value['connect']) &&
    hasEffectiveRelationItems(value['disconnect'])
  );
}

/**
 * On `clone`, Strapi's `clone-relations.js` clears a relation when given either
 * a primitive no-op scalar (`false`/`true`/`NaN`, which overwrites the source
 * object in `_.merge` and inserts zero rows) or a wrapper with an own `set`
 * property (`{ set: null }`) or raw non-empty `connect`/`disconnect` without
 * valid connected targets. Plain non-wrapper objects (`{}`, `{ foo: 1 }`) do
 * NOT clear: `_.merge({}, original, submitted)` keeps the source relation.
 */
export function isClearingCloneValue(value: unknown): boolean {
  if (isNoOpRelationScalar(value)) return true;
  return (
    isRelationOpWrapper(value) &&
    !value['set'] &&
    !hasEffectiveRelationItems(value['connect']) &&
    ('set' in value ||
      hasRawRelationOpItems(value['connect']) ||
      hasRawRelationOpItems(value['disconnect']))
  );
}

function matchesExistingRelation(disconnectItems: unknown[], existing: unknown): boolean {
  let existingDocId: string | null = null;
  let existingRowId: string | null = null;
  if (typeof existing === 'object' && existing !== null && !Array.isArray(existing)) {
    const rec = existing as Record<string, unknown>;
    if (typeof rec['documentId'] === 'string' && rec['documentId'].length > 0) {
      existingDocId = rec['documentId'];
    }
    const longhandId = parseLonghandNumericId(rec['id']);
    if (longhandId !== null) {
      existingRowId = String(longhandId);
    } else if (typeof rec['id'] === 'string' && rec['id'].length > 0) {
      existingRowId = rec['id'];
    }
  } else {
    const ref = extractStrapiRelationRef(existing);
    if (ref?.kind === 'documentId') existingDocId = ref.value;
    if (ref?.kind === 'id') existingRowId = String(ref.value);
  }
  if (existingDocId === null && existingRowId === null) return false;

  return disconnectItems.some((item) => {
    const ref = extractStrapiRelationRef(item);
    if (!ref) return false;
    if (ref.kind === 'documentId') {
      return existingDocId !== null && ref.value === existingDocId;
    }
    return existingRowId !== null && String(ref.value) === existingRowId;
  });
}

/**
 * Merges a partial patch over an existing document while keeping stored
 * relations intact when the patch only carries Strapi's empty relation delta.
 */
export function mergeRelationPatch(
  existing: Record<string, unknown>,
  patch: Record<string, unknown> | null,
  relationFields: readonly string[],
  options?: { isClone?: boolean },
): Record<string, unknown> {
  if (!patch) return { ...existing };
  const merged: Record<string, unknown> = { ...existing, ...patch };
  for (const field of relationFields) {
    if (
      field in patch &&
      isUnchangedRelationDelta(patch[field]) &&
      !(options?.isClone && isClearingCloneValue(patch[field]))
    ) {
      merged[field] = existing[field];
    }
  }
  return merged;
}

export interface EnsurePrimaryChannelOptions {
  isUpdate?: boolean;
  isClone?: boolean;
  isMultiLocale?: boolean;
  existingPrimary?: unknown;
  existingPrimaries?: unknown[];
  existingChannels?: unknown[];
}

export function ensurePrimaryChannelInChannels(
  data: unknown,
  options?: EnsurePrimaryChannelOptions,
): void {
  if (typeof data !== 'object' || data === null || Array.isArray(data)) return;
  const record = data as Record<string, unknown>;
  const isClone = options?.isClone === true;
  const preferNumericId = isClone && options?.isMultiLocale === true;
  const isPollutedCloneChannels =
    isClone &&
    typeof record['channels'] === 'object' &&
    record['channels'] !== null &&
    !Array.isArray(record['channels']) &&
    ((isRelationOpWrapper(record['channels']) && hasForeignRelationOpKeys(record['channels'])) ||
      (isNoOpRelationObject(record['channels']) &&
        Object.getOwnPropertyNames(record['channels'] as Record<string, unknown>).length > 0));
  if (isPollutedCloneChannels) {
    throw new EditorialValidationError(
      'Invalid channels relation payload on clone: use a clean relation operation wrapper or array.',
    );
  }
  const rawPrimary = record['primaryChannel'];
  const primaryClearedByClone = isClone && isClearingCloneValue(rawPrimary);
  const rawExistingPrimaries = (
    options?.existingPrimaries ??
    (options?.existingPrimary !== undefined && options?.existingPrimary !== null
      ? [options.existingPrimary]
      : [])
  ).filter((item) => item !== undefined && item !== null);
  const isDisconnectOnlyPrimary = !isClone && isDisconnectOnlyWrapper(rawPrimary);
  const keptExistingPrimaries = isDisconnectOnlyPrimary
    ? rawExistingPrimaries.filter(
        (existing) => !matchesExistingRelation(asRelationArray(rawPrimary['disconnect']), existing),
      )
    : rawExistingPrimaries;
  const unmatchedPrimaryDisconnect = isDisconnectOnlyPrimary && keptExistingPrimaries.length > 0;
  const hasPrimaryInPatch =
    !primaryClearedByClone && !isUnchangedRelationDelta(rawPrimary) && !unmatchedPrimaryDisconnect;
  const channelsClearedByClone = isClone && isClearingCloneValue(record['channels']);
  if (
    !hasPrimaryInPatch &&
    isUnchangedRelationDelta(record['channels']) &&
    !channelsClearedByClone
  ) {
    return;
  }

  // primaryChannel may itself arrive as a bare item or a {connect/set/disconnect}
  // wrapper. Merging the wrapper object itself (or a disconnect payload) into
  // `channels` produces a malformed relation payload ("Invalid relations").
  const primaryItems = primaryClearedByClone
    ? []
    : hasPrimaryInPatch
      ? toOneRelationItems(rawPrimary)
      : keptExistingPrimaries.flatMap((existing) => toOneRelationItems(existing));
  if (primaryItems.length === 0) return;

  const authoritativeKey = (item: unknown): string | null => {
    const ref = extractStrapiRelationRef(item);
    return ref === null ? null : `${ref.kind}:${ref.value}`;
  };

  // Authoritative identity keys per primary channel entry:
  // - disconnectKeys: for trusted DB rows, includes both documentId and row id
  //   (never slug) so disconnecting by either form is blocked.
  // - dedupKeys: on multi-locale clone, distinct locale rows may share a
  //   documentId while having distinct numeric row IDs; deduplicate those by
  //   their numeric row id alone so both locale rows survive.
  const primaryEntries = primaryItems.map((item) => {
    const disconnectKeys = new Set<string>();
    const dedupKeys = new Set<string>();
    if (!hasPrimaryInPatch && typeof item === 'object' && item !== null && !Array.isArray(item)) {
      const rec = item as Record<string, unknown>;
      const docId =
        typeof rec['documentId'] === 'string' && rec['documentId'].length > 0
          ? rec['documentId']
          : null;
      const longhandId = parseLonghandNumericId(rec['id']);
      if (docId !== null) disconnectKeys.add(`documentId:${docId}`);
      if (longhandId !== null) {
        disconnectKeys.add(`id:${longhandId}`);
      } else if (typeof rec['id'] === 'string' && rec['id'].length > 0) {
        disconnectKeys.add(`id:${rec['id']}`);
      }
      if (preferNumericId && longhandId !== null) {
        dedupKeys.add(`id:${longhandId}`);
      } else {
        for (const key of disconnectKeys) dedupKeys.add(key);
      }
    } else {
      const key = authoritativeKey(item);
      if (key !== null) {
        disconnectKeys.add(key);
        dedupKeys.add(key);
      }
    }
    // When reusing a populated existingPrimary from the DB, emit only a minimal
    // relation reference (numeric `{ id }` on multi-locale clone so Strapi's
    // id-map never fails with `locale "*" not found`).
    return {
      insertItem: hasPrimaryInPatch ? item : toMinimalRelationRef(item, preferNumericId),
      dedupKeys,
      disconnectKeys,
    };
  });

  const allPrimaryKeys = new Set<string>();
  for (const entry of primaryEntries) {
    for (const key of entry.disconnectKeys) allPrimaryKeys.add(key);
  }

  const mergeInto = (target: unknown[]): void => {
    const existingKeys = new Set<string>();
    for (const existing of target) {
      const key = authoritativeKey(existing);
      if (key !== null) existingKeys.add(key);
    }
    for (const entry of primaryEntries) {
      if ([...entry.dedupKeys].some((key) => existingKeys.has(key))) continue;
      target.push(entry.insertItem);
      for (const key of entry.dedupKeys) existingKeys.add(key);
    }
  };

  const dedupedInsertItems = (): unknown[] => {
    const items: unknown[] = [];
    mergeInto(items);
    return items;
  };

  const cloneSetWithExistingChannels = (): { set: unknown[] } => {
    const target: unknown[] = [];
    const seen = new Set<string>();
    for (const ch of options?.existingChannels ?? []) {
      const ref = toMinimalRelationRef(ch, preferNumericId);
      const key = authoritativeKey(ref);
      if (key === null || seen.has(key)) continue;
      seen.add(key);
      target.push(ref);
    }
    mergeInto(target);
    return { set: target };
  };

  if (record['channels'] === undefined) {
    if (!hasPrimaryInPatch) return;
    if (isClone) {
      record['channels'] = cloneSetWithExistingChannels();
      return;
    }
    const items = dedupedInsertItems();
    record['channels'] = options?.isUpdate ? { connect: items } : items;
    return;
  }

  if (record['channels'] === null) {
    const items = dedupedInsertItems();
    record['channels'] = isClone ? { set: items } : items;
    return;
  }

  if (isNoOpRelationObject(record['channels']) || isNoOpRelationScalar(record['channels'])) {
    if (isClone) {
      record['channels'] = isNoOpRelationObject(record['channels'])
        ? cloneSetWithExistingChannels()
        : { set: dedupedInsertItems() };
      return;
    }
    const items = dedupedInsertItems();
    record['channels'] = options?.isUpdate ? { connect: items } : items;
    return;
  }

  if (Array.isArray(record['channels'])) {
    if (isClone) {
      const target = [...(record['channels'] as unknown[])];
      mergeInto(target);
      record['channels'] = { set: target };
    } else {
      mergeInto(record['channels'] as unknown[]);
    }
  } else if (isRelationOpWrapper(record['channels'])) {
    const channelsObj = record['channels'];
    const hasRawDisconnect = hasRawRelationOpItems(channelsObj['disconnect']);
    const hasRawConnect = hasRawRelationOpItems(channelsObj['connect']);
    if (isClone && !('set' in channelsObj) && !hasRawDisconnect && !hasRawConnect) {
      if (!hasPrimaryInPatch) return;
      record['channels'] = cloneSetWithExistingChannels();
      return;
    }
    if ('disconnect' in channelsObj && allPrimaryKeys.size > 0) {
      const filtered = asRelationArray(channelsObj['disconnect']).filter((item) => {
        const key = authoritativeKey(item);
        return key === null || !allPrimaryKeys.has(key);
      });
      channelsObj['disconnect'] = filtered;
    }
    if (channelsObj['set']) {
      const target = asRelationArray(channelsObj['set']);
      mergeInto(target);
      channelsObj['set'] = target;
    } else if (
      hasPrimaryInPatch ||
      (isClone && ('set' in channelsObj || hasRawDisconnect || hasRawConnect))
    ) {
      if (isClone && 'set' in channelsObj && !channelsObj['set']) {
        delete channelsObj['set'];
      }
      if ('connect' in channelsObj) {
        const target = asRelationArray(channelsObj['connect']);
        mergeInto(target);
        channelsObj['connect'] = target;
      } else {
        channelsObj['connect'] = dedupedInsertItems();
      }
    }
  } else {
    const target = [record['channels']];
    mergeInto(target);
    record['channels'] = isClone ? { set: target } : target;
  }
}

export function validatePostPublishRequirements(
  doc: Record<string, unknown>,
  tagSlug?: string | null,
): void {
  validatePostSlug(doc['slug']);

  const tagItems = toOneRelationItems(doc['tag']);
  if (tagItems.length === 0) {
    throw new EditorialValidationError('Cannot publish a post without a tag.');
  }

  const primaryChannelItems = toOneRelationItems(doc['primaryChannel']);
  if (primaryChannelItems.length === 0) {
    throw new EditorialValidationError('Cannot publish a post without a primaryChannel.');
  }

  const isEventTag =
    tagSlug === 'event' ||
    tagItems.some(
      (item) =>
        item === 'event' ||
        (typeof item === 'object' &&
          item !== null &&
          (item as Record<string, unknown>)['slug'] === 'event'),
    );

  if (isEventTag) {
    const eventStart = doc['eventStart'];
    if (eventStart === undefined || eventStart === null || String(eventStart).trim() === '') {
      throw new EditorialValidationError(
        'Cannot publish an event post without a valid eventStart datetime.',
      );
    }
  }

  validateEventDates(doc['eventStart'], doc['eventEnd']);
}

async function resolveTagSlug(tagValue: unknown, strapi?: Core.Strapi): Promise<string | null> {
  const items = toOneRelationItems(tagValue);
  // Inspect EVERY item and always check authoritative DB slugs first:
  // - prevents bypassing eventStart by spoofing `tag: { documentId, slug: 'news' }`
  // - prevents hiding an event tag behind a non-event tag in multi-item
  //   `connect` or nested arrays like `[['tag-info', 'tag-event']]`.
  let firstSlug: string | null = null;
  for (const item of items) {
    let resolvedSlug: string | null = null;
    if (strapi) {
      const ref = extractStrapiRelationRef(item);
      if (ref) {
        try {
          if (ref.kind === 'documentId') {
            const tagDoc = await strapi.documents(TAG_UID).findOne({ documentId: ref.value });
            if (tagDoc && typeof tagDoc === 'object') {
              const slug = (tagDoc as Record<string, unknown>)['slug'];
              if (typeof slug === 'string' && slug.length > 0) resolvedSlug = slug;
            }
          } else {
            const numericId =
              typeof ref.value === 'number'
                ? ref.value
                : /^\d+$/.test(ref.value)
                  ? Number(ref.value)
                  : null;
            if (numericId !== null && Number.isSafeInteger(numericId) && strapi.db?.query) {
              const row = (await strapi.db
                .query(TAG_UID as never)
                .findOne({ where: { id: numericId }, select: ['slug'] })) as {
                slug?: string;
              } | null;
              if (row?.slug) resolvedSlug = row.slug;
            }
            if (resolvedSlug === null && typeof ref.value === 'string') {
              const tagDoc = await strapi.documents(TAG_UID).findOne({ documentId: ref.value });
              if (tagDoc && typeof tagDoc === 'object') {
                const slug = (tagDoc as Record<string, unknown>)['slug'];
                if (typeof slug === 'string' && slug.length > 0) resolvedSlug = slug;
              }
            }
          }
        } catch {
          // ignore lookup error and fall back below
        }
      }
    }
    if (resolvedSlug === null) {
      if (item === 'event') {
        resolvedSlug = 'event';
      } else if (typeof item === 'object' && item !== null) {
        const slug = (item as Record<string, unknown>)['slug'];
        if (typeof slug === 'string' && slug.length > 0) resolvedSlug = slug;
      }
    }
    if (resolvedSlug === 'event') return 'event';
    if (resolvedSlug !== null && firstSlug === null) firstSlug = resolvedSlug;
  }
  return firstSlug;
}

function stripLocalizedRelations(
  doc: Record<string, unknown>,
  targetLocale: string,
): Record<string, unknown> {
  // Strapi 5 copyNonLocalizedFields copies only scalar non-localized fields
  // (slug, eventStart, eventEnd) when creating a new locale, never relations.
  const fallback: Record<string, unknown> = { ...doc, locale: targetLocale };
  delete fallback['tag'];
  delete fallback['primaryChannel'];
  delete fallback['channels'];
  return fallback;
}

async function loadPostDrafts(
  strapi: Core.Strapi,
  documentId: string,
  locale: string | string[] | undefined,
): Promise<Record<string, unknown>[]> {
  const populate = ['tag', 'primaryChannel', 'channels'];
  if (locale === '*' || Array.isArray(locale)) {
    const found = await strapi.documents(POST_UID).findMany({
      filters: { documentId },
      locale: locale as never,
      status: 'draft',
      populate: populate as never,
    } as never);
    return Array.isArray(found) ? (found as unknown as Record<string, unknown>[]) : [];
  }
  const targetLocale = locale ?? 'de';
  const found = await strapi.documents(POST_UID).findOne({
    documentId,
    locale: targetLocale,
    status: 'draft',
    populate: populate as never,
  } as never);
  if (found && typeof found === 'object') {
    return [found as unknown as Record<string, unknown>];
  }
  if (targetLocale !== 'de') {
    const deDraft = await strapi.documents(POST_UID).findOne({
      documentId,
      locale: 'de',
      status: 'draft',
      populate: populate as never,
    } as never);
    if (deDraft && typeof deDraft === 'object') {
      return [stripLocalizedRelations(deDraft as unknown as Record<string, unknown>, targetLocale)];
    }
  }
  if (typeof strapi.documents(POST_UID).findMany === 'function') {
    const anyLocale = await strapi.documents(POST_UID).findMany({
      filters: { documentId },
      locale: '*' as never,
      status: 'draft',
      populate: populate as never,
    } as never);
    if (Array.isArray(anyLocale) && anyLocale[0] && typeof anyLocale[0] === 'object') {
      return [
        stripLocalizedRelations(anyLocale[0] as unknown as Record<string, unknown>, targetLocale),
      ];
    }
  }
  return [];
}

async function loadPublishedPostVersions(
  strapi: Core.Strapi,
  documentId: string,
): Promise<Record<string, unknown>[]> {
  try {
    const docs = strapi.documents(POST_UID);
    if (typeof docs.findMany === 'function') {
      const found = await docs.findMany({
        filters: { documentId },
        locale: '*' as never,
        status: 'published',
        populate: ['tag', 'primaryChannel'] as never,
      } as never);
      if (Array.isArray(found)) {
        return (found as unknown[]).filter(
          (row): row is Record<string, unknown> => typeof row === 'object' && row !== null,
        );
      }
    }
  } catch {
    // ignore unavailable mock methods
  }
  return [];
}

export function createEditorialGuard(strapi?: Core.Strapi) {
  return async function editorialGuard<T>(
    context: GuardContext,
    next: () => Promise<T>,
  ): Promise<T> {
    if (context.uid === POST_UID) {
      const data = context.params.data;
      const patch =
        data && typeof data === 'object' && !Array.isArray(data)
          ? (data as Record<string, unknown>)
          : null;
      let loadedDrafts: Record<string, unknown>[] | null = null;
      const getDrafts = async (): Promise<Record<string, unknown>[]> => {
        if (loadedDrafts !== null) return loadedDrafts;
        if (!context.params.documentId || !strapi) {
          loadedDrafts = [];
          return loadedDrafts;
        }
        try {
          loadedDrafts = await loadPostDrafts(
            strapi,
            context.params.documentId,
            context.params.locale,
          );
        } catch {
          loadedDrafts = [];
        }
        return loadedDrafts;
      };

      const isClone = context.action === 'clone';
      if (patch) {
        if (patch['slug'] !== undefined) {
          validatePostSlug(patch['slug']);
        }
        const isUpdate = context.action === 'update';
        const hasExistingSource = isUpdate || isClone;
        const isMultiLocale = context.params.locale === '*' || Array.isArray(context.params.locale);
        let existingPrimaries: unknown[] = [];
        let existingChannels: unknown[] = [];
        const channelsChanged =
          !isUnchangedRelationDelta(patch['channels']) ||
          (isClone && isClearingCloneValue(patch['channels']));
        const primaryUsesExisting =
          (isUnchangedRelationDelta(patch['primaryChannel']) &&
            !(isClone && isClearingCloneValue(patch['primaryChannel']))) ||
          (!isClone && isDisconnectOnlyWrapper(patch['primaryChannel']));
        const cloneNeedsExistingChannels =
          isClone &&
          !primaryUsesExisting &&
          !isClearingCloneValue(patch['primaryChannel']) &&
          isUnchangedRelationDelta(patch['channels']) &&
          !isClearingCloneValue(patch['channels']);
        if (
          (hasExistingSource && primaryUsesExisting && channelsChanged) ||
          cloneNeedsExistingChannels
        ) {
          const drafts = await getDrafts();
          existingPrimaries = drafts
            .map((draft) => draft['primaryChannel'])
            .filter((primary) => primary !== undefined && primary !== null);
          if (cloneNeedsExistingChannels) {
            existingChannels = drafts.flatMap((draft) =>
              Array.isArray(draft['channels']) ? (draft['channels'] as unknown[]) : [],
            );
          }
        }
        ensurePrimaryChannelInChannels(patch, {
          isUpdate,
          isClone,
          isMultiLocale,
          existingPrimaries,
          existingChannels,
        });

        if (
          hasExistingSource &&
          (patch['eventStart'] !== undefined || patch['eventEnd'] !== undefined) &&
          (patch['eventStart'] === undefined || patch['eventEnd'] === undefined)
        ) {
          const drafts = await getDrafts();
          const targets = drafts.length > 0 ? drafts : [{}];
          for (const current of targets) {
            validateEventDates(
              patch['eventStart'] !== undefined ? patch['eventStart'] : current['eventStart'],
              patch['eventEnd'] !== undefined ? patch['eventEnd'] : current['eventEnd'],
            );
          }
        } else {
          validateEventDates(patch['eventStart'], patch['eventEnd']);
        }
      }

      const isPublishing =
        context.action === 'publish' ||
        ((context.action === 'create' || context.action === 'update' || isClone) &&
          context.params.status === 'published');

      if (isPublishing) {
        const drafts = await getDrafts();
        const targets = drafts.length > 0 ? drafts : [{}];
        const publishedVersions =
          !isClone && context.params.documentId && strapi
            ? await loadPublishedPostVersions(strapi, context.params.documentId)
            : [];
        const publishedLocales = new Set(
          publishedVersions
            .map((row) => row['locale'])
            .filter((loc): loc is string => typeof loc === 'string' && loc.length > 0),
        );
        const targetLocales = targets.map((doc) => {
          if (typeof doc['locale'] === 'string' && doc['locale'].length > 0) {
            return doc['locale'];
          }
          if (typeof context.params.locale === 'string' && context.params.locale !== '*') {
            return context.params.locale;
          }
          return 'de';
        });
        const republishesALocale = targetLocales.some((loc) => publishedLocales.has(loc));
        const targetLocaleSet = new Set(targetLocales);
        let syncedSharedFields: Record<string, unknown> | null = null;

        for (let i = 0; i < targets.length; i++) {
          const existingDoc = targets[i]!;
          const targetLocale = targetLocales[i]!;
          const merged = mergeRelationPatch(
            existingDoc,
            patch,
            ['tag', 'primaryChannel', 'channels'],
            { isClone },
          );
          // Mirrors Strapi 5 repository.js:523-541: first publish of a locale
          // replaces non-localized scalar fields with those of an already-
          // published sibling locale unless a published locale is republished
          // in the same call.
          if (!isClone && !publishedLocales.has(targetLocale) && !republishesALocale) {
            const publishedSibling = publishedVersions.find(
              (row) => typeof row['locale'] === 'string' && row['locale'] !== targetLocale,
            );
            if (publishedSibling) {
              for (const field of ['slug', 'eventStart', 'eventEnd'] as const) {
                if (field in publishedSibling) {
                  merged[field] = publishedSibling[field];
                }
              }
            }
          }
          if (republishesALocale && publishedLocales.has(targetLocale)) {
            syncedSharedFields = merged;
          }
          const tagSlug = await resolveTagSlug(merged['tag'], strapi);
          validatePostPublishRequirements(merged, tagSlug);
        }

        // Mirrors @strapi/i18n syncNonLocalizedAttributes: republishing a locale
        // overwrites non-localized fields (slug, eventStart, eventEnd) on every
        // other already-published sibling locale of the same document. Ensure
        // that cannot clear eventStart on a published event sibling locale.
        if (!isClone && republishesALocale && syncedSharedFields) {
          for (const sibling of publishedVersions) {
            const siblingLocale = sibling['locale'];
            if (typeof siblingLocale === 'string' && targetLocaleSet.has(siblingLocale)) continue;
            const siblingSlug =
              'slug' in syncedSharedFields ? syncedSharedFields['slug'] : sibling['slug'];
            const siblingStart =
              'eventStart' in syncedSharedFields
                ? syncedSharedFields['eventStart']
                : sibling['eventStart'];
            const siblingEnd =
              'eventEnd' in syncedSharedFields
                ? syncedSharedFields['eventEnd']
                : sibling['eventEnd'];
            validatePostSlug(siblingSlug);
            const siblingTagSlug = await resolveTagSlug(sibling['tag'], strapi);
            if (
              siblingTagSlug === 'event' &&
              (siblingStart === undefined ||
                siblingStart === null ||
                String(siblingStart).trim() === '')
            ) {
              throw new EditorialValidationError(
                'Cannot publish an event post without a valid eventStart datetime.',
              );
            }
            validateEventDates(siblingStart, siblingEnd);
          }
        }
      }
    }

    return next();
  };
}
