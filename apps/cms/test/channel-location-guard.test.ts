// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  ChannelLocationLookup,
  LinkedState,
  createChannelLocationGuard,
  strapiChannelLocationLookup,
} from '../src/editorial/channel-location-guard';
import {
  CHANNEL_UID,
  LOCATION_UID,
  POST_UID,
  PUBLIC_CALENDAR_UID,
} from '../src/editorial/post-guard';

/**
 * Fictional demo documents, all draft state:
 *
 *   loc-a "Demo-Ort A", loc-b "Demo-Ort B"
 *   ch-a   (loc-a)  ↔ cal-a (loc-a)     consistent pair
 *   ch-old (none)   ↔ cal-old (none)    pair from before locations existed
 *   ch-half (loc-a) ↔ cal-half (none)   pair halfway through being assigned
 *   ch-free-a (loc-a), ch-free-b (loc-b), ch-free-none (none)  without calendar
 *   cal-free-a (loc-a), cal-free-b (loc-b), cal-free-none (none) without channel
 */
const locations = {
  'loc-a': { documentId: 'loc-a', name: 'Demo-Ort A' },
  'loc-b': { documentId: 'loc-b', name: 'Demo-Ort B' },
};
type LocationId = keyof typeof locations;

const channels: Record<string, [LocationId | null, string | null]> = {
  'ch-a': ['loc-a', 'cal-a'],
  'ch-old': [null, 'cal-old'],
  'ch-half': ['loc-a', 'cal-half'],
  'ch-free-a': ['loc-a', null],
  'ch-free-b': ['loc-b', null],
  'ch-free-none': [null, null],
};
const calendars: Record<string, [LocationId | null, string | null]> = {
  'cal-a': ['loc-a', 'ch-a'],
  'cal-old': [null, 'ch-old'],
  'cal-half': [null, 'ch-half'],
  'cal-free-a': ['loc-a', null],
  'cal-free-b': ['loc-b', null],
  'cal-free-none': [null, null],
};

function side(table: typeof channels, id: string) {
  const [location] = table[id];
  return { documentId: id, name: `Demo ${id}`, location: location ? locations[location] : null };
}

const lookup: ChannelLocationLookup = {
  async state(uid, ref): Promise<LinkedState | null> {
    const [own, other] = uid === CHANNEL_UID ? [channels, calendars] : [calendars, channels];
    const id = String(ref);
    if (!own[id]) return null;
    const partner = own[id][1];
    return { ...side(own, id), partner: partner ? side(other, partner) : null };
  },
  async location(ref) {
    return locations[String(ref) as LocationId] ?? null;
  },
};

async function run(
  uid: string,
  documentId: string | undefined,
  data: Record<string, unknown>,
): Promise<boolean> {
  let calledNext = false;
  await createChannelLocationGuard(lookup)(
    { uid, action: documentId ? 'update' : 'create', params: { documentId, data } },
    async () => {
      calledNext = true;
    },
  );
  return calledNext;
}

const missing = (error: Error) =>
  error.name === 'ValidationError' && /denselben Standort/.test(error.message);
const different = (error: Error) =>
  error.name === 'ValidationError' &&
  /Demo-Ort A/.test(error.message) &&
  /Demo-Ort B/.test(error.message);

test('linking a calendar and a channel with the same location passes', async () => {
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-free-a', { channel: 'ch-free-a' }), true);
  assert.equal(
    await run(CHANNEL_UID, 'ch-free-b', {
      publicCalendar: { connect: [{ documentId: 'cal-free-b' }], disconnect: [] },
    }),
    true,
  );
});

test('linking a calendar and a channel with different locations is refused', async () => {
  for (const channel of [
    'ch-free-b',
    { documentId: 'ch-free-b' },
    { connect: [{ documentId: 'ch-free-b', locale: 'de' }] },
    { set: [{ documentId: 'ch-free-b' }] },
  ]) {
    await assert.rejects(
      run(PUBLIC_CALENDAR_UID, 'cal-free-a', { channel }),
      different,
      `rejected for ${JSON.stringify(channel)}`,
    );
  }
  await assert.rejects(run(CHANNEL_UID, 'ch-free-a', { publicCalendar: 'cal-free-b' }), different);
});

test('linking is refused while the channel, the calendar or both have no location', async () => {
  await assert.rejects(
    run(PUBLIC_CALENDAR_UID, 'cal-free-a', { channel: 'ch-free-none' }),
    missing,
  );
  await assert.rejects(
    run(PUBLIC_CALENDAR_UID, 'cal-free-none', { channel: 'ch-free-a' }),
    missing,
  );
  await assert.rejects(
    run(CHANNEL_UID, 'ch-free-none', { publicCalendar: 'cal-free-none' }),
    missing,
  );
  await assert.rejects(
    run(CHANNEL_UID, undefined, { name: 'Neu', publicCalendar: 'cal-free-a' }),
    missing,
    'a new channel without location cannot take a calendar',
  );
});

