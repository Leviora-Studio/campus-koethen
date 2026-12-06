/**
 * Canteen registry.
 *
 * This is the ONLY place that knows the upstream `location_id`. The value is
 * never exposed through the API and never reaches the app, so adding a canteen
 * costs a backend config change and a deployment — never an app release.
 *
 * Display names are API-owned bilingual strings, unlike the dish text, which
 * comes from a German-only source and is never translated.
 */

import type { CampusSite } from '../../common/site/campus-site';

/** Shared with contacts and sports; re-exported for the canteen modules. */
export { CAMPUS_SITES, type CampusSite } from '../../common/site/campus-site';

export interface CanteenDefinition {
  slug: string;
  sourceLocationId: number;
  displayNameDe: string;
  displayNameEn: string;
  campusLabelDe: string;
  campusLabelEn: string;
  /** The campus site the canteen belongs to; the app lists its own site first. */
  siteKey: CampusSite;
  sortOrder: number;
  active: boolean;
}

export const CANTEENS: readonly CanteenDefinition[] = [
  {
    slug: 'koethen-fasanerieallee',
    sourceLocationId: 7,
    displayNameDe: 'Mensa Köthen',
    displayNameEn: 'Köthen Canteen',
    campusLabelDe: 'Fasanerieallee',
    campusLabelEn: 'Fasanerieallee',
    siteKey: 'koethen',
    sortOrder: 10,
    active: true,
  },
  {
    slug: 'koethen-lohmannstrasse',
    sourceLocationId: 22,
    displayNameDe: 'Mensa Lohmannstraße',
    displayNameEn: 'Lohmannstraße Canteen',
    campusLabelDe: 'Lohmannstraße',
    campusLabelEn: 'Lohmannstraße',
    siteKey: 'koethen',
    sortOrder: 20,
    active: true,
  },
  {
    slug: 'bernburg-strenzfeld',
    sourceLocationId: 8,
    displayNameDe: 'Mensa Bernburg',
    displayNameEn: 'Bernburg Canteen',
    campusLabelDe: 'Strenzfeld',
    campusLabelEn: 'Strenzfeld',
    siteKey: 'bernburg',
    sortOrder: 30,
    active: true,
  },
  {
    slug: 'dessau',
    sourceLocationId: 13,
    displayNameDe: 'Mensa Dessau',
    displayNameEn: 'Dessau Canteen',
    campusLabelDe: 'Seminarplatz',
    campusLabelEn: 'Seminarplatz',
    siteKey: 'dessau',
    sortOrder: 40,
    active: true,
  },
] as const;
