// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import type { Core } from '@strapi/strapi';
import { errors } from '@strapi/utils';

import {
  CHANNEL_UID,
  GuardContext,
  PUBLIC_CALENDAR_UID,
  extractStrapiRelationRef,
  isClearingCloneValue,
  isUnchangedRelationDelta,
  toRelationItems,
} from './post-guard';

/** A document on the other side of the channel ↔ calendar relation. */
export interface LinkedDocument {
  documentId: string;
  name: string | null;
}

/**
 * Reads the current assignment. A reference is whatever the relation payload
 * named: a `documentId`, or a numeric row id.
 */
export interface CalendarChannelLookup {
  transaction?<T>(work: () => Promise<T>): Promise<T>;
  draftRelations?(uid: string, documentId: string): Promise<Record<string, unknown>[]>;
  resolveDocumentId?(uid: string, ref: string | number): Promise<string | null>;
  calendarOfChannel(channel: string | number): Promise<LinkedDocument | LinkedDocument[] | null>;
  channelOfCalendar(calendar: string | number): Promise<LinkedDocument | LinkedDocument[] | null>;
}

async function mergeCloneRelations(
  existing: Record<string, unknown>,
  patch: Record<string, unknown> | null,
  lookup: CalendarChannelLookup,
): Promise<Record<string, unknown>> {
  if (!patch) return { ...existing };
  const merged: Record<string, unknown> = { ...existing, ...patch };
  const relationTargets: Array<readonly [string, string]> = [
    ['channel', CHANNEL_UID],
    ['publicCalendar', PUBLIC_CALENDAR_UID],
  ];
  for (const [field, targetUid] of relationTargets) {
    if (!(field in patch)) continue;
    const patchValue = patch[field];
    if (isUnchangedRelationDelta(patchValue) && !isClearingCloneValue(patchValue)) {
      merged[field] = existing[field];
      continue;
    }
    if (patchValue !== null && typeof patchValue === 'object' && !Array.isArray(patchValue)) {
      const rec = patchValue as Record<string, unknown>;
      const hasSet = 'set' in rec;
      const connectItems =
        'connect' in rec
          ? Array.isArray(rec['connect'])
            ? rec['connect']
            : rec['connect'] != null
              ? [rec['connect']]
              : []
          : [];
      const disconnectItems =
        'disconnect' in rec
          ? Array.isArray(rec['disconnect'])
            ? rec['disconnect'].flat(Infinity)
            : rec['disconnect'] != null
              ? [rec['disconnect']]
              : []
          : [];
      // Strapi 5 clone keeps the source relation when a disconnect delta names
      // an unrelated ID (restoreUnmatchedInlineRelation). Fail closed unless a
      // disconnect ref actually matches the stored relation via its effective
      // Strapi identifier (documentId takes precedence over id, ignoring slug).
      if (!hasSet && connectItems.length === 0 && disconnectItems.length > 0) {
        let storedDocId: string | null = null;
        let storedRowId: string | null = null;
        if (
          typeof existing[field] === 'object' &&
          existing[field] !== null &&
          !Array.isArray(existing[field])
        ) {
          const existingObj = existing[field] as Record<string, unknown>;
          if (
            typeof existingObj['documentId'] === 'string' &&
            existingObj['documentId'].length > 0
          ) {
            storedDocId = existingObj['documentId'];
          }
          if (typeof existingObj['id'] === 'number' && Number.isFinite(existingObj['id'])) {
            storedRowId = String(existingObj['id']);
          } else if (typeof existingObj['id'] === 'string' && existingObj['id'].length > 0) {
            storedRowId = existingObj['id'];
          }
        } else {
          const storedRef = extractStrapiRelationRef(existing[field]);
          if (storedRef?.kind === 'documentId') storedDocId = storedRef.value;
          if (storedRef?.kind === 'id') storedRowId = String(storedRef.value);
        }
        let matched = false;
        for (const item of disconnectItems) {
          const ref = extractStrapiRelationRef(item);
          if (!ref) continue;
          if (ref.kind === 'documentId') {
            if (storedDocId !== null && ref.value === storedDocId) {
              matched = true;
              break;
            }
          } else if (storedRowId !== null && String(ref.value) === storedRowId) {
            matched = true;
            break;
          } else if (lookup.resolveDocumentId && storedDocId !== null) {
            const resolved = await lookup.resolveDocumentId(targetUid, ref.value);
            if (resolved !== null && resolved === storedDocId) {
              matched = true;
              break;
            }
          }
        }
        if (!matched) {
          merged[field] = existing[field];
        }
      }
    }
  }
  return merged;
}

/**
 * One public calendar per channel, and one channel per calendar.
 *
 * The app shows a calendar's events under its channel and in the channel's
 * colour, so a second calendar on the same channel has nowhere to go. Strapi's
 * own one-to-one relation would quietly move the link away from the calendar
 * that held it; this guard refuses the write instead and names the existing
 * assignment, so the editor decides which one stays.
 */