test('a location set in the same write counts for the new link', async () => {
  assert.equal(
    await run(PUBLIC_CALENDAR_UID, 'cal-free-none', {
      location: { connect: [{ documentId: 'loc-a' }] },
      channel: 'ch-free-a',
    }),
    true,
  );
  assert.equal(
    await run(CHANNEL_UID, undefined, {
      name: 'Neu',
      location: 'loc-b',
      publicCalendar: 'cal-free-b',
    }),
    true,
  );
  await assert.rejects(
    run(CHANNEL_UID, 'ch-free-a', { location: 'loc-b', publicCalendar: 'cal-free-a' }),
    different,
  );
  await assert.rejects(
    run(CHANNEL_UID, 'ch-free-a', { location: null, publicCalendar: 'cal-free-a' }),
    missing,
  );
});

test('a linked channel or calendar cannot move to a location its partner does not have', async () => {
  await assert.rejects(run(CHANNEL_UID, 'ch-a', { location: 'loc-b' }), different);
  await assert.rejects(
    run(PUBLIC_CALENDAR_UID, 'cal-a', { location: { connect: [{ documentId: 'loc-b' }] } }),
    different,
  );
  await assert.rejects(run(PUBLIC_CALENDAR_UID, 'cal-half', { location: 'loc-b' }), different);
});

test('existing pairs can be given their location one side after the other', async () => {
  assert.equal(await run(CHANNEL_UID, 'ch-old', { location: 'loc-b' }), true);
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-old', { location: 'loc-a' }), true);
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-half', { location: 'loc-a' }), true);
  assert.equal(await run(CHANNEL_UID, 'ch-a', { location: 'loc-a' }), true);
});

test('unrelated edits of pairs without location stay possible', async () => {
  assert.equal(await run(CHANNEL_UID, 'ch-old', { name: 'Neu' }), true);
  assert.equal(
    await run(CHANNEL_UID, 'ch-old', { publicCalendar: { connect: [], disconnect: [] } }),
    true,
  );
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-old', { channel: 'ch-old' }), true);
  assert.equal(await run(POST_UID, undefined, { channel: 'ch-free-b' }), true);
});

test('unlinking, and changing location together with unlinking, pass', async () => {
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-a', { channel: null }), true);
  assert.equal(
    await run(CHANNEL_UID, 'ch-a', {
      location: 'loc-b',
      publicCalendar: { disconnect: [{ documentId: 'cal-a' }] },
    }),
    true,
  );
});

test('assigning channels or calendars from the location side follows the same rule', async () => {
  assert.equal(
    await run(LOCATION_UID, 'loc-a', { channels: { connect: [{ documentId: 'ch-old' }] } }),
    true,
  );
  assert.equal(await run(LOCATION_UID, 'loc-a', { calendars: [{ documentId: 'cal-half' }] }), true);
  await assert.rejects(
    run(LOCATION_UID, 'loc-b', { calendars: { connect: [{ documentId: 'cal-half' }] } }),
    different,
  );
  await assert.rejects(
    run(LOCATION_UID, 'loc-b', { channels: { set: [{ documentId: 'ch-a' }] } }),
    different,
  );
  assert.equal(
    await run(LOCATION_UID, 'loc-b', {
      channels: { connect: [{ documentId: 'ch-a' }] },
      calendars: { connect: [{ documentId: 'cal-a' }] },
    }),
    true,
    'moving a whole pair at once keeps it consistent',
  );
  await assert.rejects(
    run(LOCATION_UID, undefined, { name: 'Neu', channels: ['ch-a'] }),
    (error: Error) => error.name === 'ValidationError' && /Demo-Ort A/.test(error.message),
  );
  assert.equal(
    await run(LOCATION_UID, 'loc-a', { channels: { disconnect: [{ documentId: 'ch-a' }] } }),
    true,
  );
});

test('validation and writing run in one transaction', async () => {
  let inTransaction = false;
  const guard = createChannelLocationGuard({
    ...lookup,
    async transaction(work) {
      inTransaction = true;
      try {
        return await work();
      } finally {
        inTransaction = false;
      }
    },
    async state(uid, ref) {
      assert.equal(inTransaction, true);
      return lookup.state(uid, ref);
    },
  });
  await assert.rejects(
    guard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: { documentId: 'ch-a', data: { location: 'loc-b' } },
      },
      async () => {
        throw new Error('Conflict must be refused before the write');
      },
    ),
    different,
  );
  assert.equal(inTransaction, false);
});

