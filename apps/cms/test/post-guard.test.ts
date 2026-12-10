// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { errors } from '@strapi/utils';

import {
  createEditorialGuard,
  ensurePrimaryChannelInChannels,
  validateEventDates,
  validatePostPublishRequirements,
  validatePostSlug,
  EditorialValidationError,
  POST_UID,
} from '../src/editorial/post-guard';

test('reserved slugs channels, tags, and events are rejected', () => {
  for (const reserved of ['channels', 'tags', 'events', 'CHANNELS', 'Events']) {
    assert.throws(
      () => validatePostSlug(reserved),
      EditorialValidationError,
      `slug ${reserved} must be rejected`,
    );
  }
  assert.doesNotThrow(() => validatePostSlug('summer-festival-2026'));
  assert.doesNotThrow(() => validatePostSlug('campus-news-update'));
});

test('eventEnd must be strictly after eventStart', () => {
  assert.throws(
    () => validateEventDates('2026-09-01T10:00:00.000Z', '2026-09-01T09:00:00.000Z'),
    EditorialValidationError,
  );
  assert.throws(
    () => validateEventDates('2026-09-01T10:00:00.000Z', '2026-09-01T10:00:00.000Z'),
    EditorialValidationError,
  );
  assert.doesNotThrow(() =>
    validateEventDates('2026-09-01T10:00:00.000Z', '2026-09-01T12:00:00.000Z'),
  );
  assert.doesNotThrow(() => validateEventDates('2026-09-01T10:00:00.000Z', null));
  assert.doesNotThrow(() => validateEventDates(null, null));
});

test('ensurePrimaryChannelInChannels adds primaryChannel to channels deterministically', () => {
  const data1: Record<string, unknown> = {
    primaryChannel: 'c-main',
  };
  ensurePrimaryChannelInChannels(data1);
  assert.deepEqual(data1['channels'], ['c-main']);

  const data2: Record<string, unknown> = {
    primaryChannel: 'c-main',
    channels: ['c-other'],
  };
  ensurePrimaryChannelInChannels(data2);
  assert.deepEqual(data2['channels'], ['c-other', 'c-main']);

  const data3: Record<string, unknown> = {
    primaryChannel: 'c-main',
    channels: ['c-main', 'c-other'],
  };
  ensurePrimaryChannelInChannels(data3);
  assert.deepEqual(data3['channels'], ['c-main', 'c-other'], 'no duplicate added');
});

test('ensurePrimaryChannelInChannels unwraps {connect: [...]} / {set: [...]} relation payloads', () => {
  // Regression: primaryChannel and channels can arrive Document-Service-style,
  // wrapped in {connect: [...]}. Merging the wrapper object itself (instead of
  // the item(s) it carries) produced a malformed `channels` payload that later
  // failed relation resolution with "Invalid relations".
  const data1: Record<string, unknown> = {
    primaryChannel: { connect: [{ documentId: 'doc-main' }] },
  };
  ensurePrimaryChannelInChannels(data1);
  assert.deepEqual(data1['channels'], [{ documentId: 'doc-main' }]);

  const data2: Record<string, unknown> = {
    primaryChannel: { connect: [{ documentId: 'doc-main' }] },
    channels: { connect: [{ documentId: 'doc-other' }] },
  };
  ensurePrimaryChannelInChannels(data2);
  assert.deepEqual(data2['channels'], {
    connect: [{ documentId: 'doc-other' }, { documentId: 'doc-main' }],
  });

  const data3: Record<string, unknown> = {
    primaryChannel: { connect: [{ documentId: 'doc-main' }] },
    channels: { connect: [{ documentId: 'doc-main' }, { documentId: 'doc-other' }] },
  };
  ensurePrimaryChannelInChannels(data3);
  assert.deepEqual(
    data3['channels'],
    { connect: [{ documentId: 'doc-main' }, { documentId: 'doc-other' }] },
    'no duplicate added',
  );

  const data4: Record<string, unknown> = {
    primaryChannel: { documentId: 'doc-main' },
    channels: [{ documentId: 'doc-other' }],
  };
  ensurePrimaryChannelInChannels(data4);
  assert.deepEqual(data4['channels'], [{ documentId: 'doc-other' }, { documentId: 'doc-main' }]);
});

test('publishing requires tag and primaryChannel', () => {
  assert.throws(
    () =>
      validatePostPublishRequirements({
        slug: 'valid-slug',
        primaryChannel: 'c-main',
      }),
    /without a tag/,
  );

  assert.throws(
    () =>
      validatePostPublishRequirements({
        slug: 'valid-slug',
        tag: 'news',
      }),
    /without a primaryChannel/,
  );

  assert.doesNotThrow(() =>
    validatePostPublishRequirements({
      slug: 'valid-slug',
      tag: { slug: 'news' },
      primaryChannel: 'c-main',
    }),
  );
});

test('publishing an event requires eventStart', () => {
  assert.throws(
    () =>
      validatePostPublishRequirements(
        {
          slug: 'valid-slug',
          tag: { slug: 'event' },
          primaryChannel: 'c-main',
        },
        'event',
      ),
    /without a valid eventStart/,
  );

  assert.doesNotThrow(() =>
    validatePostPublishRequirements(
      {
        slug: 'valid-slug',
        tag: { slug: 'event' },
        primaryChannel: 'c-main',
        eventStart: '2026-09-01T10:00:00.000Z',
      },
      'event',
    ),
  );
});

test('drafts allow incomplete fields through editorialGuard middleware', async () => {
  const guard = createEditorialGuard();
  let calledNext = false;

  const result = await guard(
    {
      uid: POST_UID,
      action: 'create',
      params: {
        data: {
          title: 'Draft Post Title',
          // no tag, no primaryChannel, incomplete draft
        },
      },
    },
    async () => {
      calledNext = true;
      return 'created-draft';
    },
  );

  assert.equal(calledNext, true);
  assert.equal(result, 'created-draft');
});

