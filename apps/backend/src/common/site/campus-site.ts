/**
 * The three campus sites, shared by every module that attributes data to one.
 *
 * The keys are the same in the app (`CampusSite`) and in the API, see
 * docs/sites.md. The order is the default order of the app's site lists.
 */
export const CAMPUS_SITES = ['koethen', 'bernburg', 'dessau'] as const;

export type CampusSite = (typeof CAMPUS_SITES)[number];

export function isCampusSite(value: unknown): value is CampusSite {
  return typeof value === 'string' && (CAMPUS_SITES as readonly string[]).includes(value);
}