test('scalar wrappers and combined {connect: [], set: [...]} cannot bypass location consistency', async () => {
  for (const channel of [
    { connect: 'ch-free-b' },
    { connect: { documentId: 'ch-free-b' } },
    { set: 'ch-free-b' },
    { connect: [], set: [{ documentId: 'ch-free-b' }] },
  ]) {
    await assert.rejects(run(PUBLIC_CALENDAR_UID, 'cal-free-a', { channel }), different);
  }
  await assert.rejects(
    run(LOCATION_UID, 'loc-b', { channels: { connect: [], set: [{ documentId: 'ch-a' }] } }),
    different,
  );
});

test('publish refuses a draft whose location diverges from the published partner', async () => {
  const guard = createChannelLocationGuard({
    ...lookup,
    async state(uid, ref) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return {
          documentId: 'ch-a',
          name: 'Demo ch-a',
          location: locations['loc-b'],
          partner: { documentId: 'cal-a', name: 'Demo cal-a', location: null },
        };
      }
      return lookup.state(uid, ref);
    },
    async publishedState(uid, ref) {
      if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-a') {
        return {
          documentId: 'cal-a',
          name: 'Demo cal-a',
          location: locations['loc-a'],
          partner: { documentId: 'ch-a', name: 'Demo ch-a', location: locations['loc-a'] },
        };
      }
      return null;
    },
  });
  await assert.rejects(
    guard({ uid: CHANNEL_UID, action: 'publish', params: { documentId: 'ch-a' } }, async () => {}),
    different,
  );
});

test('discardDraft refuses restoring a published location that conflicts with the partner draft', async () => {
  const guard = createChannelLocationGuard({
    ...lookup,
    async state(uid, ref) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return {
          documentId: 'ch-a',
          name: 'Demo ch-a',
          location: locations['loc-b'],
          partner: { documentId: 'cal-a', name: 'Demo cal-a', location: null },
        };
      }
      return lookup.state(uid, ref);
    },
    async publishedState(uid, ref) {
      if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-a') {
        return {
          documentId: 'cal-a',
          name: 'Demo cal-a',
          location: locations['loc-a'],
          partner: { documentId: 'ch-a', name: 'Demo ch-a', location: locations['loc-a'] },
        };
      }
      return null;
    },
  });
  await assert.rejects(
    guard(
      { uid: PUBLIC_CALENDAR_UID, action: 'discardDraft', params: { documentId: 'cal-a' } },
      async () => {},
    ),
    different,
  );
});

test('clone validates conflicting location overrides against the cloned partner', async () => {
  await assert.rejects(
    createChannelLocationGuard(lookup)(
      {
        uid: CHANNEL_UID,
        action: 'clone',
        params: { documentId: 'ch-a', data: { location: 'loc-b' } },
      },
      async () => {},
    ),
    different,
  );
});

test('unmatched disconnect on update cannot bypass location consistency, while matching disconnect unlinks', async () => {
  await assert.rejects(
    run(CHANNEL_UID, 'ch-a', {
      location: 'loc-b',
      publicCalendar: { disconnect: [{ id: 999999 }] },
    }),
    different,
  );
  await assert.doesNotReject(
    run(CHANNEL_UID, 'ch-a', {
      location: 'loc-b',
      publicCalendar: { disconnect: [{ documentId: 'cal-a' }] },
    }),
  );
});

test('multi-locale channels and calendars inspect the target locale and all locales on location writes', async () => {
  const deState = {
    documentId: 'ch-a',
    name: 'Demo ch-a',
    location: locations['loc-a'],
    partner: { documentId: 'cal-a', name: 'Demo cal-a', location: locations['loc-a'] },
  };
  const enState = {
    documentId: 'ch-a',
    name: 'Demo ch-a EN',
    location: null,
    partner: null,
  };
  const guard = createChannelLocationGuard({
    async state(uid, ref, locale) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return locale === 'en' ? enState : deState;
      }
      return lookup.state(uid, ref);
    },
    async states(uid, ref) {
      // Simulate PostgreSQL MVCC returning the unlinked en row before de.
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return [enState, deState];
      }
      const single = await lookup.state(uid, ref);
      return single ? [single] : [];
    },
    location: lookup.location,
  });

  await assert.rejects(
    guard(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: { documentId: 'loc-b', data: { channels: { connect: ['ch-a'] } } },
      },
      async () => {},
    ),
    different,
  );

  const conflictDe = { ...deState, location: locations['loc-b'] };
  const publishGuard = createChannelLocationGuard({
    async state(uid, ref, locale) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return locale === 'en' ? enState : conflictDe;
      }
      return lookup.state(uid, ref);
    },
    async states(uid, ref) {
      if (uid === CHANNEL_UID && ref === 'ch-a') return [enState, conflictDe];
      const single = await lookup.state(uid, ref);
      return single ? [single] : [];
    },
    location: lookup.location,
  });
  await assert.rejects(
    publishGuard(
      {
        uid: CHANNEL_UID,
        action: 'publish',
        params: { documentId: 'ch-a', locale: '*' },
      },
      async () => {},
    ),
    different,
  );
});