test('EditorialValidationError is a Strapi ApplicationError (HTTP 400, not 500)', () => {
  const err = new EditorialValidationError('bad post');
  assert.ok(err instanceof errors.ApplicationError);
  assert.equal(err.name, 'EditorialValidationError');
});

test('ensurePrimaryChannelInChannels ignores disconnect payloads and preserves secondary channels on update', () => {
  const disconnecting: Record<string, unknown> = {
    primaryChannel: { disconnect: [{ documentId: 'doc-main' }] },
  };
  ensurePrimaryChannelInChannels(disconnecting);
  assert.equal(disconnecting['channels'], undefined);

  const partialUpdate: Record<string, unknown> = {
    primaryChannel: { connect: [{ documentId: 'doc-new' }] },
  };
  ensurePrimaryChannelInChannels(partialUpdate, { isUpdate: true });
  assert.deepEqual(partialUpdate['channels'], {
    connect: [{ documentId: 'doc-new' }],
  });

  const stripPrimary: Record<string, unknown> = {
    primaryChannel: { documentId: 'doc-main' },
    channels: {
      connect: [],
      disconnect: [{ documentId: 'doc-main' }, { documentId: 'doc-other' }],
    },
  };
  ensurePrimaryChannelInChannels(stripPrimary, { isUpdate: true });
  assert.deepEqual(stripPrimary['channels'], {
    connect: [{ documentId: 'doc-main' }],
    disconnect: [{ documentId: 'doc-other' }],
  });
});

test('publishing rejects empty relation wrappers for tag and primaryChannel', () => {
  for (const empty of [{ set: [] }, { connect: [] }, { disconnect: [{ documentId: 'x' }] }]) {
    assert.throws(
      () =>
        validatePostPublishRequirements({
          slug: 'valid-slug',
          tag: empty,
          primaryChannel: 'c-main',
        }),
      /without a tag/,
    );
    assert.throws(
      () =>
        validatePostPublishRequirements({
          slug: 'valid-slug',
          tag: 'news',
          primaryChannel: empty,
        }),
      /without a primaryChannel/,
    );
  }
});

test('editorialGuard validates bulk publish (locale: * and string[]) without throwing on findOne', async () => {
  const guard = createEditorialGuard({
    documents: (uid: string) => {
      if (uid === POST_UID) {
        return {
          findMany: async () => [
            {
              slug: 'ok-post',
              tag: { slug: 'news' },
              primaryChannel: { documentId: 'ch-1' },
            },
          ],
          findOne: async () => {
            throw new Error('findOne must not be called for wildcard or array locale');
          },
        };
      }
      return { findOne: async () => null };
    },
  } as never);

  for (const locale of ['*', ['de', 'en']]) {
    let called = false;
    await guard(
      {
        uid: POST_UID,
        action: 'publish',
        params: { documentId: 'doc-1', locale: locale as never },
      },
      async () => {
        called = true;
      },
    );
    assert.equal(called, true);
  }
});

test('editorialGuard resolves object/wrapper tag on status=published to enforce eventStart', async () => {
  const guard = createEditorialGuard({
    documents: (uid: string) => ({
      findOne: async ({ documentId }: { documentId: string }) =>
        uid === 'api::tag.tag' && documentId === 'tag-event' ? { slug: 'event' } : null,
      findMany: async () => [],
    }),
  } as never);

  for (const tag of [
    { documentId: 'tag-event' },
    { connect: [{ documentId: 'tag-event' }] },
    { set: [{ documentId: 'tag-event' }] },
  ]) {
    await assert.rejects(
      guard(
        {
          uid: POST_UID,
          action: 'create',
          params: {
            status: 'published',
            data: { slug: 'ev-post', tag, primaryChannel: 'ch-1' },
          },
        },
        async () => {},
      ),
      /eventStart/,
    );
  }
});

test('editorialGuard checks partial draft update of eventEnd against stored eventStart', async () => {
  const guard = createEditorialGuard({
    documents: () => ({
      findOne: async () => ({
        slug: 'ev-post',
        eventStart: '2026-09-01T10:00:00.000Z',
        eventEnd: '2026-09-01T12:00:00.000Z',
      }),
    }),
  } as never);

  await assert.rejects(
    guard(
      {
        uid: POST_UID,
        action: 'update',
        params: {
          documentId: 'doc-1',
          data: { eventEnd: '2026-09-01T09:00:00.000Z' },
        },
      },
      async () => {},
    ),
    EditorialValidationError,
  );
});

test('editorialGuard treats Strapi no-op relation deltas {connect:[], disconnect:[]} as unchanged on publish and channel edits', async () => {
  const guard = createEditorialGuard({
    documents: () => ({
      findOne: async () => ({
        slug: 'existing-post',
        tag: { documentId: 'tag-news', slug: 'news' },
        primaryChannel: { documentId: 'ch-primary' },
        channels: [{ documentId: 'ch-primary' }, { documentId: 'ch-extra' }],
      }),
    }),
  } as never);

  // 1. Update with status: 'published' carrying Strapi's no-op relation deltas must succeed.
  let published = false;
  await guard(
    {
      uid: POST_UID,
      action: 'update',
      params: {
        documentId: 'doc-1',
        status: 'published',
        data: {
          title: 'Updated title',
          tag: { connect: [], disconnect: [] },
          primaryChannel: { connect: [], disconnect: [] },
          channels: { connect: [], disconnect: [] },
        },
      },
    },
    async () => {
      published = true;
    },
  );
  assert.equal(published, true);

  // 2. Disconnecting primaryChannel from channels when primaryChannel has a no-op delta must be blocked.
  const disconnectData: Record<string, unknown> = {
    primaryChannel: { connect: [], disconnect: [] },
    channels: {
      connect: [],
      disconnect: [{ documentId: 'ch-primary' }, { documentId: 'ch-extra' }],
    },
  };
  await guard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-1', data: disconnectData },
    },
    async () => {},
  );
  assert.deepEqual((disconnectData['channels'] as Record<string, unknown>)['disconnect'], [
    { documentId: 'ch-extra' },
  ]);

  // 3. Clearing channels with null when primaryChannel is untouched must still keep primaryChannel.
  const clearData: Record<string, unknown> = { channels: null };
  await guard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-1', data: clearData },
    },
    async () => {},
  );
  assert.deepEqual(clearData['channels'], [{ documentId: 'ch-primary' }]);
});

