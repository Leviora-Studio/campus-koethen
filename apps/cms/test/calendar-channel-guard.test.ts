// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  CalendarChannelLookup,
  createCalendarChannelGuard,
} from '../src/editorial/calendar-channel-guard';
import { CHANNEL_UID, POST_UID, PUBLIC_CALENDAR_UID } from '../src/editorial/post-guard';

/**
 * Fictional demo documents: channel `ch-fsr` already has calendar `cal-a`;
 * channel `ch-stura` and calendar `cal-b` are still unassigned.
 */
const lookup: CalendarChannelLookup = {
  async calendarOfChannel(channel) {
    return channel === 'ch-fsr' ? { documentId: 'cal-a', name: 'FSR-Termine' } : null;
  },
  async channelOfCalendar(calendar) {
    return calendar === 'cal-a' ? { documentId: 'ch-fsr', name: 'Demo-FSR' } : null;
  },
};

async function run(
  uid: string,
  documentId: string | undefined,
  data: Record<string, unknown>,
): Promise<boolean> {
  let calledNext = false;
  await createCalendarChannelGuard(lookup)(
    { uid, action: documentId ? 'update' : 'create', params: { documentId, data } },
    async () => {
      calledNext = true;
    },
  );
  return calledNext;
}

test('a calendar cannot take a channel that already has another calendar', async () => {
  for (const channel of [
    'ch-fsr',
    { documentId: 'ch-fsr' },
    { connect: [{ documentId: 'ch-fsr', locale: 'de' }] },
    { set: [{ documentId: 'ch-fsr' }] },
  ]) {
    await assert.rejects(
      run(PUBLIC_CALENDAR_UID, 'cal-b', { channel }),
      (error: Error) => error.name === 'ValidationError' && /FSR-Termine/.test(error.message),
      `rejected for ${JSON.stringify(channel)}`,
    );
  }
  await assert.rejects(run(PUBLIC_CALENDAR_UID, undefined, { channel: 'ch-fsr' }));
});

test('a channel cannot take a calendar that already belongs to another channel', async () => {
  await assert.rejects(
    run(CHANNEL_UID, 'ch-stura', { publicCalendar: { connect: [{ documentId: 'cal-a' }] } }),
    (error: Error) => error.name === 'ValidationError' && /Demo-FSR/.test(error.message),
  );
});

test('free and unchanged assignments pass', async () => {
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-b', { channel: 'ch-stura' }), true);
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-a', { channel: 'ch-fsr' }), true);
  assert.equal(await run(CHANNEL_UID, 'ch-fsr', { publicCalendar: 'cal-a' }), true);
  assert.equal(await run(CHANNEL_UID, 'ch-stura', { publicCalendar: 'cal-b' }), true);
});

test('removing an assignment and unrelated writes pass', async () => {
  assert.equal(
    await run(PUBLIC_CALENDAR_UID, 'cal-b', {
      channel: { disconnect: [{ documentId: 'ch-fsr' }] },
    }),
    true,
  );
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-b', { channel: null }), true);
  assert.equal(await run(PUBLIC_CALENDAR_UID, 'cal-b', { name: 'Neu' }), true);
  assert.equal(await run(POST_UID, undefined, { channel: 'ch-fsr' }), true);
});

test('a published owner is protected even if a draft relation has already been removed', async () => {
  const guard = createCalendarChannelGuard({
    ...lookup,
    channelOfCalendar: async () => [
      { documentId: 'ch-stura', name: 'Demo draft' },
      { documentId: 'ch-fsr', name: 'Demo published' },
    ],
  });
  await assert.rejects(
    guard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: { documentId: 'ch-stura', data: { publicCalendar: 'cal-a' } },
      },
      async () => {},
    ),
  );
});
test('publication validates stored relations and performs validation and writing in one transaction', async () => {
  let inTransaction = false;
  const guard = createCalendarChannelGuard({
    ...lookup,
    async transaction(work) {
      inTransaction = true;
      try {
        return await work();
      } finally {
        inTransaction = false;
      }
    },
    async draftRelations() {
      assert.equal(inTransaction, true);
      return [{ publicCalendar: 'cal-a' }];
    },
  });
  await assert.rejects(
    guard({ uid: CHANNEL_UID, action: 'publish', params: { documentId: 'ch-stura' } }, async () => {
      throw new Error('Conflict must be refused before the write');
    }),
  );
  assert.equal(inTransaction, false);
});