export function createCalendarChannelGuard(lookup: CalendarChannelLookup) {
  return async function calendarChannelGuard<T>(
    context: GuardContext,
    next: () => Promise<T>,
  ): Promise<T> {
    const relevant =
      [CHANNEL_UID, PUBLIC_CALENDAR_UID].includes(context.uid) &&
      ['create', 'update', 'clone', 'publish', 'unpublish', 'delete', 'discardDraft'].includes(
        context.action,
      );
    if (!relevant) return next();
    const run = async () => {
      const needsDrafts =
        (context.action === 'publish' || context.action === 'clone') &&
        context.params.documentId &&
        lookup.draftRelations;
      const drafts = needsDrafts
        ? await lookup.draftRelations!(context.uid, context.params.documentId!)
        : [];
      const patch =
        context.params.data &&
        typeof context.params.data === 'object' &&
        !Array.isArray(context.params.data)
          ? (context.params.data as Record<string, unknown>)
          : null;
      const payloads =
        context.action === 'clone'
          ? drafts.length
            ? await Promise.all(drafts.map((d) => mergeCloneRelations(d, patch, lookup)))
            : [patch]
          : drafts.length
            ? drafts
            : [context.params.data];
      for (const data of payloads) {
        if (
          (context.action === 'create' ||
            context.action === 'update' ||
            context.action === 'clone' ||
            context.action === 'publish') &&
          data &&
          typeof data === 'object' &&
          !Array.isArray(data)
        ) {
          const record = data as Record<string, unknown>;
          // A clone creates a brand-new document, so even the source document's
          // own assignment is a conflict unless explicitly cleared in `data`.
          const self = context.action === 'clone' ? undefined : context.params.documentId;

          if (context.uid === PUBLIC_CALENDAR_UID) {
            for (const channel of relationRefs(record['channel'])) {
              const taken = await lookup.calendarOfChannel(channel);
              for (const owner of Array.isArray(taken) ? taken : taken ? [taken] : []) {
                if (owner.documentId !== self) {
                  throw new errors.ValidationError(
                    `This channel already has the public calendar "${owner.name ?? owner.documentId}". ` +
                      'A channel can have only one calendar: remove it there first.',
                  );
                }
              }
            }
          }

          if (context.uid === CHANNEL_UID) {
            for (const calendar of relationRefs(record['publicCalendar'])) {
              const taken = await lookup.channelOfCalendar(calendar);
              for (const owner of Array.isArray(taken) ? taken : taken ? [taken] : []) {
                if (owner.documentId !== self) {
                  throw new errors.ValidationError(
                    `This public calendar already belongs to the channel "${owner.name ?? owner.documentId}". ` +
                      'A calendar can belong to only one channel: remove it there first.',
                  );
                }
              }
            }
          }
        }
      }
      return next();
    };
    return lookup.transaction ? lookup.transaction(run) : run();
  };
}

/** The documents a relation payload connects; a disconnect names none. */
function relationRefs(value: unknown): Array<string | number> {
  return toRelationItems(value)
    .map((item) => extractStrapiRelationRef(item)?.value ?? null)
    .filter((ref): ref is string | number => ref !== null);
}

/** Reads the assignment through Strapi's document service. */
export function strapiCalendarChannelLookup(strapi: Core.Strapi): CalendarChannelLookup {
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

  async function linked(
    uid: typeof CHANNEL_UID | typeof PUBLIC_CALENDAR_UID,
    ref: string | number,
    field: 'publicCalendar' | 'channel',
  ): Promise<LinkedDocument | LinkedDocument[] | null> {
    const documentId = await documentIdOf(uid, ref);
    if (!documentId) return null;
    const documents = await Promise.all(
      (['draft', 'published'] as const).map((status) =>
        strapi.documents(uid).findMany({
          filters: { documentId },
          locale: '*',
          status,
          populate: { [field]: { fields: ['name'] } },
        } as never),
      ),
    );
    return documents.flat().flatMap((document) => {
      const other = (document as Record<string, unknown>)[field] as
        { documentId?: string; name?: string } | null | undefined;
      return other?.documentId ? [{ documentId: other.documentId, name: other.name ?? null }] : [];
    });
  }

  return {
    async transaction(work) {
      // Calendar/channel edits are rare. One transaction-scoped lock prevents
      // two editors from both observing a free one-to-one relation and stealing it.
      return strapi.db.transaction(async ({ trx }) => {
        await trx.raw('SELECT pg_advisory_xact_lock(?)', [1_926_110_516]);
        return work();
      });
    },
    async draftRelations(uid, documentId) {
      return (await strapi.documents(uid as typeof CHANNEL_UID).findMany({
        filters: { documentId },
        locale: '*',
        status: 'draft',
        populate: uid === CHANNEL_UID ? ['publicCalendar'] : ['channel'],
      } as never)) as unknown as Record<string, unknown>[];
    },
    resolveDocumentId: documentIdOf,
    calendarOfChannel: (channel) => linked(CHANNEL_UID, channel, 'publicCalendar'),
    channelOfCalendar: (calendar) => linked(PUBLIC_CALENDAR_UID, calendar, 'channel'),
  };
}
