import type { Env } from '../../config/env.schema';
import type { PrismaService } from '../../prisma/prisma.service';
import {
  MAX_CONCURRENT_ENGAGEMENT_WRITES,
  MAX_QUEUED_ENGAGEMENT_WRITES,
  PRESET_REACTION_EMOJIS,
  PostEngagementService,
} from './post-engagement.service';
import type { PostsService } from './posts.service';

describe('PostEngagementService hardening', () => {
  const posts = {
    getPostBySlug: jest.fn(async () => ({
      data: { poll: { key: 'p1', options: [{ key: 'a' }] } },
    })),
  } as unknown as PostsService;
  const env = { POST_ENGAGEMENT_MAX_PER_POST: 10_000 } as unknown as Env;

  it('exports the curated preset reaction emojis exempt from custom-emoji slot exhaustion', () => {
    expect([...PRESET_REACTION_EMOJIS]).toEqual(['👍', '❤️', '🎉', '😂', '😮', '😢']);
  });

  it('bounds concurrent DB transactions and sheds load once the write queue is full', async () => {
    let release!: () => void;
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    let activeTx = 0;
    let peakTx = 0;
    const prisma = {
      $transaction: jest.fn(async () => {
        activeTx += 1;
        if (activeTx > peakTx) peakTx = activeTx;
        await gate;
        activeTx -= 1;
        return 1;
      }),
    } as unknown as PrismaService;
    const service = new PostEngagementService(prisma, posts, env);

    const totalCapacity = MAX_CONCURRENT_ENGAGEMENT_WRITES + MAX_QUEUED_ENGAGEMENT_WRITES;
    const inflight = Array.from({ length: totalCapacity }, (_, i) =>
      service.react('demo', String(i).padStart(64, '0'), '👍'),
    );
    await Promise.resolve();
    await Promise.resolve();

    expect(peakTx).toBe(MAX_CONCURRENT_ENGAGEMENT_WRITES);
    await expect(service.react('demo', 'f'.repeat(64), '👍')).rejects.toMatchObject({
      code: 'UPSTREAM_UNAVAILABLE',
    });

    release();
    await Promise.all(inflight);
    expect(peakTx).toBe(MAX_CONCURRENT_ENGAGEMENT_WRITES);
  });

  it('caches public reaction/vote aggregates briefly and invalidates them on write', async () => {
    const groupByReaction = jest.fn(async () => [
      { postSlug: 'demo', emoji: '👍', _count: { _all: 3 } },
    ]);
    const groupByVote = jest.fn(async () => []);
    const findReactions = jest.fn(async () => [{ postSlug: 'demo', emoji: '👍' }]);
    const findVotes = jest.fn(async () => []);
    const prisma = {
      postReaction: {
        groupBy: groupByReaction,
        findMany: findReactions,
        deleteMany: jest.fn(async () => ({ count: 1 })),
      },
      postPollVote: {
        groupBy: groupByVote,
        findMany: findVotes,
      },
      $transaction: jest.fn(async (arg: unknown) => {
        if (typeof arg === 'function') {
          return (arg as (tx: unknown) => Promise<number>)({
            $executeRaw: jest.fn(async () => 1),
          });
        }
        return Promise.all(arg as Promise<unknown>[]);
      }),
    } as unknown as PrismaService;

    const service = new PostEngagementService(prisma, posts, env);
    const first = await service.read(['demo'], undefined);
    const second = await service.read(['demo'], undefined);
    expect(first['demo']?.reactions).toEqual([{ emoji: '👍', count: 3 }]);
    expect(second['demo']?.reactions).toEqual([{ emoji: '👍', count: 3 }]);
    expect(groupByReaction).toHaveBeenCalledTimes(1);

    // Writing invalidates the cached aggregate for that post.
    await service.react('demo', 'a'.repeat(64), null);
    await service.read(['demo'], undefined);
    expect(groupByReaction).toHaveBeenCalledTimes(2);
  });
});