test('set takes precedence over connect and multi-item connect validates every item', async () => {
  // In Strapi toAssocs, truthy set overrides and discards connect.
  await assert.rejects(
    run(CHANNEL_UID, 'ch-a', {
      location: { set: [{ documentId: 'loc-b' }], connect: [{ documentId: 'loc-a' }] },
    }),
    different,
  );
  await assert.rejects(
    run(CHANNEL_UID, 'ch-free-a', {
      publicCalendar: {
        set: [{ documentId: 'cal-free-b' }],
        connect: [{ documentId: 'cal-free-a' }],
      },
    }),
    different,
  );

  // Location write: calendars { set: [], connect: ['cal-a'] } clears calendars
  // rather than connecting cal-a, so cal-a is NOT moving together with ch-a.
  await assert.rejects(
    run(LOCATION_UID, 'loc-b', {
      channels: { set: [{ documentId: 'ch-a' }] },
      calendars: { set: [], connect: [{ documentId: 'cal-a' }] },
    }),
    different,
  );

  // Multi-item connect on x-to-one keeps the first item in Strapi; every ref must be validated.
  await assert.rejects(
    run(CHANNEL_UID, 'ch-a', {
      location: { connect: [{ documentId: 'loc-b' }, { documentId: 'loc-a' }] },
    }),
    different,
  );
  await assert.rejects(
    run(CHANNEL_UID, 'ch-free-a', {
      publicCalendar: { connect: [{ documentId: 'cal-free-b' }, { documentId: 'cal-free-a' }] },
    }),
    different,
  );
});

test('numeric row ids resolve exact DB rows and only disconnect the matching rowId', async () => {
  // 1. Numeric disconnect with another row id of the same documentId must NOT unlink.
  const guardWithRowIds = createChannelLocationGuard({
    async state(uid, ref) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return {
          documentId: 'ch-a',
          rowId: 10,
          name: 'Demo ch-a',
          location: locations['loc-a'],
          partner: {
            documentId: 'cal-a',
            rowId: 20,
            name: 'Demo cal-a',
            location: locations['loc-a'],
          },
        };
      }
      if (uid === PUBLIC_CALENDAR_UID && (ref === 25 || ref === '25')) {
        return {
          documentId: 'cal-a',
          rowId: 25,
          name: 'Demo cal-a (published row)',
          location: locations['loc-a'],
          partner: null,
        };
      }
      return lookup.state(uid, ref);
    },
    location: lookup.location,
  });

  await assert.rejects(
    guardWithRowIds(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-a',
          locale: 'de',
          data: { location: 'loc-b', publicCalendar: { disconnect: [{ id: 25 }] } },
        },
      },
      async () => {},
    ),
    different,
  );

  await assert.doesNotReject(
    guardWithRowIds(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-a',
          locale: 'de',
          data: { location: 'loc-b', publicCalendar: { disconnect: [{ id: 20 }] } },
        },
      },
      async () => {},
    ),
  );

  // 2. strapiChannelLocationLookup.state(uid, numericId, 'en') reads exact row id=20 (de, loc-b)
  // rather than mapping to documentId + locale='en' (which has loc-a or does not exist).
  const fakeStrapi = {
    db: {
      transaction: async <T>(work: (ctx: { trx: { raw: () => Promise<void> } }) => Promise<T>) =>
        work({ trx: { raw: async () => {} } }),
      query: (uid: string) => ({
        findOne: async ({ where }: { where: { id: number } }) => {
          if (uid === PUBLIC_CALENDAR_UID && where.id === 20) {
            return {
              id: 20,
              documentId: 'cal-a',
              name: 'Demo cal-a DE',
              locale: 'de',
              publishedAt: null,
              location: locations['loc-b'],
              channel: null,
            };
          }
          return null;
        },
      }),
    },
    documents: (uid: string) => ({
      findMany: async ({
        filters,
        locale,
      }: {
        filters: { documentId: string };
        locale: string;
      }) => {
        if (uid === CHANNEL_UID && filters.documentId === 'ch-en' && locale === 'en') {
          return [
            {
              id: 30,
              documentId: 'ch-en',
              name: 'Demo ch-en',
              locale: 'en',
              location: locations['loc-a'],
              publicCalendar: null,
            },
          ];
        }
        // Suppose cal-a has no en row (or has loc-a in en): documents() must not hide row id=20's loc-b!
        if (uid === PUBLIC_CALENDAR_UID && filters.documentId === 'cal-a' && locale === 'en') {
          return [];
        }
        return [];
      },
      findOne: async () => null,
    }),
  } as never;

  const strapiGuard = createChannelLocationGuard(strapiChannelLocationLookup(fakeStrapi));
  await assert.rejects(
    strapiGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-en',
          locale: 'en',
          data: { publicCalendar: 20 },
        },
      },
      async () => {},
    ),
    different,
  );
});

