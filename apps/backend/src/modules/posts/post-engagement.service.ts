// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { Inject, Injectable } from '@nestjs/common';
import { createHash } from 'node:crypto';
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

export interface Engagement {
  reactions: { emoji: string; count: number }[];
  votes: { pollKey: string; optionKey: string; count: number }[];
  myReaction: string | null;
  myVotes: { pollKey: string; optionKey: string }[];
}

const canonical = { requestedLocale: 'de', resolvedLocale: 'de' } as const;

@Injectable()
export class PostEngagementService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly posts: PostsService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  async read(slugs: string[], installation: string | undefined) {
    const where = { postSlug: { in: slugs } };
    const reactionCounts = this.prisma.postReaction.groupBy({
      by: ['postSlug', 'emoji'],
      where,
      orderBy: { postSlug: 'asc' },
      _count: { _all: true },
    });
    const voteCounts = this.prisma.postPollVote.groupBy({
      by: ['postSlug', 'pollKey', 'optionKey'],
      where,
      orderBy: { postSlug: 'asc' },
      _count: { _all: true },
    });
    const [reactions, votes, myReactions, myVotes] =
      installation === undefined
        ? [
            ...(await this.prisma.$transaction([reactionCounts, voteCounts], {
              isolationLevel: 'RepeatableRead',
            })),
            [],
            [],
          ]
        : await this.prisma.$transaction(
            [
              reactionCounts,
              voteCounts,
              this.prisma.postReaction.findMany({
                where: { ...where, installation },
                select: { postSlug: true, emoji: true },
              }),
              this.prisma.postPollVote.findMany({
                where: { ...where, installation },
                select: { postSlug: true, pollKey: true, optionKey: true },
              }),
            ],
            { isolationLevel: 'RepeatableRead' },
          );

    const result = new Map<string, Engagement>(
      slugs.map((slug) => [slug, { reactions: [], votes: [], myReaction: null, myVotes: [] }]),
    );
    for (const row of reactions) {
      result.get(row.postSlug)?.reactions.push({ emoji: row.emoji, count: row._count._all });
    }
    for (const engagement of result.values()) {
      engagement.reactions.sort((a, b) => b.count - a.count || a.emoji.localeCompare(b.emoji));
      if (engagement.reactions.length > MAX_DISTINCT_EMOJIS_PER_POST) {
        engagement.reactions = engagement.reactions.slice(0, MAX_DISTINCT_EMOJIS_PER_POST);
      }
    }
    for (const row of votes) {
      result.get(row.postSlug)?.votes.push({
        pollKey: row.pollKey,
        optionKey: row.optionKey,
        count: row._count._all,
      });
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
      await this.prisma.postReaction.deleteMany({ where: { postSlug, installation } });
      return;
    }

    // Serialize writers per post via a transaction-scoped advisory lock so
    // concurrent requests cannot bypass POST_ENGAGEMENT_MAX_PER_POST or the
    // distinct-emoji ceiling under READ COMMITTED isolation.
    const written = await this.prisma.$transaction(async (tx) => {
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
            EXISTS (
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
    });
    if (written === 0) throw new ApiError('ENGAGEMENT_LIMIT_REACHED');
  }

  async vote(postSlug: string, installation: string, pollKey: string, optionKey: string) {
    const {
      data: { poll },
    } = await this.posts.getPostBySlug(canonical, postSlug);
    if (poll?.key !== pollKey || !poll.options.some((option) => option.key === optionKey)) {
      throw new ApiError('VALIDATION_FAILED');
    }
    // The same ceiling and advisory lock as for reactions, scoped per poll.
    const written = await this.prisma.$transaction(async (tx) => {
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
    });
    if (written === 0) throw new ApiError('ENGAGEMENT_LIMIT_REACHED');
  }
}
