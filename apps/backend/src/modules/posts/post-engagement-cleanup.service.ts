// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { Injectable } from '@nestjs/common';
import { PrismaService } from '../../prisma/prisma.service';
import { parseStrapiList, STRAPI_LIST_PAGE_SIZE, StrapiClient } from '../strapi/strapi.client';

export interface EngagementCleanupResult {
  status: 'success' | 'skipped' | 'failed';
  removedReactions: number;
  removedVotes: number;
}

/**
 * Most pages of posts read per run: 100,000 posts. The post archive only
 * grows, so the catalogue bound of `listAll` (2,000) would one day cut it —
 * and a cut list would delete the reactions of every older post.
 */
const MAX_POST_PAGES = 1_000;

/** Slugs deleted per statement, to keep each `IN` list bounded. */
const DELETE_CHUNK = 500;

/**
 * Removes reactions and poll votes of posts that Strapi no longer has.
 *
 * The rows carry an installation hash and nothing else needs them once their
 * post is gone; a later post that reuses the slug would otherwise start with
 * the old counts. Unpublishing a post counts as gone: its counts start over
 * if it is published again.
 *
 * Deleting is only ever based on a complete, non-empty list (AGENTS.md §4): an
 * empty answer, a page that fails validation, a list shorter than Strapi's own
 * total or a failed request deletes nothing.
 */
@Injectable()
export class PostEngagementCleanupService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly strapi: StrapiClient,
  ) {}

  async run(): Promise<EngagementCleanupResult> {
    const nothing = { removedReactions: 0, removedVotes: 0 };

    // Read what has engagement BEFORE asking Strapi: every row here was
    // written for a post that existed then, so a post published meanwhile is
    // in the list below and a brand-new post's first reaction is not in here.
    const engaged = await this.engagedSlugs();
    if (engaged.size === 0) return { status: 'success', ...nothing };

    let published: Set<string> | null;
    try {
      published = await this.publishedSlugs();
    } catch {
      return { status: 'failed', ...nothing };
    }
    if (published === null || published.size === 0) return { status: 'skipped', ...nothing };

    const gone = [...engaged].filter((slug) => !published.has(slug));
    let removedReactions = 0;
    let removedVotes = 0;
    for (let index = 0; index < gone.length; index += DELETE_CHUNK) {
      const postSlug = { in: gone.slice(index, index + DELETE_CHUNK) };
      const [reactions, votes] = await this.prisma.$transaction([
        this.prisma.postReaction.deleteMany({ where: { postSlug } }),
        this.prisma.postPollVote.deleteMany({ where: { postSlug } }),
      ]);
      removedReactions += reactions.count;
      removedVotes += votes.count;
    }
    return { status: 'success', removedReactions, removedVotes };
  }

  private async engagedSlugs(): Promise<Set<string>> {
    const [reactions, votes] = await Promise.all([
      this.prisma.postReaction.findMany({ distinct: ['postSlug'], select: { postSlug: true } }),
      this.prisma.postPollVote.findMany({ distinct: ['postSlug'], select: { postSlug: true } }),
    ]);
    return new Set([...reactions, ...votes].map((row) => row.postSlug));
  }

  /** Every published post slug, or null when the list is not provably complete. */
  private async publishedSlugs(): Promise<Set<string> | null> {
    const slugs = new Set<string>();
    let rows = 0;
    for (let page = 1; page <= MAX_POST_PAGES; page += 1) {
      const response = parseStrapiList(
        await this.strapi.get<unknown>('/api/posts', {
          fields: ['slug'],
          sort: ['id:asc'],
          pagination: { page, pageSize: STRAPI_LIST_PAGE_SIZE },
        }),
      );
      for (const entry of response.data) {
        const slug = entry['slug'];
        if (typeof slug !== 'string' || slug.length === 0) return null;
        slugs.add(slug);
      }
      rows += response.data.length;
      const pagination = response.meta?.pagination;
      if (!pagination) return null;
      if (page >= pagination.pageCount) {
        return rows === pagination.total ? slugs : null;
      }
    }
    return null;
  }
}