test('inline status=published on update/create and location writes enforce published partner consistency', async () => {
  const publishConflictLookup: ChannelLocationLookup = {
    ...lookup,
    async state(uid, ref) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return {
          documentId: 'ch-a',
          name: 'Demo ch-a',
          location: locations['loc-b'],
          partner: { documentId: 'cal-a', name: 'Demo cal-a', location: null },
        };
      }
      return lookup.state(uid, ref);
    },
    async publishedState(uid, ref) {
      if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-a') {
        return {
          documentId: 'cal-a',
          name: 'Demo cal-a',
          location: locations['loc-a'],
          partner: { documentId: 'ch-a', name: 'Demo ch-a', location: locations['loc-a'] },
        };
      }
      return null;
    },
  };

  // Inline update with status: 'published' and unchanged location/partner must reject.
  await assert.rejects(
    createChannelLocationGuard(publishConflictLookup)(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-a',
          status: 'published',
          data: { name: 'Demo ch-a' },
        },
      },
      async () => {},
    ),
    different,
  );

  // Location write connects both draft and published rows: an unlinked draft must
  // not hide a published channel row that is still linked to a published calendar at loc-a.
  const locationPublishedLookup: ChannelLocationLookup = {
    async state(uid, ref) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return {
          documentId: 'ch-a',
          name: 'Demo ch-a',
          location: locations['loc-a'],
          partner: null,
        };
      }
      return lookup.state(uid, ref);
    },
    async states(uid, ref) {
      const one = await locationPublishedLookup.state(uid, ref);
      return one ? [one] : [];
    },
    async publishedStates(uid, ref) {
      if (uid === CHANNEL_UID && ref === 'ch-a') {
        return [
          {
            documentId: 'ch-a',
            name: 'Demo ch-a',
            location: locations['loc-a'],
            partner: { documentId: 'cal-a', name: 'Demo cal-a', location: locations['loc-a'] },
          },
        ];
      }
      return [];
    },
    location: lookup.location,
  };

  await assert.rejects(
    createChannelLocationGuard(locationPublishedLookup)(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: {
          documentId: 'loc-b',
          data: { channels: { connect: [{ documentId: 'ch-a' }] } },
        },
      },
      async () => {},
    ),
    different,
  );
});

