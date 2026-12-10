// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { PrismaService } from '../../prisma/prisma.service';
import { StrapiClient } from '../strapi/strapi.client';
import { PostEngagementCleanupService } from './post-engagement-cleanup.service';

describe('PostEngagementCleanupService query shape', () => {
  it('groups engaged slugs in PostgreSQL instead of scanning all reaction and vote rows into memory', async () => {
    const reactionGroupBy = jest.fn().mockResolvedValue([{ postSlug: 'demo-kept' }]);
    const voteGroupBy = jest.fn().mockResolvedValue([{ postSlug: 'demo-gone' }]);
    const reactionFindMany = jest.fn();
    const voteFindMany = jest.fn();
    const deleteReactions = jest.fn().mockResolvedValue({ count: 2 });
    const deleteVotes = jest.fn().mockResolvedValue({ count: 1 });
    const prisma = {
      postReaction: {
        groupBy: reactionGroupBy,
        findMany: reactionFindMany,
        deleteMany: deleteReactions,
      },
      postPollVote: {
        groupBy: voteGroupBy,
        findMany: voteFindMany,
        deleteMany: deleteVotes,
      },
      $transaction: jest.fn(async (ops: Promise<unknown>[]) => Promise.all(ops)),
    } as unknown as PrismaService;
    const strapi = {
      get: jest.fn().mockResolvedValue({
        data: [{ slug: 'demo-kept' }],
        meta: { pagination: { page: 1, pageSize: 100, pageCount: 1, total: 1 } },
      }),
    } as unknown as StrapiClient;

    const service = new PostEngagementCleanupService(prisma, strapi);
    await expect(service.run()).resolves.toEqual({
      status: 'success',
      removedReactions: 2,
      removedVotes: 1,
    });

    expect(reactionGroupBy).toHaveBeenCalledWith({
      by: ['postSlug'],
      orderBy: { postSlug: 'asc' },
    });
    expect(voteGroupBy).toHaveBeenCalledWith({
      by: ['postSlug'],
      orderBy: { postSlug: 'asc' },
    });
    expect(reactionFindMany).not.toHaveBeenCalled();
    expect(voteFindMany).not.toHaveBeenCalled();
    expect(deleteReactions).toHaveBeenCalledWith({ where: { postSlug: { in: ['demo-gone'] } } });
    expect(deleteVotes).toHaveBeenCalledWith({ where: { postSlug: { in: ['demo-gone'] } } });
  });
});