test('scalar wrappers and combined {connect: [], set: [...]} cannot bypass the 1:1 guard', async () => {
  for (const channel of [
    { connect: 'ch-fsr' },
    { connect: { documentId: 'ch-fsr' } },
    { set: 'ch-fsr' },
    { connect: [], set: [{ documentId: 'ch-fsr' }] },
  ]) {
    await assert.rejects(
      run(PUBLIC_CALENDAR_UID, 'cal-b', { channel }),
      (error: Error) => error.name === 'ValidationError' && /FSR-Termine/.test(error.message),
      `rejected for ${JSON.stringify(channel)}`,
    );
  }
});

test('cloning a linked channel or calendar cannot duplicate a 1:1 assignment', async () => {
  const guard = createCalendarChannelGuard({
    ...lookup,
    async draftRelations() {
      return [{ publicCalendar: { documentId: 'cal-a' } }];
    },
  });
  await assert.rejects(
    guard(
      { uid: CHANNEL_UID, action: 'clone', params: { documentId: 'ch-fsr', data: {} } },
      async () => {},
    ),
    (error: Error) => error.name === 'ValidationError' && /Demo-FSR/.test(error.message),
  );
  await assert.rejects(
    guard(
      {
        uid: CHANNEL_UID,
        action: 'clone',
        params: {
          documentId: 'ch-fsr',
          data: { publicCalendar: { connect: [], disconnect: [] } },
        },
      },
      async () => {},
    ),
    (error: Error) => error.name === 'ValidationError' && /Demo-FSR/.test(error.message),
  );
});

test('cloning with an unmatched disconnect cannot bypass the 1:1 guard, while matching disconnect is allowed', async () => {
  const guard = createCalendarChannelGuard({
    ...lookup,
    async draftRelations() {
      return [{ publicCalendar: { id: 10, documentId: 'cal-a' } }];
    },
  });

  await assert.rejects(
    guard(
      {
        uid: CHANNEL_UID,
        action: 'clone',
        params: {
          documentId: 'ch-fsr',
          data: { publicCalendar: { disconnect: [{ id: 999999 }] } },
        },
      },
      async () => {},
    ),
    (error: Error) => error.name === 'ValidationError' && /Demo-FSR/.test(error.message),
  );

  await assert.doesNotReject(
    guard(
      {
        uid: CHANNEL_UID,
        action: 'clone',
        params: {
          documentId: 'ch-fsr',
          data: { publicCalendar: { disconnect: [{ documentId: 'cal-a' }] } },
        },
      },
      async () => {},
    ),
  );
  await assert.doesNotReject(
    guard(
      {
        uid: CHANNEL_UID,
        action: 'clone',
        params: {
          documentId: 'ch-fsr',
          data: { publicCalendar: { disconnect: [{ id: 10 }] } },
        },
      },
      async () => {},
    ),
  );

  // Round-8 Finding 1: {}, { foo: 1 }, { documentId: '' } preserve source relation via _.merge on clone.
  for (const noOpObj of [{}, { foo: 1 }, { documentId: '' }]) {
    await assert.rejects(
      guard(
        {
          uid: CHANNEL_UID,
          action: 'clone',
          params: {
            documentId: 'ch-fsr',
            data: { publicCalendar: noOpObj },
          },
        },
        async () => {},
      ),
      (error: Error) => error.name === 'ValidationError' && /Demo-FSR/.test(error.message),
      `rejected clone with publicCalendar=${JSON.stringify(noOpObj)}`,
    );
  }

  // Round-8 Finding 4 sibling: spoofed id alongside foreign documentId cannot match disconnect.
  await assert.rejects(
    guard(
      {
        uid: CHANNEL_UID,
        action: 'clone',
        params: {
          documentId: 'ch-fsr',
          data: { publicCalendar: { disconnect: [{ documentId: 'cal-other', id: 10 }] } },
        },
      },
      async () => {},
    ),
    (error: Error) => error.name === 'ValidationError' && /Demo-FSR/.test(error.message),
  );

  // Round-10 Finding 1 sibling: coerced numeric string IDs ({ id: '+10' }) resolve to integer 10.
  const numericGuard = createCalendarChannelGuard({
    ...lookup,
    async channelOfCalendar(calendar) {
      return calendar === 10 ? { documentId: 'ch-fsr', name: 'Demo-FSR' } : null;
    },
  });
  await assert.rejects(
    numericGuard(
      {
        uid: CHANNEL_UID,
        action: 'update',
        params: { documentId: 'ch-other', data: { publicCalendar: { id: '+10' } } },
      },
      async () => {},
    ),
    (error: Error) => error.name === 'ValidationError' && /Demo-FSR/.test(error.message),
  );
});