test('editorialGuard leaves no-op channels deltas untouched and blocks numeric disconnect of primaryChannel', async () => {
  const populatedPrimary = {
    id: 10,
    documentId: 'ch-primary',
    slug: 'primary-ch',
    locale: 'de',
    name: 'Primary Channel',
  };
  const guard = createEditorialGuard({
    documents: () => ({
      findOne: async () => ({
        slug: 'existing-post',
        tag: { documentId: 'tag-news', slug: 'news' },
        primaryChannel: populatedPrimary,
        channels: [populatedPrimary, { id: 11, documentId: 'ch-extra' }],
      }),
    }),
  } as never);

  // 1. No-op update in en must NOT inject the de primaryChannel into channels.connect.
  const enNoOpData: Record<string, unknown> = {
    title: 'English translation',
    primaryChannel: { connect: [], disconnect: [] },
    channels: { connect: [], disconnect: [] },
  };
  await guard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-1', locale: 'en', data: enNoOpData },
    },
    async () => {},
  );
  assert.deepEqual(enNoOpData['channels'], { connect: [], disconnect: [] });

  // 2. Disconnecting primaryChannel by numeric id must be filtered without mutating connect.
  const numericDisconnectData: Record<string, unknown> = {
    primaryChannel: { connect: [], disconnect: [] },
    channels: {
      connect: [],
      disconnect: [{ id: 10 }, { id: 11 }],
    },
  };
  await guard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-1', data: numericDisconnectData },
    },
    async () => {},
  );
  assert.deepEqual(numericDisconnectData['channels'], {
    connect: [],
    disconnect: [{ id: 11 }],
  });

  // 3. Clearing channels with null stores a minimal ref rather than a full populated entity.
  const clearData: Record<string, unknown> = { channels: null };
  await guard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-1', data: clearData },
    },
    async () => {},
  );
  assert.deepEqual(clearData['channels'], [{ documentId: 'ch-primary' }]);
});

test('ensurePrimaryChannelInChannels handles bare scalar and bare longhand object channels', () => {
  const scalarWithPrimary: Record<string, unknown> = {
    primaryChannel: 'ch-main',
    channels: 'ch-other',
  };
  ensurePrimaryChannelInChannels(scalarWithPrimary);
  assert.deepEqual(scalarWithPrimary['channels'], ['ch-other', 'ch-main']);

  const numericWithPrimary: Record<string, unknown> = {
    primaryChannel: 10,
    channels: 12,
  };
  ensurePrimaryChannelInChannels(numericWithPrimary);
  assert.deepEqual(numericWithPrimary['channels'], [12, 10]);

  const bareObjectWithPrimary: Record<string, unknown> = {
    primaryChannel: { documentId: 'ch-main' },
    channels: { documentId: 'ch-other' },
  };
  ensurePrimaryChannelInChannels(bareObjectWithPrimary);
  assert.deepEqual(bareObjectWithPrimary['channels'], [
    { documentId: 'ch-other' },
    { documentId: 'ch-main' },
  ]);

  const bareObjectWithExistingPrimary: Record<string, unknown> = {
    channels: { documentId: 'ch-other' },
  };
  ensurePrimaryChannelInChannels(bareObjectWithExistingPrimary, {
    isUpdate: true,
    existingPrimary: { id: 10, documentId: 'ch-main', name: 'Main' },
  });
  assert.deepEqual(bareObjectWithExistingPrimary['channels'], [
    { documentId: 'ch-other' },
    { documentId: 'ch-main' },
  ]);

  // Empty set overrides connect in Strapi toAssocs, so publishing must reject it.
  assert.throws(
    () =>
      validatePostPublishRequirements({
        slug: 'valid-slug',
        tag: { set: [], connect: [{ documentId: 'tag-news' }] },
        primaryChannel: 'ch-main',
      }),
    /without a tag/,
  );
});

