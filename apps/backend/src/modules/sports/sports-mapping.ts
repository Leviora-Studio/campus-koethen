import { CampusSite } from '../../common/site/campus-site';

/**
 * Classification of anny entries (docs/sports.md §4).
 *
 * anny has no field for the card a course needs, for its audience, its site or
 * for the kind of entry, so these follow from names. The rules are applied in
 * the documented order and never guess: anything ambiguous or unknown becomes
 * an info entry ("Infos auf anny") or stays without a site.
 *
 * Pure functions only — no I/O, no clock, no configuration.
 */

export type SportsOfferKind = 'course' | 'action' | 'info';
export type SportsCardType = 'flex' | 'gym' | 'special' | 'none';
export type SportsCardProduct = 'gym' | 'flex' | 'special';
export type SportsAudience = 'all' | 'staff';

export interface SportsSourceEntry {
  sourceResourceId: string;
  slug: string;
  name: string;
  bookingsEnabled: boolean;
  services: Array<{ name: string; price: number }>;
}

export interface SportsOfferRecord {
  sourceResourceId: string;
  sourceSlug: string;
  name: string;
  kind: SportsOfferKind;
  site: CampusSite | null;
  /** Null for actions and info entries. */
  card: SportsCardType | null;
  audience: SportsAudience;
  /** Decimal strings, only for SPECIAL courses. */
  priceStudents: string | null;
  priceStaff: string | null;
}

export interface SportsCardRecord {
  type: SportsCardProduct;
  sourceResourceId: string;
  sourceSlug: string;
  name: string;
  priceStudents: string | null;
  priceStaff: string | null;
}

export type SportsClassification =
  { type: 'card'; card: SportsCardRecord } | { type: 'offer'; offer: SportsOfferRecord };

export interface ServiceCard {
  card: SportsCardType;
  /** Which SPECIAL fee the service's price is. */
  priceGroup: 'students' | 'staff' | null;
  /** The service itself says "staff only" (`Mitarbeiterkurs`). */
  staffOnly: boolean;
}

/** Case-insensitive, with runs of whitespace folded and the ends trimmed. */
export function normalizeName(value: string): string {
  return value.normalize('NFC').replace(/\s+/g, ' ').trim().toLowerCase();
}

/** Decimal string with two places; never a float on the way to the database. */
function money(value: number): string {
  return value.toFixed(2);
}

const CARD_PRODUCTS: ReadonlyArray<[prefix: string, type: SportsCardProduct]> = [
  ['gym-card', 'gym'],
  ['flex-card', 'flex'],
  ['special-card', 'special'],
];

/** §4.2: the card one service of a course stands for, or null when unknown. */
export function cardForService(name: string): ServiceCard | null {
  const normalized = normalizeName(name);
  switch (normalized) {
    case 'anmeldung mit flex-card':
      return { card: 'flex', priceGroup: null, staffOnly: false };
    case 'anmeldung mit gym-card':
      return { card: 'gym', priceGroup: null, staffOnly: false };
    case 'anmeldung gesundheitskurs':
      return { card: 'none', priceGroup: null, staffOnly: false };
    case 'mitarbeiterkurs':
      return { card: 'none', priceGroup: null, staffOnly: true };
  }
  if (normalized.startsWith('special-card')) {
    const students = normalized.includes('studierende');
    const staff = normalized.includes('mitarbeitende');
    // Both or neither: no way to tell whose fee this is.
    if (students !== staff) {
      return { card: 'special', priceGroup: students ? 'students' : 'staff', staffOnly: false };
    }
  }
  return null;
}

const SITE_PATTERNS: ReadonlyArray<[site: CampusSite, word: string]> = [
  ['koethen', 'kothen'],
  ['bernburg', 'bernburg'],
  ['dessau', 'dessau'],
];

/** The sites a text names as whole words, with ö, o and oe treated alike. */
function sitesIn(text: string): CampusSite[] {
  const folded = normalizeName(text).replace(/ö/g, 'o').replace(/oe/g, 'o');
  return SITE_PATTERNS.filter(([, word]) =>
    new RegExp(`(?<![\\p{L}\\p{N}])${word}(?![\\p{L}\\p{N}])`, 'u').test(folded),
  ).map(([site]) => site);
}