test('empty documentId falls back to numeric id, linked writes ignore status/locale spoofs, and location writes enforce target status/locale', async () => {
  // F1: { documentId: '', id: 20 } must resolve numeric id 20 rather than empty string ''.
  const emptyDocIdGuard = createChannelLocationGuard({
    async state(uid, ref) {
      if (uid === PUBLIC_CALENDAR_UID && ref === 20) {
        return {
          documentId: 'cal-free-b',
          rowId: 20,
          name: 'Demo cal-free-b',
          location: locations['loc-b'],
          partner: null,
        };
      }
      return lookup.state(uid, ref);
    },
    location: lookup.location,
  });
  await assert.rejects(
    emptyDocIdGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-free-a',
          data: { publicCalendar: { documentId: '', id: 20 } },
        },
      },
      async () => {},
    ),
    different,
  );

  // F2: Channel/calendar linked writes ignore relation.status and relation.locale (Strapi dp.js/i18n.js).
  const spoofLookup: ChannelLocationLookup = {
    async state(uid, ref, locale) {
      if (uid === CHANNEL_UID && ref === 'ch-free-a') {
        return {
          documentId: 'ch-free-a',
          locale: 'de',
          name: 'Demo ch-free-a',
          location: locations['loc-a'],
          partner: null,
        };
      }
      if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-spoof') {
        // Draft in `de` is at loc-b, whereas `en` draft is at loc-a.
        if (locale === 'en') {
          return {
            documentId: 'cal-spoof',
            locale: 'en',
            name: 'Demo cal-spoof EN',
            location: locations['loc-a'],
            partner: null,
          };
        }
        return {
          documentId: 'cal-spoof',
          locale: 'de',
          name: 'Demo cal-spoof DE',
          location: locations['loc-b'],
          partner: null,
        };
      }
      return lookup.state(uid, ref, locale);
    },
    async publishedState(uid, ref) {
      if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-spoof') {
        // Published row is still at loc-a, while draft moved to loc-b.
        return {
          documentId: 'cal-spoof',
          locale: 'de',
          name: 'Demo cal-spoof PUB',
          location: locations['loc-a'],
          partner: null,
        };
      }
      return null;
    },
    location: lookup.location,
  };
  const spoofGuard = createChannelLocationGuard(spoofLookup);
  await assert.rejects(
    spoofGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-free-a',
          locale: 'de',
          data: { publicCalendar: { documentId: 'cal-spoof', status: 'published' } },
        },
      },
      async () => {},
    ),
    different,
  );
  await assert.rejects(
    spoofGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-free-a',
          locale: 'de',
          data: { publicCalendar: { documentId: 'cal-spoof', locale: 'en' } },
        },
      },
      async () => {},
    ),
    different,
  );

  // F3: Location writes must honor target.status and target.locale so status-split and locale-split moves are refused.
  const splitLookup: ChannelLocationLookup = {
    async state(uid, ref, locale) {
      const loc = locale ?? 'de';
      if (uid === CHANNEL_UID && ref === 'ch-a' && loc === 'de') {
        return {
          documentId: 'ch-a',
          locale: 'de',
          name: 'Demo ch-a',
          location: locations['loc-a'],
          partner: { documentId: 'cal-a', name: 'Demo cal-a', location: locations['loc-a'] },
        };
      }
      if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-a') {
        return {
          documentId: 'cal-a',
          locale: loc,
          name: `Demo cal-a ${loc}`,
          location: locations['loc-a'],
          partner:
            loc === 'de'
              ? { documentId: 'ch-a', name: 'Demo ch-a', location: locations['loc-a'] }
              : null,
        };
      }
      return null;
    },
    async states(uid, ref, locale) {
      if (locale === '*') {
        if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-a') {
          return [
            (await splitLookup.state(uid, ref, 'de'))!,
            (await splitLookup.state(uid, ref, 'en'))!,
          ];
        }
        const one = await splitLookup.state(uid, ref, 'de');
        return one ? [one] : [];
      }
      const one = await splitLookup.state(uid, ref, typeof locale === 'string' ? locale : 'de');
      return one ? [one] : [];
    },
    async publishedState(uid, ref, locale) {
      return splitLookup.state(uid, ref, locale);
    },
    async publishedStates(uid, ref, locale) {
      return splitLookup.states!(uid, ref, locale);
    },
    location: lookup.location,
  };
  const splitGuard = createChannelLocationGuard(splitLookup);

  // Status split: ch-a moves draft+published, cal-a moves ONLY draft -> published pair splits!
  await assert.rejects(
    splitGuard(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: {
          documentId: 'loc-b',
          data: {
            channels: { connect: [{ documentId: 'ch-a' }] },
            calendars: { connect: [{ documentId: 'cal-a', status: 'draft' }] },
          },
        },
      },
      async () => {},
    ),
    different,
  );

  // Locale split: ch-a moves `de`, cal-a moves `en` -> `de` pair splits!
  await assert.rejects(
    splitGuard(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: {
          documentId: 'loc-b',
          data: {
            channels: { connect: [{ documentId: 'ch-a', locale: 'de' }] },
            calendars: { connect: [{ documentId: 'cal-a', locale: 'en' }] },
          },
        },
      },
      async () => {},
    ),
    different,
  );
});

test('clone clearing location via { set: null } or disconnect refuses linking a calendar', async () => {
  for (const locationOverride of [{ set: null }, { disconnect: [{ documentId: 'loc-b' }] }]) {
    await assert.rejects(
      createChannelLocationGuard(lookup)(
        {
          uid: CHANNEL_UID,
          action: 'clone',
          params: {
            documentId: 'ch-free-a',
            locale: 'de',
            data: {
              name: 'Cloned channel',
              slug: 'cloned-channel',
              location: locationOverride,
              publicCalendar: 'cal-free-a',
            },
          },
        },
        async () => {},
      ),
      missing,
      `rejected clone with location=${JSON.stringify(locationOverride)}`,
    );
  }
});