test('empty documentId falls back to numeric id, and set:null / unmatched disconnect keep existing primaryChannel', async () => {
  // F1: { documentId: '', id: 42 } must resolve numeric id 42 in resolveTagSlug (eventStart required).
  const eventTagGuard = createEditorialGuard({
    db: {
      query: () => ({
        findOne: async ({ where }: { where: { id: number } }) =>
          where.id === 42 ? { slug: 'event' } : null,
      }),
    },
    documents: () => ({
      findOne: async () => null,
      findMany: async () => [],
    }),
  } as never);

  await assert.rejects(
    eventTagGuard(
      {
        uid: POST_UID,
        action: 'create',
        params: {
          status: 'published',
          data: {
            slug: 'ev-empty-docid',
            tag: { documentId: '', id: 42 },
            primaryChannel: 'ch-main',
          },
        },
      },
      async () => {},
    ),
    /eventStart/,
  );

  // F4: primaryChannel { set: null } or unmatched disconnect must keep existing primaryChannel in channels.
  const existingPostGuard = createEditorialGuard({
    documents: () => ({
      findOne: async ({ locale }: { locale?: string }) =>
        locale === 'en'
          ? null
          : {
              slug: 'existing-post',
              tag: { documentId: 'tag-news', slug: 'news' },
              primaryChannel: { id: 10, documentId: 'ch-primary' },
              channels: [
                { id: 10, documentId: 'ch-primary' },
                { id: 11, documentId: 'ch-other' },
              ],
            },
    }),
  } as never);

  const setNullPatch: Record<string, unknown> = {
    primaryChannel: { set: null },
    channels: { disconnect: [{ documentId: 'ch-primary' }, { documentId: 'ch-other' }] },
  };
  await existingPostGuard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-1', data: setNullPatch },
    },
    async () => {},
  );
  assert.deepEqual(setNullPatch['channels'], { disconnect: [{ documentId: 'ch-other' }] });

  const unmatchedDisconnectPatch: Record<string, unknown> = {
    primaryChannel: { disconnect: [{ documentId: 'ch-other' }] },
    channels: [],
  };
  await existingPostGuard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-1', data: unmatchedDisconnectPatch },
    },
    async () => {},
  );
  assert.deepEqual(unmatchedDisconnectPatch['channels'], [{ documentId: 'ch-primary' }]);

  // F5: Creating + publishing a new `en` locale without tag/primaryChannel must NOT inherit relations from `de`.
  await assert.rejects(
    existingPostGuard(
      {
        uid: POST_UID,
        action: 'update',
        params: {
          documentId: 'doc-1',
          locale: 'en',
          status: 'published',
          data: { title: 'English title only' },
        },
      },
      async () => {},
    ),
    /without a tag/,
  );
});

test('creating de translation from en-only draft inherits non-localized eventStart and clone enforces channels and event dates', async () => {
  // 2a: Post exists only in `en` with eventStart; updating/creating `de` must fall back to `en` scalar fields.
  const enOnlyPost = {
    slug: 'en-only-event',
    locale: 'en',
    eventStart: '2026-07-10T10:00:00.000Z',
    eventEnd: '2026-07-10T12:00:00.000Z',
    tag: { documentId: 'tag-event', slug: 'event' },
    primaryChannel: { id: 10, documentId: 'ch-primary' },
    channels: [{ id: 10, documentId: 'ch-primary' }],
  };
  const enOnlyGuard = createEditorialGuard({
    documents: () => ({
      findOne: async ({ locale }: { locale?: string }) => (locale === 'en' ? enOnlyPost : null),
      findMany: async () => [enOnlyPost],
    }),
  } as never);

  // Trigger 1: setting eventEnd before inherited en eventStart on new `de` translation must fail.
  await assert.rejects(
    enOnlyGuard(
      {
        uid: POST_UID,
        action: 'update',
        params: {
          documentId: 'doc-en',
          locale: 'de',
          data: { title: 'DE', eventEnd: '2026-07-10T09:00:00.000Z' },
        },
      },
      async () => {},
    ),
    EditorialValidationError,
  );

  // Trigger 2: publishing new `de` event translation with tag+primaryChannel inherits eventStart from `en`.
  let publishedDe = false;
  await enOnlyGuard(
    {
      uid: POST_UID,
      action: 'update',
      params: {
        documentId: 'doc-en',
        locale: 'de',
        status: 'published',
        data: {
          title: 'DE',
          tag: { documentId: 'tag-event', slug: 'event' },
          primaryChannel: 'ch-primary',
        },
      },
    },
    async () => {
      publishedDe = true;
    },
  );
  assert.equal(publishedDe, true);

  // 2b: Cloning a post must keep primaryChannel in channels and validate partial eventEnd against source eventStart.
  const cloneGuard = createEditorialGuard({
    documents: () => ({
      findOne: async () => enOnlyPost,
      findMany: async () => [enOnlyPost],
    }),
  } as never);

  const cloneSetChannels: Record<string, unknown> = {
    slug: 'cloned-1',
    channels: { set: [{ documentId: 'ch-other' }] },
  };
  await cloneGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-en', locale: 'en', data: cloneSetChannels },
    },
    async () => {},
  );
  assert.deepEqual(cloneSetChannels['channels'], {
    set: [{ documentId: 'ch-other' }, { documentId: 'ch-primary' }],
  });

  const cloneSetNullChannels: Record<string, unknown> = {
    slug: 'cloned-2',
    channels: { set: null },
  };
  await cloneGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-en', locale: 'en', data: cloneSetNullChannels },
    },
    async () => {},
  );
  assert.deepEqual(cloneSetNullChannels['channels'], {
    connect: [{ documentId: 'ch-primary' }],
  });

  const cloneDisconnectChannels: Record<string, unknown> = {
    slug: 'cloned-3',
    channels: { disconnect: [{ documentId: 'ch-primary' }] },
  };
  await cloneGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-en', locale: 'en', data: cloneDisconnectChannels },
    },
    async () => {},
  );
  assert.deepEqual(cloneDisconnectChannels['channels'], {
    disconnect: [],
    connect: [{ documentId: 'ch-primary' }],
  });

  await assert.rejects(
    cloneGuard(
      {
        uid: POST_UID,
        action: 'clone',
        params: {
          documentId: 'doc-en',
          locale: 'en',
          data: { slug: 'cloned-bad-end', eventEnd: '2026-07-10T09:00:00.000Z' },
        },
      },
      async () => {},
    ),
    EditorialValidationError,
  );

  // Finding 2: Cloning a post while adding a secondary channel via channels.connect must also include existingPrimary.
  const cloneConnectChannels: Record<string, unknown> = {
    slug: 'cloned-4',
    primaryChannel: { connect: [], disconnect: [] },
    channels: { connect: [{ documentId: 'ch-other' }], disconnect: [] },
  };
  await cloneGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-en', locale: 'en', data: cloneConnectChannels },
    },
    async () => {},
  );
  assert.deepEqual(cloneConnectChannels['channels'], {
    connect: [{ documentId: 'ch-other' }, { documentId: 'ch-primary' }],
    disconnect: [],
  });

  // Finding 3: Null/falsy items in array/wrapper relations cannot satisfy publish requirements or drop primaryChannel.
  for (const invalidRel of [[null], [false], { set: [null] }, { connect: [null] }]) {
    await assert.rejects(
      cloneGuard(
        {
          uid: POST_UID,
          action: 'create',
          params: {
            status: 'published',
            data: { slug: 'null-rel-post', tag: invalidRel, primaryChannel: 'ch-primary' },
          },
        },
        async () => {},
      ),
      /without a tag/,
      `rejected publish with tag=${JSON.stringify(invalidRel)}`,
    );
  }

  const updateNullConnectPrimary: Record<string, unknown> = {
    primaryChannel: { connect: [null] },
    channels: [],
  };
  await cloneGuard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-en', locale: 'en', data: updateNullConnectPrimary },
    },
    async () => {},
  );
  assert.deepEqual(updateNullConnectPrimary['channels'], [{ documentId: 'ch-primary' }]);

  const cloneNullConnectChannels: Record<string, unknown> = {
    slug: 'cloned-5',
    channels: { connect: [null] },
  };
  await cloneGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-en', locale: 'en', data: cloneNullConnectChannels },
    },
    async () => {},
  );
  assert.deepEqual((cloneNullConnectChannels['channels'] as Record<string, unknown>)['connect'], [
    null,
    { documentId: 'ch-primary' },
  ]);
});