/**
 * §4.4: the site, from the name first and the slug second. A text naming
 * several sites does not decide for one of them.
 */
export function siteOf(name: string, slug: string): CampusSite | null {
  const fromName = sitesIn(name);
  if (fromName.length > 0) return fromName.length === 1 ? fromName[0]! : null;
  const fromSlug = sitesIn(slug.replace(/[-_]+/g, ' '));
  return fromSlug.length === 1 ? fromSlug[0]! : null;
}

/** §4.3 by name: the entry says it is meant for staff. */
function nameSaysStaff(name: string): boolean {
  const normalized = normalizeName(name);
  return normalized.includes('mitarbeitende') || normalized.includes('mitarbeiter');
}

/** One distinct value, or null when there is none or they disagree. */
function single(values: number[]): number | null | 'conflict' {
  const distinct = [...new Set(values)];
  if (distinct.length === 0) return null;
  return distinct.length === 1 ? distinct[0]! : 'conflict';
}

const DATE = /(?<!\d)\d{2}\.\d{2}\.\d{4}(?!\d)/;

function cardProduct(entry: SportsSourceEntry): SportsCardRecord | null {
  const normalized = normalizeName(entry.name);
  const match = CARD_PRODUCTS.find(([prefix]) => normalized.startsWith(prefix));
  if (!match) return null;

  const fee = (group: string): string | null => {
    const other = group === 'studierende' ? 'mitarbeitende' : 'studierende';
    const prices = entry.services
      .filter((service) => {
        const name = normalizeName(service.name);
        return name.includes(group) && !name.includes(other);
      })
      .map((service) => service.price);
    const value = single(prices);
    return typeof value === 'number' ? money(value) : null;
  };

  return {
    type: match[1],
    sourceResourceId: entry.sourceResourceId,
    sourceSlug: entry.slug,
    name: entry.name,
    priceStudents: fee('studierende'),
    priceStaff: fee('mitarbeitende'),
  };
}

/** Classifies one anny entry as a card product or an offer of the course list. */
export function classifyEntry(entry: SportsSourceEntry): SportsClassification {
  const card = cardProduct(entry);
  if (card) return { type: 'card', card };

  const mapped = entry.services.map((service) => ({
    service,
    card: cardForService(service.name),
  }));
  const audience: SportsAudience =
    nameSaysStaff(entry.name) || mapped.some(({ card }) => card?.staffOnly) ? 'staff' : 'all';

  const offer = (
    kind: SportsOfferKind,
    cardType: SportsCardType | null = null,
    prices: { priceStudents: string | null; priceStaff: string | null } = {
      priceStudents: null,
      priceStaff: null,
    },
  ): SportsClassification => ({
    type: 'offer',
    offer: {
      sourceResourceId: entry.sourceResourceId,
      sourceSlug: entry.slug,
      name: entry.name,
      kind,
      site: siteOf(entry.name, entry.slug),
      card: cardType,
      audience,
      ...prices,
    },
  });

  if (DATE.test(entry.name)) return offer('action');
  if (entry.services.length === 0 || !entry.bookingsEnabled) return offer('info');

  const cards = new Set(mapped.map(({ card }) => card?.card ?? null));
  if (cards.has(null) || cards.size !== 1) return offer('info');
  const [cardType] = [...cards] as SportsCardType[];

  if (cardType !== 'special') return offer('course', cardType);

  const students = single(
    mapped
      .filter(({ card }) => card?.priceGroup === 'students')
      .map(({ service }) => service.price),
  );
  const staff = single(
    mapped.filter(({ card }) => card?.priceGroup === 'staff').map(({ service }) => service.price),
  );
  if (students === 'conflict' || staff === 'conflict') return offer('info');

  return offer('course', 'special', {
    priceStudents: students === null ? null : money(students),
    priceStaff: staff === null ? null : money(staff),
  });
}
