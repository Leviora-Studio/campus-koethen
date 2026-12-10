// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { Inject, Injectable } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { TtlCache } from '../../common/cache/ttl-cache';
import { ApiError } from '../../common/errors/api-error';
import { ENV } from '../../config/app-config.module';
import type { Env } from '../../config/env.schema';
import { PrismaService } from '../../prisma/prisma.service';
import { PostsService } from './posts.service';

export function installationHash(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

/**
 * Maximum number of distinct emojis any single post may accumulate.
 *
 * `rgiEmoji` accepts thousands of Unicode sequences; without a distinct-emoji
 * ceiling per post, an unauthenticated client could add thousands of distinct
 * emojis and inflate every uncached `/v1/app/post-engagement` feed batch.
 */
export const MAX_DISTINCT_EMOJIS_PER_POST = 24;

/**
 * Standard preset emojis shown by the mobile client.
 *
 * These are always exempt from {@link MAX_DISTINCT_EMOJIS_PER_POST} slot
 * exhaustion so a spray of 24 obscure Unicode emojis on a newly published post
 * cannot lock legitimate students out of the primary reaction buttons.
 */
export const PRESET_REACTION_EMOJIS: ReadonlySet<string> = new Set([
  '👍',
  '❤️',
  '🎉',
  '😂',
  '😮',
  '😢',
]);

/**
 * Ceiling on simultaneous engagement write transactions in this process.
 *
 * Kept strictly below `API_DATABASE_TIMEOUTS.maxConnections` (20) so a burst
 * of advisory-lock-serialised reaction/vote writes can never starve the DB
 * pool for public read endpoints. Additional bursts wait in a bounded in-memory
 * queue ({@link MAX_QUEUED_ENGAGEMENT_WRITES}) holding zero DB connections.
 */
export const MAX_CONCURRENT_ENGAGEMENT_WRITES = 8;
export const MAX_QUEUED_ENGAGEMENT_WRITES = 32;

const AGGREGATE_CACHE_TTL_MS = 3_000;
const AGGREGATE_CACHE_MAX_ENTRIES = 256;

interface PublicAggregate {
  reactions: { emoji: string; count: number }[];
  votes: { pollKey: string; optionKey: string; count: number }[];
}

export interface Engagement {
  reactions: { emoji: string; count: number }[];
  votes: { pollKey: string; optionKey: string; count: number }[];
  myReaction: string | null;
  myVotes: { pollKey: string; optionKey: string }[];
}

const canonical = { requestedLocale: 'de', resolvedLocale: 'de' } as const;

@Injectable()
export class PostEngagementService {
  private readonly aggregateCache = new TtlCache<PublicAggregate>(
    AGGREGATE_CACHE_TTL_MS,
    AGGREGATE_CACHE_MAX_ENTRIES,
  );
  private activeWrites = 0;
  private readonly writeQueue: Array<() => void> = [];

  constructor(
    private readonly prisma: PrismaService,
    private readonly posts: PostsService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  private async withWriteSlot<T>(work: () => Promise<T>): Promise<T> {
    if (this.activeWrites >= MAX_CONCURRENT_ENGAGEMENT_WRITES) {
      if (this.writeQueue.length >= MAX_QUEUED_ENGAGEMENT_WRITES) {
        throw new ApiError('UPSTREAM_UNAVAILABLE');
      }
      await new Promise<void>((resolve) => {
        this.writeQueue.push(resolve);
      });
    } else {
      this.activeWrites += 1;
    }
    try {
      return await work();
    } finally {
      const next = this.writeQueue.shift();
      if (next) {
        next();
      } else {
        this.activeWrites -= 1;
      }
    }
  }

  async read(slugs: string[], installation: string | undefined) {
    const result = new Map<string, Engagement>();
    const missingSlugs: string[] = [];

    for (const slug of slugs) {
      const cached = this.aggregateCache.peek(slug);
      if (cached) {
        result.set(slug, {
          reactions: cached.reactions.map((entry) => ({ ...entry })),
          votes: cached.votes.map((entry) => ({ ...entry })),
          myReaction: null,
          myVotes: [],
        });
      } else {
        result.set(slug, { reactions: [], votes: [], myReaction: null, myVotes: [] });
        missingSlugs.push(slug);
      }
    }

    const whereAll = { postSlug: { in: slugs } };
    const whereMissing = { postSlug: { in: missingSlugs } };

    let reactions: Array<{ postSlug: string; emoji: string; _count: { _all: number } }> = [];
    let votes: Array<{
      postSlug: string;
      pollKey: string;
      optionKey: string;
      _count: { _all: number };
    }> = [];
    let myReactions: Array<{ postSlug: string; emoji: string }> = [];
    let myVotes: Array<{ postSlug: string; pollKey: string; optionKey: string }> = [];

    if (missingSlugs.length > 0) {
      const reactionCounts = this.prisma.postReaction.groupBy({
        by: ['postSlug', 'emoji'],
        where: whereMissing,
        orderBy: { postSlug: 'asc' },
        _count: { _all: true },
      });
      const voteCounts = this.prisma.postPollVote.groupBy({
        by: ['postSlug', 'pollKey', 'optionKey'],
        where: whereMissing,
        orderBy: { postSlug: 'asc' },
        _count: { _all: true },
      });

      if (installation === undefined) {
        [reactions, votes] = await this.prisma.$transaction([reactionCounts, voteCounts], {
          isolationLevel: 'RepeatableRead',
        });
      } else {
        [reactions, votes, myReactions, myVotes] = await this.prisma.$transaction(
          [
            reactionCounts,
            voteCounts,
            this.prisma.postReaction.findMany({
              where: { ...whereAll, installation },
              select: { postSlug: true, emoji: true },
            }),
            this.prisma.postPollVote.findMany({
              where: { ...whereAll, installation },
              select: { postSlug: true, pollKey: true, optionKey: true },
            }),
          ],
          { isolationLevel: 'RepeatableRead' },
        );
      }

      const maxReturnedReactions = MAX_DISTINCT_EMOJIS_PER_POST + PRESET_REACTION_EMOJIS.size;
      for (const row of reactions) {
        result.get(row.postSlug)?.reactions.push({ emoji: row.emoji, count: row._count._all });
      }
      for (const row of votes) {
        result.get(row.postSlug)?.votes.push({
          pollKey: row.pollKey,
          optionKey: row.optionKey,
          count: row._count._all,
        });
      }
      for (const slug of missingSlugs) {
        const engagement = result.get(slug);
        if (!engagement) continue;
        engagement.reactions.sort((a, b) => b.count - a.count || a.emoji.localeCompare(b.emoji));
        if (engagement.reactions.length > maxReturnedReactions) {
          engagement.reactions = engagement.reactions.slice(0, maxReturnedReactions);
        }
        this.aggregateCache.set(slug, {
          reactions: engagement.reactions.map((entry) => ({ ...entry })),
          votes: engagement.votes.map((entry) => ({ ...entry })),
        });
      }
    } else if (installation !== undefined) {
      [myReactions, myVotes] = await Promise.all([
        this.prisma.postReaction.findMany({
          where: { ...whereAll, installation },
          select: { postSlug: true, emoji: true },
        }),
        this.prisma.postPollVote.findMany({
          where: { ...whereAll, installation },
          select: { postSlug: true, pollKey: true, optionKey: true },
        }),
      ]);
    }

    for (const row of myReactions) {
      const engagement = result.get(row.postSlug);
      if (engagement) engagement.myReaction = row.emoji;
    }
    for (const row of myVotes) {
      result.get(row.postSlug)?.myVotes.push({ pollKey: row.pollKey, optionKey: row.optionKey });
    }
    return Object.fromEntries(result);
  }

  async react(postSlug: string, installation: string, emoji: string | null) {
    await this.posts.getPostBySlug(canonical, postSlug);
    if (emoji === null) {
      await this.withWriteSlot(() =>
        this.prisma.postReaction.deleteMany({ where: { postSlug, installation } }),
      );
      this.aggregateCache.delete(postSlug);
      return;
    }

    const isPreset = PRESET_REACTION_EMOJIS.has(emoji);

    // Serialize writers per post via a transaction-scoped advisory lock so
    // concurrent requests cannot bypass POST_ENGAGEMENT_MAX_PER_POST or the
    // distinct-emoji ceiling under READ COMMITTED isolation.
    const written = await this.withWriteSlot(() =>
      this.prisma.$transaction(async (tx) => {
        await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${`post_reaction:${postSlug}`}))`;
        return tx.$executeRaw`
          INSERT INTO "post_reactions" ("postSlug", "installation", "emoji")
          SELECT ${postSlug}, ${installation}, ${emoji}
          WHERE (
              EXISTS (
                SELECT 1 FROM "post_reactions"
                WHERE "postSlug" = ${postSlug} AND "installation" = ${installation}
              )
              OR (SELECT count(*) FROM "post_reactions" WHERE "postSlug" = ${postSlug})
                < ${this.env.POST_ENGAGEMENT_MAX_PER_POST}
            )
            AND (
              ${isPreset}
              OR EXISTS (
                SELECT 1 FROM "post_reactions"
                WHERE "postSlug" = ${postSlug} AND "emoji" = ${emoji}
                  AND "installation" <> ${installation}
              )
              OR (
                SELECT count(DISTINCT "emoji") FROM "post_reactions"
                WHERE "postSlug" = ${postSlug} AND "installation" <> ${installation}
              ) < ${MAX_DISTINCT_EMOJIS_PER_POST}
            )
          ON CONFLICT ("postSlug", "installation") DO UPDATE SET "emoji" = EXCLUDED."emoji"
        `;
      }),
    );
    if (written === 0) throw new ApiError('ENGAGEMENT_LIMIT_REACHED');
    this.aggregateCache.delete(postSlug);
  }

  async vote(postSlug: string, installation: string, pollKey: string, optionKey: string) {
    const {
      data: { poll },
    } = await this.posts.getPostBySlug(canonical, postSlug);
    if (poll?.key !== pollKey || !poll.options.some((option) => option.key === optionKey)) {
      throw new ApiError('VALIDATION_FAILED');
    }
    // The same ceiling and advisory lock as for reactions, scoped per poll.
    const written = await this.withWriteSlot(() =>
      this.prisma.$transaction(async (tx) => {
        await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${`post_poll:${postSlug}:${pollKey}`}))`;
        return tx.$executeRaw`
          INSERT INTO "post_poll_votes" ("postSlug", "pollKey", "installation", "optionKey")
          SELECT ${postSlug}, ${pollKey}, ${installation}, ${optionKey}
          WHERE EXISTS (
              SELECT 1 FROM "post_poll_votes"
              WHERE "postSlug" = ${postSlug} AND "pollKey" = ${pollKey}
                AND "installation" = ${installation}
            )
            OR (
              SELECT count(*) FROM "post_poll_votes"
              WHERE "postSlug" = ${postSlug} AND "pollKey" = ${pollKey}
            ) < ${this.env.POST_ENGAGEMENT_MAX_PER_POST}
          ON CONFLICT ("postSlug", "pollKey", "installation")
          DO UPDATE SET "optionKey" = EXCLUDED."optionKey"
        `;
      }),
    );
    if (written === 0) throw new ApiError('ENGAGEMENT_LIMIT_REACHED');
    this.aggregateCache.delete(postSlug);
  }
}
