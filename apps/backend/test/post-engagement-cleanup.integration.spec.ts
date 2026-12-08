import { randomBytes } from 'node:crypto';
import { PostEngagementCleanupService } from '../src/modules/posts/post-engagement-cleanup.service';
import { StrapiRequestError, type StrapiClient } from '../src/modules/strapi/strapi.client';
import type { PrismaService } from '../src/prisma/prisma.service';
import { createTestPrisma } from './helpers/database';

jest.setTimeout(60_000);

const kept = 'demo-cleanup-kept';
const deleted = 'demo-cleanup-deleted';

/** A Strapi that publishes [slugs], in pages as Strapi 5 serves them. */
function strapiPublishing(slugs: string[], over: { total?: number } = {}) {
  return {
    get: jest.fn(async (_path: string, query: Record<string, unknown>) => {
      const { page, pageSize } = query['pagination'] as { page: number; pageSize: number };
      return {
        data: slugs.slice((page - 1) * pageSize, page * pageSize).map((slug) => ({ slug })),
        meta: {
          pagination: {
            page,
            pageSize,
            pageCount: Math.max(1, Math.ceil(slugs.length / pageSize)),
            total: over.total ?? slugs.length,
          },
        },
      };
    }),
  } as unknown as StrapiClient;
}

/**
 * A Strapi whose list changes right after it served page 1, the way an
 * editor's change lands between two page reads.
 */
function strapiChangingAfterPageOne(slugs: string[], change: (current: string[]) => string[]) {
  let current = slugs;
  return {
    get: jest.fn(async (_path: string, query: Record<string, unknown>) => {
      const { page, pageSize } = query['pagination'] as { page: number; pageSize: number };
      const served = current;
      if (page === 1 && served === slugs) current = change(current);
      return {
        data: served.slice((page - 1) * pageSize, page * pageSize).map((slug) => ({ slug })),
        meta: {
          pagination: {
            page,
            pageSize,
            pageCount: Math.max(1, Math.ceil(served.length / pageSize)),
            total: served.length,
          },
        },
      };
    }),
  } as unknown as StrapiClient;
}

describe('post engagement cleanup with isolated PostgreSQL', () => {
  const prisma = createTestPrisma();
  const installation = randomBytes(32).toString('hex');

  async function engage(postSlug: string): Promise<void> {
    await prisma.postReaction.create({ data: { postSlug, installation, emoji: '👍' } });
    await prisma.postPollVote.create({
      data: { postSlug, pollKey: 'demo-poll', installation, optionKey: 'first' },
    });
  }

  async function remaining(postSlug: string): Promise<number> {
    return (
      (await prisma.postReaction.count({ where: { postSlug } })) +
      (await prisma.postPollVote.count({ where: { postSlug } }))
    );
  }

  beforeEach(async () => {
    await prisma.postReaction.deleteMany({});
    await prisma.postPollVote.deleteMany({});
    await engage(kept);
    await engage(deleted);
  });
  afterAll(async () => {
    await prisma.$disconnect();
  });

  it('removes the reactions and votes of a post Strapi no longer has', async () => {
    // 150 published posts, so the list spans two Strapi pages.
    const published = [kept, ...Array.from({ length: 149 }, (_, i) => `demo-post-${i}`)];
    const cleanup = new PostEngagementCleanupService(
      prisma as PrismaService,
      strapiPublishing(published),
    );

    await expect(cleanup.run()).resolves.toEqual({
      status: 'success',
      removedReactions: 1,
      removedVotes: 1,
    });
    expect(await remaining(deleted)).toBe(0);
    expect(await remaining(kept)).toBe(2);
  });

  it('deletes nothing when Strapi lists no post at all', async () => {
    // AGENTS.md §4: an empty answer never wipes the last good state.
    const cleanup = new PostEngagementCleanupService(prisma as PrismaService, strapiPublishing([]));

    await expect(cleanup.run()).resolves.toMatchObject({ status: 'skipped' });
    expect(await remaining(kept)).toBe(2);
    expect(await remaining(deleted)).toBe(2);
  });

  it('deletes nothing when the list is incomplete', async () => {
    const cleanup = new PostEngagementCleanupService(
      prisma as PrismaService,
      strapiPublishing([kept], { total: 5 }),
    );

    await expect(cleanup.run()).resolves.toMatchObject({ status: 'skipped' });
    expect(await remaining(deleted)).toBe(2);
  });

  describe('a change between two page reads', () => {
    // Offset pages: whatever moves before page 2 shifts it, and the first row
    // of page 2 — here the post that keeps its reactions — is never read.
    const posts = [
      ...Array.from({ length: 100 }, (_, i) => `demo-post-${i}`),
      kept,
      ...Array.from({ length: 49 }, (_, i) => `demo-late-post-${i}`),
    ];

    it('deletes nothing when a post was deleted meanwhile', async () => {
      const cleanup = new PostEngagementCleanupService(
        prisma as PrismaService,
        strapiChangingAfterPageOne(posts, (current) =>
          current.filter((slug) => slug !== 'demo-post-5'),
        ),
      );

      await expect(cleanup.run()).resolves.toMatchObject({ status: 'skipped' });
      expect(await remaining(kept)).toBe(2);
    });

    it('deletes nothing when a post was republished meanwhile', async () => {
      // Strapi 5 republishes as a new row with a new id, at the end of the list.
      const cleanup = new PostEngagementCleanupService(
        prisma as PrismaService,
        strapiChangingAfterPageOne(posts, (current) => [
          ...current.filter((slug) => slug !== 'demo-post-5'),
          'demo-post-5',
        ]),
      );

      await expect(cleanup.run()).resolves.toMatchObject({ status: 'skipped' });
      expect(await remaining(kept)).toBe(2);
    });

    it('deletes nothing when one post was deleted and another added meanwhile', async () => {
      const cleanup = new PostEngagementCleanupService(
        prisma as PrismaService,
        strapiChangingAfterPageOne(posts, (current) => [
          ...current.filter((slug) => slug !== 'demo-post-5'),
          'demo-new-post',
        ]),
      );

      await expect(cleanup.run()).resolves.toMatchObject({ status: 'skipped' });
      expect(await remaining(kept)).toBe(2);
    });
  });

  it('deletes nothing when Strapi cannot be read', async () => {
    const failing = {
      get: jest.fn(async () => {
        throw new StrapiRequestError('unavailable', 'demo outage');
      }),
    } as unknown as StrapiClient;
    const cleanup = new PostEngagementCleanupService(prisma as PrismaService, failing);

    await expect(cleanup.run()).resolves.toMatchObject({ status: 'failed' });
    expect(await remaining(deleted)).toBe(2);
  });

  it('asks Strapi only for the slugs', async () => {
    const strapi = strapiPublishing([kept, deleted]);
    const get = jest.spyOn(strapi, 'get');
    await new PostEngagementCleanupService(prisma as PrismaService, strapi).run();

    expect(get).toHaveBeenCalledWith('/api/posts', expect.objectContaining({ fields: ['slug'] }));
  });
});