test('location clone enforces linked-pair consistency and null relation arrays cannot bypass location checks', async () => {
  // Finding 1: Cloning a Location with channels.connect moves the channel to a brand new location (self = null),
  // splitting an existing ch-a <-> cal-a pair on loc-a.
  await assert.rejects(
    createChannelLocationGuard(lookup)(
      {
        uid: LOCATION_UID,
        action: 'clone',
        params: {
          documentId: 'loc-a',
          data: {
            name: 'Cloned Location',
            slug: 'cloned-location',
            channels: { connect: [{ documentId: 'ch-a' }] },
          },
        },
      },
      async () => {},
    ),
    (error: Error) => error.name === 'ValidationError' && /Demo-Ort A/.test(error.message),
  );

  // Finding 3: Null/falsy items in array or set/connect wrappers clear location in Strapi.
  for (const locationOverride of [[null], { set: [null] }, ['loc-a', null]]) {
    await assert.rejects(
      run(CHANNEL_UID, 'ch-free-a', {
        location: locationOverride,
        publicCalendar: 'cal-free-a',
      }),
      missing,
      `rejected update with location=${JSON.stringify(locationOverride)}`,
    );
  }
  await assert.rejects(
    createChannelLocationGuard(lookup)(
      {
        uid: CHANNEL_UID,
        action: 'clone',
        params: {
          documentId: 'ch-free-a',
          locale: 'de',
          data: {
            name: 'Cloned channel',
            slug: 'cloned-channel',
            location: { connect: [null] },
            publicCalendar: 'cal-free-a',
          },
        },
      },
      async () => {},
    ),
    missing,
  );
});