test('no-op objects/scalars, spoofed tag slugs/disconnect ids, and published sibling locale inheritance are enforced', async () => {
  const storedDePublished = {
    documentId: 'doc-multi',
    locale: 'de',
    slug: 'multi-post',
    tag: { id: 1, documentId: 'tag-news', slug: 'news' },
    primaryChannel: { id: 10, documentId: 'ch-primary', slug: 'primary-ch' },
    channels: [{ id: 10, documentId: 'ch-primary' }],
    eventStart: null,
    eventEnd: null,
  };
  const storedEnDraft = {
    documentId: 'doc-multi',
    locale: 'en',
    slug: 'multi-post',
    tag: { id: 42, documentId: 'tag-event', slug: 'event' },
    primaryChannel: { id: 10, documentId: 'ch-primary', slug: 'primary-ch' },
    channels: [{ id: 10, documentId: 'ch-primary' }],
    eventStart: '2026-09-01T10:00:00.000Z',
    eventEnd: null,
  };
  const fakeStrapi = {
    db: {
      query: (uid: string) => ({
        findOne: async ({ where }: { where: { id?: number } }) => {
          if (uid === 'api::tag.tag' && where.id === 42) return { slug: 'event' };
          if (uid === 'api::tag.tag' && where.id === 1) return { slug: 'news' };
          return null;
        },
      }),
    },
    documents: (uid: string) => ({
      findOne: async ({
        documentId,
        locale,
        status,
      }: {
        documentId: string;
        locale?: string;
        status?: string;
      }) => {
        if (uid === 'api::tag.tag' && documentId === 'tag-event') return { slug: 'event' };
        if (uid === 'api::tag.tag' && documentId === 'tag-news') return { slug: 'news' };
        if (uid === POST_UID && documentId === 'doc-multi') {
          if (status === 'published' && (locale === 'de' || !locale)) return storedDePublished;
          if (status === 'draft' && locale === 'en') return storedEnDraft;
          if (status === 'draft' && (locale === 'de' || !locale)) return storedDePublished;
        }
        return null;
      },
      findMany: async ({
        filters,
        status,
      }: {
        filters?: { documentId?: string };
        status?: string;
      }) => {
        if (uid === POST_UID && filters?.documentId === 'doc-multi') {
          if (status === 'published') return [storedDePublished];
          return [storedDePublished, storedEnDraft];
        }
        return [];
      },
    }),
  };

  const guard = createEditorialGuard(fakeStrapi as never);

  // Round-8 Finding 1: update with primaryChannel: {} / false and clone with primaryChannel: {}
  // preserve primaryChannel in Strapi and must keep it in channels.
  for (const noOpPrimary of [{}, { foo: 1 }, false]) {
    const updatePatch: Record<string, unknown> = {
      primaryChannel: noOpPrimary,
      channels: [],
    };
    await guard(
      {
        uid: POST_UID,
        action: 'update',
        params: { documentId: 'doc-multi', locale: 'en', data: updatePatch },
      },
      async () => {},
    );
    assert.deepEqual(
      updatePatch['channels'],
      [{ documentId: 'ch-primary' }],
      `update preserved primaryChannel for ${JSON.stringify(noOpPrimary)}`,
    );
  }

  const cloneNoOpPrimary: Record<string, unknown> = {
    slug: 'cloned-noop-primary',
    primaryChannel: {},
    channels: { set: ['ch-other'] },
  };
  await guard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-multi', locale: 'en', data: cloneNoOpPrimary },
    },
    async () => {},
  );
  assert.deepEqual(cloneNoOpPrimary['channels'], {
    set: ['ch-other', { documentId: 'ch-primary' }],
  });

  // Round-8 Finding 3: caller-supplied tag.slug: 'news' must NOT bypass DB slug lookup for event tag.
  for (const spoofedTag of [
    { documentId: 'tag-event', slug: 'news' },
    { id: 42, slug: 'news' },
    { documentId: 'tag-event', id: 1, slug: 'news' },
  ]) {
    await assert.rejects(
      guard(
        {
          uid: POST_UID,
          action: 'create',
          params: {
            status: 'published',
            data: {
              slug: 'spoofed-event-post',
              tag: spoofedTag,
              primaryChannel: 'ch-primary',
            },
          },
        },
        async () => {},
      ),
      /eventStart/,
      `rejected spoofed tag ${JSON.stringify(spoofedTag)} without eventStart`,
    );
  }

  // Round-8 Finding 4: spoofed id or slug beside foreign documentId in primaryChannel.disconnect
  // does NOT disconnect primaryChannel in Strapi and must still keep primaryChannel in channels.
  for (const spoofedDisconnect of [
    { documentId: 'ch-other', id: 10 },
    { documentId: 'ch-other', slug: 'primary-ch' },
    { documentId: 'primary-ch' },
  ]) {
    const patch: Record<string, unknown> = {
      primaryChannel: { disconnect: [spoofedDisconnect] },
      channels: [],
    };
    await guard(
      {
        uid: POST_UID,
        action: 'update',
        params: { documentId: 'doc-multi', locale: 'en', data: patch },
      },
      async () => {},
    );
    assert.deepEqual(
      patch['channels'],
      [{ documentId: 'ch-primary' }],
      `kept primaryChannel on spoofed disconnect ${JSON.stringify(spoofedDisconnect)}`,
    );
  }

  // Round-8 Finding 5: first publish of en locale inherits eventStart=null from already-published de sibling ->
  // publishing en as an event without republishing de must be rejected!
  await assert.rejects(
    guard(
      {
        uid: POST_UID,
        action: 'publish',
        params: { documentId: 'doc-multi', locale: 'en' },
      },
      async () => {},
    ),
    /eventStart/,
  );

  // Publishing both locales together (locale: '*') republishes de with draft's shared values -> allowed if valid!
  await assert.doesNotReject(
    guard(
      {
        uid: POST_UID,
        action: 'publish',
        params: { documentId: 'doc-multi', locale: '*' },
      },
      async () => {},
    ),
  );
});

