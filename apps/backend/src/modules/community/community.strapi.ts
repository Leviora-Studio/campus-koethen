// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { z } from 'zod';
import { sanitizeBlocks } from '../../common/content/content-blocks';
import {
  CommunityCategoryDto,
  CommunityGroupFlagsDto,
  CommunityGuidelinesDto,
} from './community.types';

/**
 * Validation of the community content types at the backend trust boundary.
 *
 * Strapi validates the same fields on save, but this runs anyway: a single
 * invalid entry is dropped, never taking the rest of the list down, and
 * never reaching the app (AGENTS.md §4). Nothing is logged — the services of
 * this project write no application logs (AGENTS.md §3).
 */

const SLUG_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;

/** The only accepted join link: Talk on the university's Nextcloud. */
export const JOIN_URL_PATTERN = /^https:\/\/cloud\.hs-anhalt\.de\/call\/[A-Za-z0-9]{4,64}$/;

const categorySchema = z.object({
  slug: z.string().max(80).regex(SLUG_PATTERN),
  name: z.string().trim().min(1).max(80),
  isActive: z.boolean().optional(),
  sortOrder: z.number().int().optional(),
});

const flagSchema = z.object({
  joinUrl: z.string().regex(JOIN_URL_PATTERN),
  kind: z.enum(['recommended', 'hidden']),
  sortOrder: z.number().int().optional(),
});

const guidelinesSchema = z.object({
  title: z.string().trim().min(1).max(120),
  body: z.array(z.unknown()).min(1),
});

type Category = z.infer<typeof categorySchema> & { sortOrder: number };

function validCategories(entries: unknown[]): Category[] {
  const seen = new Set<string>();
  const result: Category[] = [];
  for (const raw of entries) {
    const parsed = categorySchema.safeParse(raw);
    if (!parsed.success || parsed.data.isActive === false || seen.has(parsed.data.slug)) continue;
    seen.add(parsed.data.slug);
    result.push({ ...parsed.data, name: parsed.data.name, sortOrder: parsed.data.sortOrder ?? 0 });
  }
  return result;
}

/**
 * Maps the canonical German categories and overlays a translation keyed by
 * the non-localised slug. An untranslated entry keeps its German name and
 * sets `translationFallback`.
 */
export function mapCategories(
  canonical: unknown[],
  translated: unknown[] | null,
): { data: CommunityCategoryDto[]; translationFallback: boolean } {
  const base = validCategories(canonical);
  const overlay = new Map<string, string>();
  if (translated) {
    for (const entry of validCategories(translated)) overlay.set(entry.slug, entry.name);
  }
  let translationFallback = false;
  const data = base
    .sort(
      (a, b) =>
        a.sortOrder - b.sortOrder ||
        a.name.localeCompare(b.name, 'de') ||
        a.slug.localeCompare(b.slug),
    )
    .map((entry) => {
      let name = entry.name;
      if (translated) {
        const localised = overlay.get(entry.slug);
        if (localised) name = localised;
        else translationFallback = true;
      }
      return { slug: entry.slug, name };
    });
  return { data, translationFallback };
}

/** Recommended and hidden groups; a group that is both counts as hidden. */
export function mapGroupFlags(entries: unknown[]): CommunityGroupFlagsDto {
  const recommended = new Map<string, number>();
  const hidden = new Set<string>();
  for (const raw of entries) {
    const parsed = flagSchema.safeParse(raw);
    if (!parsed.success) continue;
    const { joinUrl, kind, sortOrder } = parsed.data;
    if (kind === 'hidden') hidden.add(joinUrl);
    else if (!recommended.has(joinUrl)) recommended.set(joinUrl, sortOrder ?? 0);
  }
  return {
    recommended: [...recommended]
      .filter(([joinUrl]) => !hidden.has(joinUrl))
      .map(([joinUrl, sortOrder]) => ({ joinUrl, sortOrder }))
      .sort((a, b) => a.sortOrder - b.sortOrder || a.joinUrl.localeCompare(b.joinUrl)),
    hidden: [...hidden].sort().map((joinUrl) => ({ joinUrl })),
  };
}

/** Published guidelines, or `null` when there is nothing usable to show. */
export function mapGuidelines(raw: unknown): {
  data: CommunityGuidelinesDto | null;
  droppedBlockTypes: string[];
} {
  const parsed = guidelinesSchema.safeParse(raw);
  if (!parsed.success) return { data: null, droppedBlockTypes: [] };
  const { blocks, droppedBlockTypes } = sanitizeBlocks(parsed.data.body);
  if (blocks.length === 0) return { data: null, droppedBlockTypes };
  return { data: { title: parsed.data.title, body: blocks }, droppedBlockTypes };
}
