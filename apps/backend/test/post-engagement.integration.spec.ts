import { randomBytes } from 'node:crypto';
import type { Env } from '../src/config/env.schema';
import { PostEngagementController } from '../src/modules/posts/post-engagement.controller';
import {
  installationHash,
  PostEngagementService,
} from '../src/modules/posts/post-engagement.service';
import type { PostsService } from '../src/modules/posts/posts.service';
import type { PrismaService } from '../src/prisma/prisma.service';
import { createTestPrisma } from './helpers/database';

jest.setTimeout(60_000);

const post = 'demo-post-engagement';
const poll = {
  key: 'demo-poll',
  options: [{ key: 'first' }, { key: 'second' }],
};
const browser = 'https://example.test';

describe('post engagement with isolated PostgreSQL', () => {
  const prisma = createTestPrisma();
  const getPostBySlug = jest.fn(async () => ({ data: { poll } }));
  const service = (maxPerPost: number) =>
    new PostEngagementService(
      prisma as PrismaService,
      { getPostBySlug } as unknown as PostsService,
      { POST_ENGAGEMENT_MAX_PER_POST: maxPerPost } as unknown as Env,
    );
  const app = new PostEngagementController(service(10_000));

  beforeEach(async () => {
    await prisma.postReaction.deleteMany({ where: { postSlug: post } });
    await prisma.postPollVote.deleteMany({ where: { postSlug: post } });
  });
  afterAll(async () => {
    await prisma.$disconnect();
  });

  it('validates writes and counts one current reaction and vote per installation', async () => {
    const a = randomBytes(32).toString('hex');
    const b = randomBytes(32).toString('hex');

    await expect(app.react(post, { emoji: '👍' }, a, browser)).rejects.toThrow();
    await expect(app.react(post, { emoji: 'a' }, a)).rejects.toThrow();
    await expect(app.react(post, { emoji: '👍' })).rejects.toThrow();

    await Promise.all([
      app.react(post, { emoji: '👍' }, a),
      app.react(post, { emoji: '👍' }, a),
      app.react(post, { emoji: '🧑‍🎓' }, b),
      app.vote(post, { pollKey: poll.key, optionKey: 'first' }, a),
      app.vote(post, { pollKey: poll.key, optionKey: 'first' }, a),
    ]);
    await expect(app.vote(post, { pollKey: poll.key, optionKey: 'invalid' }, a)).rejects.toThrow();
    await app.vote(post, { pollKey: poll.key, optionKey: 'second' }, a);
    await app.react(post, { emoji: '🧑‍🎓' }, a);

    expect((await app.read(post, a)).data[post]).toEqual({
      reactions: [{ emoji: '🧑‍🎓', count: 2 }],
      myReaction: '🧑‍🎓',
      votes: [{ pollKey: poll.key, optionKey: 'second', count: 1 }],
      myVotes: [{ pollKey: poll.key, optionKey: 'second' }],
    });
    expect((await app.read(post)).data[post]?.myReaction).toBeNull();
    expect(await prisma.postReaction.count({ where: { installation: installationHash(a) } })).toBe(
      1,
    );

    await app.react(post, { emoji: null }, a);
    expect((await app.read(post, a)).data[post]?.reactions).toEqual([{ emoji: '🧑‍🎓', count: 1 }]);
  });

  // Any client can make up installation IDs, so every new one used to add a
  // row for good. A post now takes at most a fixed number of reactions and,
  // per poll, of votes. The ceiling counts installations, not addresses:
  // students behind one campus NAT address are not limited by it.
  it('takes new installations only up to the ceiling per post', async () => {
    const small = new PostEngagementController(service(2));
    const [a, b, c] = [1, 2, 3].map(() => randomBytes(32).toString('hex')) as [
      string,
      string,
      string,
    ];

    await small.react(post, { emoji: '👍' }, a);
    await small.react(post, { emoji: '👍' }, b);
    await expect(small.react(post, { emoji: '👍' }, c)).rejects.toMatchObject({
      code: 'ENGAGEMENT_LIMIT_REACHED',
    });
    // Installations already counted keep changing and withdrawing.
    await small.react(post, { emoji: '🎉' }, a);
    await small.react(post, { emoji: null }, b);
    await small.react(post, { emoji: '👍' }, c);

    await small.vote(post, { pollKey: poll.key, optionKey: 'first' }, a);
    await small.vote(post, { pollKey: poll.key, optionKey: 'first' }, b);
    await expect(
      small.vote(post, { pollKey: poll.key, optionKey: 'first' }, c),
    ).rejects.toMatchObject({ code: 'ENGAGEMENT_LIMIT_REACHED' });
    await small.vote(post, { pollKey: poll.key, optionKey: 'second' }, a);

    expect(await prisma.postReaction.count({ where: { postSlug: post } })).toBe(2);
    expect(await prisma.postPollVote.count({ where: { postSlug: post } })).toBe(2);
    expect((await small.read(post, a)).data[post]?.votes).toEqual([
      { pollKey: poll.key, optionKey: 'first', count: 1 },
      { pollKey: poll.key, optionKey: 'second', count: 1 },
    ]);
  });

  it('enforces the engagement ceiling strictly under concurrent writes without TOCTOU overflow', async () => {
    const small = new PostEngagementController(service(2));
    const tokens = Array.from({ length: 10 }, () => randomBytes(32).toString('hex'));

    const reactionResults = await Promise.allSettled(
      tokens.map((t) => small.react(post, { emoji: '👍' }, t)),
    );
    expect(reactionResults.filter((r) => r.status === 'fulfilled')).toHaveLength(2);
    expect(await prisma.postReaction.count({ where: { postSlug: post } })).toBe(2);

    const voteResults = await Promise.allSettled(
      tokens.map((t) => small.vote(post, { pollKey: poll.key, optionKey: 'first' }, t)),
    );
    expect(voteResults.filter((r) => r.status === 'fulfilled')).toHaveLength(2);
    expect(await prisma.postPollVote.count({ where: { postSlug: post } })).toBe(2);
  });

  it('caps distinct emojis per post to prevent unbounded read/render cardinality', async () => {
    const emojis = [
      '😀',
      '😃',
      '😄',
      '😁',
      '😆',
      '😅',
      '🤣',
      '😂',
      '🙂',
      '🙃',
      '😉',
      '😊',
      '😇',
      '🥰',
      '😍',
      '🤩',
      '😘',
      '😗',
      '😚',
      '😙',
      '🥲',
      '😋',
      '😛',
      '😜',
    ];
    const tokens = Array.from({ length: emojis.length + 2 }, () => randomBytes(32).toString('hex'));

    for (let i = 0; i < emojis.length; i += 1) {
      await app.react(post, { emoji: emojis[i]! }, tokens[i]);
    }

    // A 25th distinct emoji is rejected even when total reactions are far below 10,000.
    await expect(app.react(post, { emoji: '🤪' }, tokens[emojis.length])).rejects.toMatchObject({
      code: 'ENGAGEMENT_LIMIT_REACHED',
    });

    // Reacting with an already-present emoji still succeeds.
    await app.react(post, { emoji: '😀' }, tokens[emojis.length]);

    // An installation that is the sole holder of an emoji can still switch to a new one.
    await app.react(post, { emoji: '🤪' }, tokens[1]);

    const read = (await app.read(post)).data[post]!;
    expect(read.reactions).toHaveLength(24);

    // Standard preset reactions remain usable even when 24 obscure emojis fill
    // the custom-emoji slots (prevents trivial 24-request denial-of-engagement).
    const presetToken = randomBytes(32).toString('hex');
    await app.react(post, { emoji: '👍' }, presetToken);
    expect((await app.read(post, presetToken)).data[post]?.myReaction).toBe('👍');
  });
});
