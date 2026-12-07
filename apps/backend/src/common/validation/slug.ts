// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/** The slug format the CMS enforces on every content type with a slug. */
const SLUG_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;

/**
 * Whether [value] can be a slug of a content type whose CMS schema allows at
 * most [maxLength] characters. A path that cannot name an entry is answered
 * as "not found" before it reaches the CMS or a cache key.
 */
export function isSlug(value: string, maxLength: number): boolean {
  return value.length <= maxLength && SLUG_PATTERN.test(value);
}