test('non-wrapper empty objects on clone and non-string truthy status/locale on location writes cannot bypass consistency', async () => {
  // Round-8 Finding 1: {}, { foo: 1 }, { documentId: '' } preserve source relations via _.merge on clone.
  for (const noOpObj of [{}, { foo: 1 }, { documentId: '' }]) {
    await assert.rejects(
      createChannelLocationGuard(lookup)(
        {
          uid: CHANNEL_UID,
          action: 'clone',
          params: {
            documentId: 'ch-a',
            locale: 'de',
            data: {
              name: 'Cloned channel',
              slug: 'cloned-channel',
              location: 'loc-b',
              publicCalendar: noOpObj,
            },
          },
        },
        async () => {},
      ),
      different,
      `rejected clone moving ch-a to loc-b with publicCalendar=${JSON.stringify(noOpObj)}`,
    );
  }

  // Round-8 Finding 2: non-string truthy status (e.g. 1 / true) restricts Strapi dp.js to draft only,
  // and non-string truthy locale (e.g. 1) prevents default-locale fallback -> must refuse splitting pairs.
  const splitLookup: ChannelLocationLookup = {
    async state(uid, ref, locale) {
      const loc = locale ?? 'de';
      if (uid === CHANNEL_UID && ref === 'ch-a' && loc === 'de') {
        return {
          documentId: 'ch-a',
          locale: 'de',
          name: 'Demo ch-a',
          location: locations['loc-a'],
          partner: { documentId: 'cal-a', name: 'Demo cal-a', location: locations['loc-a'] },
        };
      }
      if (uid === PUBLIC_CALENDAR_UID && ref === 'cal-a' && loc === 'de') {
        return {
          documentId: 'cal-a',
          locale: 'de',
          name: 'Demo cal-a',
          location: locations['loc-a'],
          partner: { documentId: 'ch-a', name: 'Demo ch-a', location: locations['loc-a'] },
        };
      }
      return null;
    },
    async states(uid, ref, locale) {
      const one = await splitLookup.state(
        uid,
        ref,
        typeof locale === 'string' && locale !== '*' ? locale : 'de',
      );
      return one ? [one] : [];
    },
    async publishedState(uid, ref, locale) {
      return splitLookup.state(uid, ref, locale);
    },
    async publishedStates(uid, ref, locale) {
      return splitLookup.states!(uid, ref, locale);
    },
    location: lookup.location,
  };
  const splitGuard = createChannelLocationGuard(splitLookup);

  for (const truthyStatus of [1, true]) {
    await assert.rejects(
      splitGuard(
        {
          uid: LOCATION_UID,
          action: 'update',
          params: {
            documentId: 'loc-b',
            data: {
              channels: { connect: [{ documentId: 'ch-a' }] },
              calendars: { connect: [{ documentId: 'cal-a', status: truthyStatus }] },
            },
          },
        },
        async () => {},
      ),
      different,
      `rejected status split with status=${String(truthyStatus)}`,
    );
  }

  await assert.rejects(
    splitGuard(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: {
          documentId: 'loc-b',
          data: {
            channels: { connect: [{ documentId: 'ch-a' }] },
            calendars: { connect: [{ documentId: 'cal-a', locale: 1 }] },
          },
        },
      },
      async () => {},
    ),
    different,
  );

  // Round-9 Finding 6: array locale ['de'] matches 'de' in Strapi SQL IN ('de') and must be enforced;
  // other non-string truthy locales (e.g. ['de', 'en'] or 1) must fail closed.
  await assert.rejects(
    splitGuard(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: {
          documentId: 'loc-b',
          data: {
            channels: { connect: [{ documentId: 'ch-a', locale: ['de'] }] },
          },
        },
      },
      async () => {},
    ),
    different,
  );
  await assert.rejects(
    splitGuard(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: {
          documentId: 'loc-b',
          data: {
            channels: { connect: [{ documentId: 'ch-a', locale: ['de', 'en'] }] },
          },
        },
      },
      async () => {},
    ),
    (error: Error) => error.name === 'ValidationError',
  );

  // Round-9 Finding 5 + Round-11 Finding 1: Location clone with non-wrapper array/object
  // or polluted op wrappers (e.g. { 0: { id: 99 }, connect: [] }) merges source arrays
  // in Strapi _.merge and must be rejected.
  for (const invalidCloneRel of [
    {},
    [],
    [null],
    [{ documentId: 'ch-free-a' }],
    { 0: { id: 99 }, connect: [] },
    { 0: { id: 200 }, disconnect: [] },
    { 0: { id: 99 }, connect: null },
  ]) {
    await assert.rejects(
      createChannelLocationGuard(lookup)(
        {
          uid: LOCATION_UID,
          action: 'clone',
          params: {
            documentId: 'loc-a',
            data: { name: 'Cloned', slug: 'cloned', channels: invalidCloneRel },
          },
        },
        async () => {},
      ),
      (error: Error) => error.name === 'ValidationError',
      `rejected Location clone with invalid channels=${JSON.stringify(invalidCloneRel)}`,
    );
  }

  // Round-10 Finding 1: non-canonical numeric string IDs in longhand relation objects
  // ({ id: '+20' }, { id: '+2' }, { id: '1.0' }, { id: '+10' }) must normalize to integer row IDs.
  const coercedIdLookup: ChannelLocationLookup = {
    async state(uid, ref) {
      if (uid === PUBLIC_CALENDAR_UID && ref === 20) {
        return {
          documentId: 'cal-free-b',
          rowId: 20,
          name: 'Demo cal-free-b',
          location: locations['loc-b'],
          partner: null,
        };
      }
      if (uid === CHANNEL_UID && ref === 10) {
        return {
          documentId: 'ch-a',
          rowId: 10,
          name: 'Demo ch-a',
          location: locations['loc-a'],
          partner: {
            documentId: 'cal-a',
            rowId: 21,
            name: 'Demo cal-a',
            location: locations['loc-a'],
          },
        };
      }
      return lookup.state(uid, ref);
    },
    async states(uid, ref, locale) {
      const one = await coercedIdLookup.state(
        uid,
        ref,
        typeof locale === 'string' && locale !== '*' ? locale : 'de',
      );
      return one ? [one] : [];
    },
    async location(ref) {
      if (ref === 1) return locations['loc-a'];
      if (ref === 2) return locations['loc-b'];
      return lookup.location(ref);
    },
  };
  const coercedGuard = createChannelLocationGuard(coercedIdLookup);

  // Path 1: link foreign location calendar via { id: '+20' }
  await assert.rejects(
    coercedGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: { documentId: 'ch-free-a', data: { publicCalendar: { id: '+20' } } },
      },
      async () => {},
    ),
    different,
  );
  // Path 2: move linked channel to loc-b via { id: '+2' }
  await assert.rejects(
    coercedGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: { documentId: 'ch-a', data: { location: { id: ' 2 ' } } },
      },
      async () => {},
    ),
    different,
  );
  // Path 3: disconnect loc-a via { id: '1.0' } while linking cal-free-a
  await assert.rejects(
    coercedGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: {
          documentId: 'ch-free-a',
          data: { location: { disconnect: [{ id: '1.0' }] }, publicCalendar: 'cal-free-a' },
        },
      },
      async () => {},
    ),
    missing,
  );
  // Path 4: Location side connect ch-a via { id: '0xa' }
  await assert.rejects(
    coercedGuard(
      {
        uid: LOCATION_UID,
        action: 'update',
        params: { documentId: 'loc-b', data: { channels: { connect: [{ id: '0xa' }] } } },
      },
      async () => {},
    ),
    different,
  );
});
