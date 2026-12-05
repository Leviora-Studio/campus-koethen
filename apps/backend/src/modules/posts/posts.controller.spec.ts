// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { ApiError } from '../../common/errors/api-error';
import { Env } from '../../config/env.schema';
import { PostsController } from './posts.controller';
import { PostsService } from './posts.service';

const de = { requestedLocale: 'de', resolvedLocale: 'de' } as const;

describe('PostsController channels', () => {
  const inA = { slug: 'kanal-a', location: { slug: 'demo-ort', name: 'Demo-Ort' } };
  const none = { slug: 'kanal-b', location: null };
  const controller = new PostsController(
    {
      getChannels: jest.fn(async () => ({ data: [inA, none], translationFallback: false })),
    } as unknown as PostsService,
    {} as Env,
  );

  it('lists every active channel without a location filter', async () => {
    expect((await controller.channels(de, {})).data).toEqual([inA, none]);
  });

  it('keeps only the channels of the requested location', async () => {
    expect((await controller.channels(de, { location: 'demo-ort' })).data).toEqual([inA]);
    expect((await controller.channels(de, { location: 'unbekannt' })).data).toEqual([]);
  });

  it('rejects a malformed location filter', async () => {
    await expect(controller.channels(de, { location: 'Kein Slug' })).rejects.toBeInstanceOf(
      ApiError,
    );
  });
});

/**
 * Default date window of the event-post route.
 *
 * "Today" is the Europe/Berlin calendar day: just after local midnight the UTC
 * day still names yesterday, and a window taken from it started a day early.
 */
describe('PostsController event range', () => {
  const locale = { requestedLocale: 'de', resolvedLocale: 'de' } as const;

  function harness() {
    const getEvents = jest.fn().mockResolvedValue({
      data: [],
      meta: { page: 1, pageSize: 20, total: 0 },
      translationFallback: false,
    });
    const controller = new PostsController(
      { getEvents } as unknown as PostsService,
      {
        PUBLIC_CALENDAR_API_MAX_RANGE_DAYS: 400,
      } as Env,
    );
    return { controller, getEvents };
  }

  afterEach(() => {
    jest.useRealTimers();
  });

  it('starts the default window on the Berlin day just after local midnight', async () => {
    const { controller, getEvents } = harness();
    // 00:30 CEST on 21 July is still 20 July in UTC.
    jest.useFakeTimers().setSystemTime(new Date('2026-07-20T22:30:00.000Z'));

    await controller.events(locale, {});

    expect(getEvents).toHaveBeenCalledWith(
      locale,
      expect.objectContaining({ from: '2026-07-21', to: '2027-08-25' }),
    );
  });

  it('counts the default end of a range from the given `from`, not from today', async () => {
    const { controller, getEvents } = harness();
    jest.useFakeTimers().setSystemTime(new Date('2026-09-01T09:00:00.000Z'));

    // A start in the past used to get `to = today + max`, a span over the limit.
    await controller.events(locale, { from: '2026-05-01' });

    expect(getEvents).toHaveBeenCalledWith(
      locale,
      expect.objectContaining({ from: '2026-05-01', to: '2027-06-05' }),
    );
  });

  it('still honours an explicit range', async () => {
    const { controller, getEvents } = harness();

    await controller.events(locale, { from: '2026-05-01', to: '2026-05-31' });

    expect(getEvents).toHaveBeenCalledWith(
      locale,
      expect.objectContaining({ from: '2026-05-01', to: '2026-05-31' }),
    );
  });
});