test('mergeInto ignores spoofed ids/slugs, clone rejects index-key channels objects, multi-item tag resolves event, and republishing protects published event sibling', async () => {
  const publishedNewsDe = {
    documentId: 'doc-sync',
    locale: 'de',
    slug: 'sync-post',
    tag: { id: 1, documentId: 'tag-info', slug: 'news' },
    primaryChannel: { id: 10, documentId: 'ch-primary', slug: 'ch-primary' },
    channels: [{ id: 10, documentId: 'ch-primary' }],
    eventStart: '2026-09-01T10:00:00.000Z',
    eventEnd: null,
  };
  const publishedEventEn = {
    documentId: 'doc-sync',
    locale: 'en',
    slug: 'sync-post',
    tag: { id: 42, documentId: 'tag-event', slug: 'event' },
    primaryChannel: { id: 10, documentId: 'ch-primary', slug: 'ch-primary' },
    channels: [{ id: 10, documentId: 'ch-primary' }],
    eventStart: '2026-09-01T10:00:00.000Z',
    eventEnd: null,
  };
  const guard = createEditorialGuard({
    db: {
      query: (uid: string) => ({
        findOne: async ({ where }: { where: { id?: number } }) => {
          if (uid === 'api::tag.tag' && where.id === 42) return { slug: 'event' };
          if (uid === 'api::tag.tag' && where.id === 1) return { slug: 'news' };
          return null;
        },
      }),
    },
    documents: (uid: string) => ({
      findOne: async ({ documentId, locale }: { documentId: string; locale?: string }) => {
        if (uid === 'api::tag.tag' && documentId === 'tag-event') return { slug: 'event' };
        if (uid === 'api::tag.tag' && documentId === 'tag-info') return { slug: 'news' };
        if (uid === POST_UID && documentId === 'doc-sync') {
          return locale === 'en' ? publishedEventEn : publishedNewsDe;
        }
        return null;
      },
      findMany: async ({
        filters,
        status,
      }: {
        filters?: { documentId?: string };
        status?: string;
      }) => {
        if (uid === POST_UID && filters?.documentId === 'doc-sync') {
          return status === 'published'
            ? [publishedNewsDe, publishedEventEn]
            : [publishedNewsDe, publishedEventEn];
        }
        return [];
      },
    }),
  } as never);

  // Round-9 Finding 1a: spoofed slug on another channel must not suppress adding primaryChannel.
  const spoofedSlugPatch: Record<string, unknown> = {
    channels: { set: [{ documentId: 'ch-other', slug: 'ch-primary' }] },
  };
  await guard(
    {
      uid: POST_UID,
      action: 'update',
      params: { documentId: 'doc-sync', locale: 'de', data: spoofedSlugPatch },
    },
    async () => {},
  );
  assert.deepEqual(spoofedSlugPatch['channels'], {
    set: [{ documentId: 'ch-other', slug: 'ch-primary' }, { documentId: 'ch-primary' }],
  });

  // Round-9 Finding 1b: spoofed id shared between caller primaryChannel and another channel must not drop primaryChannel.
  const spoofedIdPatch: Record<string, unknown> = {
    primaryChannel: { documentId: 'ch-primary', id: 999 },
    channels: [{ documentId: 'ch-other', id: 999 }],
  };
  await guard(
    {
      uid: POST_UID,
      action: 'create',
      params: { data: spoofedIdPatch },
    },
    async () => {},
  );
  assert.equal((spoofedIdPatch['channels'] as unknown[]).length, 2);

  // Round-9 Finding 2: clone with plain object array-index keys on channels must be rejected.
  for (const maliciousChannels of [
    { '0': null },
    { '0': false },
    { '0': { documentId: 'ch-other' } },
  ]) {
    await assert.rejects(
      guard(
        {
          uid: POST_UID,
          action: 'clone',
          params: {
            documentId: 'doc-sync',
            locale: 'de',
            data: { slug: 'cloned-idx', channels: maliciousChannels },
          },
        },
        async () => {},
      ),
      EditorialValidationError,
    );
  }

  // Round-9 Finding 3: multi-item connect or nested array containing event tag requires eventStart.
  for (const multiTag of [
    { connect: [{ documentId: 'tag-info' }, { documentId: 'tag-event' }] },
    [['tag-info', 'tag-event']],
    { set: [['tag-info', 'tag-event']] },
  ]) {
    await assert.rejects(
      guard(
        {
          uid: POST_UID,
          action: 'create',
          params: {
            status: 'published',
            data: { slug: 'multi-tag-ev', primaryChannel: 'ch-primary', tag: multiTag },
          },
        },
        async () => {},
      ),
      /eventStart/,
      `rejected multi-item tag ${JSON.stringify(multiTag)} without eventStart`,
    );
  }

  // Round-9 Finding 4: republishing de (news) with eventStart: null would sync eventStart=null to published en (event).
  await assert.rejects(
    guard(
      {
        uid: POST_UID,
        action: 'update',
        params: {
          documentId: 'doc-sync',
          locale: 'de',
          status: 'published',
          data: { eventStart: null },
        },
      },
      async () => {},
    ),
    /eventStart/,
  );

  // Round-10 Finding 1a: non-canonical numeric string IDs in longhand tag objects must resolve to tag id 42 (event).
  for (const rawId of ['+42', ' 42 ', '42.0', '0x2a', '4.2e1']) {
    await assert.rejects(
      guard(
        {
          uid: POST_UID,
          action: 'create',
          params: {
            status: 'published',
            data: { slug: 'ev-coerced-id', primaryChannel: 'ch-primary', tag: { id: rawId } },
          },
        },
        async () => {},
      ),
      /eventStart/,
      `rejected event post without eventStart for tag { id: ${JSON.stringify(rawId)} }`,
    );
  }

  // Round-10 Finding 1b: non-canonical numeric string IDs in channels.disconnect must not detach primaryChannel (id 10).
  for (const rawId of ['+10', ' 10 ', '10.0', '0xa', '1e1']) {
    const patch: Record<string, unknown> = {
      channels: { disconnect: [{ id: rawId }] },
    };
    await guard(
      {
        uid: POST_UID,
        action: 'update',
        params: { documentId: 'doc-sync', locale: 'de', data: patch },
      },
      async () => {},
    );
    assert.deepEqual(
      (patch['channels'] as Record<string, unknown>)['disconnect'],
      [],
      `filtered coerced primaryChannel disconnect { id: ${JSON.stringify(rawId)} }`,
    );
  }

  // Round-10 Finding 2: multi-locale clone (locale: '*') must preserve primaryChannel from EVERY locale draft.
  const draftDeNullPrimary = {
    documentId: 'doc-ml',
    locale: 'de',
    slug: 'ml-post',
    primaryChannel: null,
    channels: [],
  };
  const draftEnWithPrimary = {
    documentId: 'doc-ml',
    locale: 'en',
    slug: 'ml-post',
    primaryChannel: { id: 20, documentId: 'ch-en' },
    channels: [{ id: 20, documentId: 'ch-en' }],
  };
  const draftDeWithPrimary = {
    documentId: 'doc-ml-2',
    locale: 'de',
    slug: 'ml-post-2',
    primaryChannel: { id: 10, documentId: 'ch-de' },
    channels: [{ id: 10, documentId: 'ch-de' }],
  };
  const mlGuard = createEditorialGuard({
    documents: () => ({
      findOne: async () => null,
      findMany: async ({ filters }: { filters?: { documentId?: string } }) => {
        if (filters?.documentId === 'doc-ml') return [draftDeNullPrimary, draftEnWithPrimary];
        if (filters?.documentId === 'doc-ml-2') return [draftDeWithPrimary, draftEnWithPrimary];
        return [];
      },
    }),
  } as never);

  const mlClone1: Record<string, unknown> = {
    slug: 'cloned-ml-1',
    channels: { set: [{ id: 30 }] },
  };
  await mlGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-ml', locale: '*', data: mlClone1 },
    },
    async () => {},
  );
  assert.deepEqual(mlClone1['channels'], {
    set: [{ id: 30 }, { id: 20 }],
  });

  const mlClone2: Record<string, unknown> = {
    slug: 'cloned-ml-2',
    channels: { set: [{ id: 30 }] },
  };
  await mlGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-ml-2', locale: ['de', 'en'], data: mlClone2 },
    },
    async () => {},
  );
  assert.deepEqual(mlClone2['channels'], {
    set: [{ id: 30 }, { id: 10 }, { id: 20 }],
  });

  // Round-11 Finding 2 (same documentId, distinct locale row IDs): both { id: 10 } and { id: 11 } survive!
  const sameDocMlGuard = createEditorialGuard({
    documents: () => ({
      findOne: async () => null,
      findMany: async () => [
        {
          documentId: 'doc-same',
          locale: 'de',
          primaryChannel: { id: 10, documentId: 'ch-same' },
          channels: [{ id: 10, documentId: 'ch-same' }],
        },
        {
          documentId: 'doc-same',
          locale: 'en',
          primaryChannel: { id: 11, documentId: 'ch-same' },
          channels: [{ id: 11, documentId: 'ch-same' }],
        },
      ],
    }),
  } as never);
  const mlCloneSameDoc: Record<string, unknown> = {
    slug: 'cloned-ml-same',
    channels: { set: [{ id: 30 }] },
  };
  await sameDocMlGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-same', locale: '*', data: mlCloneSameDoc },
    },
    async () => {},
  );
  assert.deepEqual(mlCloneSameDoc['channels'], {
    set: [{ id: 30 }, { id: 10 }, { id: 11 }],
  });

  // Round-11 Finding 1: polluted op wrappers with array-index keys on clone must be rejected.
  for (const polluted of [
    { 0: { id: 30 }, connect: [] },
    { 0: { id: 30 }, disconnect: [] },
    { 0: { id: 30 }, connect: null },
  ]) {
    await assert.rejects(
      guard(
        {
          uid: POST_UID,
          action: 'clone',
          params: {
            documentId: 'doc-sync',
            locale: 'de',
            data: { slug: 'cloned-polluted', channels: polluted },
          },
        },
        async () => {},
      ),
      EditorialValidationError,
      `rejected polluted clone channels wrapper ${JSON.stringify(polluted)}`,
    );
  }

  // Round-11 Finding 3: clone must wrap channels writes in { set: [...] } (never raw arrays)
  // so Lodash _.merge does not retain cleared secondary channels or overwrite index 0.
  const cloneClearNull: Record<string, unknown> = {
    slug: 'cloned-clear-null',
    channels: null,
  };
  await guard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-sync', locale: 'de', data: cloneClearNull },
    },
    async () => {},
  );
  assert.deepEqual(cloneClearNull['channels'], { set: [{ documentId: 'ch-primary' }] });

  const cloneClearFalse: Record<string, unknown> = {
    slug: 'cloned-clear-false',
    channels: false,
  };
  await guard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-sync', locale: 'de', data: cloneClearFalse },
    },
    async () => {},
  );
  assert.deepEqual(cloneClearFalse['channels'], { set: [{ documentId: 'ch-primary' }] });

  const twoChannelGuard = createEditorialGuard({
    documents: () => ({
      findOne: async () => ({
        documentId: 'doc-2ch',
        locale: 'de',
        primaryChannel: { id: 10, documentId: 'ch-10' },
        channels: [
          { id: 30, documentId: 'ch-30' },
          { id: 10, documentId: 'ch-10' },
        ],
      }),
      findMany: async () => [],
    }),
  } as never);
  const cloneNewPrimaryOmittedChannels: Record<string, unknown> = {
    slug: 'cloned-new-primary',
    primaryChannel: { id: 20 },
  };
  await twoChannelGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: {
        documentId: 'doc-2ch',
        locale: 'de',
        data: cloneNewPrimaryOmittedChannels,
      },
    },
    async () => {},
  );
  assert.deepEqual(cloneNewPrimaryOmittedChannels['channels'], {
    set: [{ documentId: 'ch-30' }, { documentId: 'ch-10' }, { id: 20 }],
  });

  // Round-12 Finding 1 (single-locale & multi-locale): Strapi Admin autoClone
  // sends `channels: { connect: [], disconnect: [] }` alongside a changed
  // `primaryChannel`. Must preserve existing secondary channels instead of
  // turning `channels` into `{ connect: [newPrimary] }` (which drops them).
  for (const emptyChannelsWrapper of [
    { connect: [], disconnect: [] },
    { connect: [] },
    { disconnect: [] },
    { connect: null, disconnect: null },
  ]) {
    const cloneAdminPayload: Record<string, unknown> = {
      slug: 'cloned-admin-primary',
      primaryChannel: { connect: [{ id: 20, documentId: 'ch-20' }], disconnect: [] },
      channels: emptyChannelsWrapper,
    };
    await twoChannelGuard(
      {
        uid: POST_UID,
        action: 'clone',
        params: { documentId: 'doc-2ch', locale: 'de', data: cloneAdminPayload },
      },
      async () => {},
    );
    assert.deepEqual(
      cloneAdminPayload['channels'],
      { set: [{ documentId: 'ch-30' }, { documentId: 'ch-10' }, { id: 20, documentId: 'ch-20' }] },
      `preserved secondary channels on clone with channels=${JSON.stringify(emptyChannelsWrapper)}`,
    );
  }

  const mlTwoChannelGuard = createEditorialGuard({
    documents: () => ({
      findOne: async () => null,
      findMany: async () => [
        {
          documentId: 'doc-2ch-ml',
          locale: 'de',
          primaryChannel: { id: 10, documentId: 'ch-10' },
          channels: [
            { id: 30, documentId: 'ch-30' },
            { id: 10, documentId: 'ch-10' },
          ],
        },
        {
          documentId: 'doc-2ch-ml',
          locale: 'en',
          primaryChannel: { id: 11, documentId: 'ch-10' },
          channels: [
            { id: 31, documentId: 'ch-30' },
            { id: 11, documentId: 'ch-10' },
          ],
        },
      ],
    }),
  } as never);
  const mlCloneEmptyChannels: Record<string, unknown> = {
    slug: 'cloned-admin-ml',
    primaryChannel: { connect: [{ id: 20 }], disconnect: [] },
    channels: { connect: [], disconnect: [] },
  };
  await mlTwoChannelGuard(
    {
      uid: POST_UID,
      action: 'clone',
      params: { documentId: 'doc-2ch-ml', locale: '*', data: mlCloneEmptyChannels },
    },
    async () => {},
  );
  assert.deepEqual(mlCloneEmptyChannels['channels'], {
    set: [{ id: 30 }, { id: 10 }, { id: 31 }, { id: 11 }, { id: 20 }],
  });
});
