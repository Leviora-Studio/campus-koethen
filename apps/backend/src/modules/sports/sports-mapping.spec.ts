import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  SportsSourceEntry,
  classifyEntry,
  cardForService,
  siteOf,
  SportsClassification,
} from './sports-mapping';

/**
 * The name rules of docs/sports.md §4, one table per rule, plus the count the
 * rules produced against the live data on 06.12.2026 (§4.5).
 */

function entry(
  name: string,
  services: Array<[string, number]> = [],
  overrides: Partial<SportsSourceEntry> = {},
): SportsSourceEntry {
  return {
    sourceResourceId: 'r1',
    slug: 'demo-slug',
    name,
    bookingsEnabled: true,
    services: services.map(([serviceName, price]) => ({ name: serviceName, price })),
    ...overrides,
  };
}

function offerOf(result: SportsClassification) {
  if (result.type !== 'offer') throw new Error(`expected an offer, got ${result.type}`);
  return result.offer;
}

describe('cardForService (§4.2)', () => {
  it.each([
    ['Anmeldung mit FLEX-CARD', { card: 'flex', priceGroup: null, staffOnly: false }],
    ['Anmeldung mit GYM-CARD', { card: 'gym', priceGroup: null, staffOnly: false }],
    ['SPECIAL-CARD A Studierende', { card: 'special', priceGroup: 'students', staffOnly: false }],
    ['SPECIAL-CARD B Mitarbeitende', { card: 'special', priceGroup: 'staff', staffOnly: false }],
    ['Anmeldung Gesundheitskurs', { card: 'none', priceGroup: null, staffOnly: false }],
    ['Mitarbeiterkurs', { card: 'none', priceGroup: null, staffOnly: true }],
    // Case and surplus whitespace are ignored.
    ['anmeldung   mit flex-card ', { card: 'flex', priceGroup: null, staffOnly: false }],
    ['  MITARBEITERKURS', { card: 'none', priceGroup: null, staffOnly: true }],
    [
      'special-card  f   studierende',
      { card: 'special', priceGroup: 'students', staffOnly: false },
    ],
  ])('maps %p', (name, expected) => {
    expect(cardForService(name)).toEqual(expected);
  });

  it.each([
    'Kegelbahn',
    'Anmeldung',
    '20min Messung',
    'Anmeldung mit FLEX-CARD und GYM-CARD',
    'SPECIAL-CARD',
    'SPECIAL-CARD Studierende und Mitarbeitende',
    'FLEX-CARD - Studierende',
  ])('never guesses for %p', (name) => {
    expect(cardForService(name)).toBeNull();
  });
});

describe('siteOf (§4.4)', () => {
  it.each([
    ['Volleyball Köthen', 'x', 'koethen'],
    ['Volleyball Koethen', 'x', 'koethen'],
    ['Volleyball Kothen', 'x', 'koethen'],
    ['Volleyball KÖTHEN', 'x', 'koethen'],
    // Decomposed umlaut, as some editors produce it.
    ['Volleyball Köthen', 'x', 'koethen'],
    ['Volleyball Bernburg', 'x', 'bernburg'],
    ['Volleyball Dessau', 'x', 'dessau'],
    ['Tennis Dessau SPORTPARK', 'x', 'dessau'],
    ['Info - Reiten in Bernburg', 'x', 'bernburg'],
  ])('reads the site from the name %p', (name, slug, expected) => {
    expect(siteOf(name, slug)).toBe(expected);
  });

  it('prefers the name over the slug', () => {
    // A real case: the Bernburg course was copied from the Dessau one.
    expect(siteOf('Fitness für Mitarbeitende Bernburg', 'fitness-dessau-kopie-ip4v')).toBe(
      'bernburg',
    );
  });

  it.each([
    ['Bogenschießen', 'bogenschiessen-koethen', 'koethen'],
    ['Badminton', 'badminton-kothen', 'koethen'],
    ['Badminton', 'badminton-bernburg', 'bernburg'],
  ])('falls back to the slug for %p / %p', (name, slug, expected) => {
    expect(siteOf(name, slug)).toBe(expected);
  });

  it.each([
    ['Campus Care - Projekt „Bewegt Studieren“', 'bewegtstudieren'],
    // Whole words only.
    ['Dessauer Straße', 'x'],
    ['Bernburger Lauf', 'bernburger-lauf'],
    ['Köthenlauf', 'koethenlauf'],
  ])('leaves %p without a site', (name, slug) => {
    expect(siteOf(name, slug)).toBeNull();
  });

  it('does not pick one when the name names two sites', () => {
    expect(siteOf('Turnier Köthen und Dessau', 'turnier-koethen')).toBeNull();
  });
});

describe('classifyEntry', () => {
  describe('kind (§4.1), in rule order', () => {
    it('recognises the card products by their name', () => {
      const gym = classifyEntry(
        entry('GYM-CARD - WiSe26/27', [
          ['GYM-CARD - Studierende', 35],
          ['GYM-CARD - Mitarbeitende', 70],
        ]),
      );
      expect(gym).toEqual({
        type: 'card',
        card: {
          type: 'gym',
          sourceResourceId: 'r1',
          sourceSlug: 'demo-slug',
          name: 'GYM-CARD - WiSe26/27',
          priceStudents: '35.00',
          priceStaff: '70.00',
        },
      });
      expect(classifyEntry(entry('flex-card - WiSe 26/27'))).toMatchObject({
        type: 'card',
        card: { type: 'flex', priceStudents: null, priceStaff: null },
      });
      expect(
        classifyEntry(entry('SPECIAL-CARD - WiSe 26/27 - INFO', [], { bookingsEnabled: false })),
      ).toMatchObject({ type: 'card', card: { type: 'special' } });
    });

    it('takes the card rule before the date rule', () => {
      expect(classifyEntry(entry('GYM-CARD ab 01.10.2026'))).toMatchObject({ type: 'card' });
    });

    it('files an entry with a date as an action, whatever its services', () => {
      const action = offerOf(
        classifyEntry(entry('Darm-Vital-Check in Köthen 14.12.2026', [['20min Messung', 0]])),
      );
      expect(action).toMatchObject({
        kind: 'action',
        site: 'koethen',
        card: null,
        audience: 'all',
        priceStudents: null,
        priceStaff: null,
      });
      expect(
        offerOf(classifyEntry(entry('Lauf 01.05.2027', [['Anmeldung mit FLEX-CARD', 0]]))).kind,
      ).toBe('action');
    });

    it('needs a full date for an action', () => {
      expect(
        offerOf(classifyEntry(entry('Kurs 14.12.', [['Anmeldung mit FLEX-CARD', 0]]))).kind,
      ).toBe('course');
    });

    it('makes an entry without services or bookings an info entry', () => {
      expect(offerOf(classifyEntry(entry('Kanupolo Dessau'))).kind).toBe('info');
      expect(
        offerOf(
          classifyEntry(
            entry('Info - Reiten in Bernburg', [['Anmeldung mit FLEX-CARD', 0]], {
              bookingsEnabled: false,
            }),
          ),
        ),
      ).toMatchObject({ kind: 'info', card: null, site: 'bernburg' });
    });

    it('makes a course when every service names the same known card', () => {
      expect(
        offerOf(classifyEntry(entry('Volleyball Köthen', [['Anmeldung mit FLEX-CARD', 0]]))),
      ).toEqual({
        sourceResourceId: 'r1',
        sourceSlug: 'demo-slug',
        name: 'Volleyball Köthen',
        kind: 'course',
        site: 'koethen',
        card: 'flex',
        audience: 'all',
        priceStudents: null,
        priceStaff: null,
      });
    });

    it.each([
      ['an unknown service', [['Kegelbahn', 10]]],
      [
        'mixed services',
        [
          ['Anmeldung mit FLEX-CARD', 0],
          ['Anmeldung mit GYM-CARD', 0],
        ],
      ],
      [
        'a known and an unknown service',
        [
          ['Anmeldung mit FLEX-CARD', 0],
          ['Anmeldung', 0],
        ],
      ],
      [
        'two different fees for the same group',
        [
          ['SPECIAL-CARD A Studierende', 10],
          ['SPECIAL-CARD C Studierende', 20],
        ],
      ],
    ] as Array<[string, Array<[string, number]>]>)('makes %s an info entry', (_label, services) => {
      expect(offerOf(classifyEntry(entry('Kegelbahn Bernburg', services)))).toMatchObject({
        kind: 'info',
        card: null,
        priceStudents: null,
        priceStaff: null,
      });
    });
  });

  describe('SPECIAL fees (§4.2)', () => {
    it('keeps both fees as decimal strings', () => {
      expect(
        offerOf(
          classifyEntry(
            entry('Bogenschießen Köthen', [
              ['SPECIAL-CARD A Studierende', 10],
              ['SPECIAL-CARD B Mitarbeitende', 20],
            ]),
          ),
        ),
      ).toMatchObject({ card: 'special', priceStudents: '10.00', priceStaff: '20.00' });
    });

    it('leaves a missing fee empty', () => {
      expect(
        offerOf(classifyEntry(entry('Learn to swim Köthen', [['SPECIAL-CARD F Studierende', 50]]))),
      ).toMatchObject({ card: 'special', priceStudents: '50.00', priceStaff: null });
      expect(
        offerOf(classifyEntry(entry('DEMO Dessau', [['SPECIAL-CARD B Mitarbeitende', 20]]))),
      ).toMatchObject({ card: 'special', priceStudents: null, priceStaff: '20.00' });
    });

    it('keeps cents', () => {
      expect(
        offerOf(classifyEntry(entry('DEMO Köthen', [['SPECIAL-CARD A Studierende', 12.5]])))
          .priceStudents,
      ).toBe('12.50');
    });

    it('shows no fee for a card other than SPECIAL', () => {
      expect(
        offerOf(classifyEntry(entry('GYM Köthen', [['Anmeldung mit GYM-CARD', 15]]))),
      ).toMatchObject({ card: 'gym', priceStudents: null, priceStaff: null });
    });
  });

  describe('audience (§4.3)', () => {
    it('marks staff courses through the service', () => {
      expect(
        offerOf(classifyEntry(entry('Pausenexpress Köthen', [['Mitarbeiterkurs', 0]]))),
      ).toMatchObject({ kind: 'course', card: 'none', audience: 'staff' });
    });

    it.each(['Fitness für Mitarbeitende Bernburg', 'Yoga für MITARBEITER Dessau'])(
      'marks staff courses through the name %p',
      (name) => {
        expect(
          offerOf(classifyEntry(entry(name, [['Anmeldung Gesundheitskurs', 0]]))),
        ).toMatchObject({ kind: 'course', card: 'none', audience: 'staff' });
      },
    );

    it('marks staff entries of every kind', () => {
      expect(offerOf(classifyEntry(entry('Info für Mitarbeitende')))).toMatchObject({
        kind: 'info',
        audience: 'staff',
      });
    });

    it('keeps everything else open to all', () => {
      expect(
        offerOf(classifyEntry(entry('Bewegter Rücken Köthen', [['Anmeldung Gesundheitskurs', 0]]))),
      ).toMatchObject({ card: 'none', audience: 'all' });
    });
  });
});

describe('the recorded catalogue of 06.12.2026 (§4.5)', () => {
  const FIXTURES = join(__dirname, '../../../test/fixtures/anny');
  type Page = {
    data: Array<{
      id: string;
      attributes: { slug: string; name: string; bookings_enabled: boolean };
    }>;
  };
  type Services = Record<string, { data: Array<{ attributes: { name: string; price: number } }> }>;

  const services = JSON.parse(readFileSync(join(FIXTURES, 'services.json'), 'utf8')) as Services;
  const entries: SportsSourceEntry[] = [1, 2].flatMap((page) =>
    (
      JSON.parse(readFileSync(join(FIXTURES, `resources-page-${page}.json`), 'utf8')) as Page
    ).data.map((resource) => ({
      sourceResourceId: resource.id,
      slug: resource.attributes.slug,
      name: resource.attributes.name,
      bookingsEnabled: resource.attributes.bookings_enabled,
      services: services[resource.attributes.slug]!.data.map((service) => service.attributes),
    })),
  );
  const results = entries.map(classifyEntry);
  const cards = results.flatMap((result) => (result.type === 'card' ? [result.card] : []));
  const offers = results.flatMap((result) => (result.type === 'offer' ? [result.offer] : []));
  const courses = offers.filter((offer) => offer.kind === 'course');
  const count = <T>(items: T[], predicate: (item: T) => boolean) => items.filter(predicate).length;

  it('reads 73 entries', () => {
    expect(entries).toHaveLength(73);
  });

  it('finds 3 card products', () => {
    expect(cards.map((card) => card.type).sort()).toEqual(['flex', 'gym', 'special']);
    expect(cards.find((card) => card.type === 'gym')).toMatchObject({
      priceStudents: '35.00',
      priceStaff: '70.00',
    });
    expect(cards.find((card) => card.type === 'flex')).toMatchObject({
      priceStudents: '20.00',
      priceStaff: '40.00',
    });
    expect(cards.find((card) => card.type === 'special')).toMatchObject({
      priceStudents: null,
      priceStaff: null,
    });
  });

  it('finds 3 actions, one per site', () => {
    const actions = offers.filter((offer) => offer.kind === 'action');
    expect(actions.map((action) => action.site).sort()).toEqual(['bernburg', 'dessau', 'koethen']);
  });

  it('finds 8 info entries', () => {
    const infos = offers.filter((offer) => offer.kind === 'info');
    expect(infos.map((info) => info.name).sort()).toEqual(
      [
        'Campus Care - Projekt „Bewegt Studieren“',
        'Info - Reiten in Bernburg',
        'Kanupolo Dessau',
        'Kegelbahn Bernburg',
        'Klettern Dessau',
        'Padel Tennis Dessau SPORTPARK',
        'Squash Dessau SPORTPARK',
        'Tennis Dessau SPORTPARK',
      ].sort(),
    );
    expect(infos.find((info) => info.name.startsWith('Campus Care'))?.site).toBeNull();
  });

  it('finds 59 courses: 28 Köthen, 21 Bernburg, 10 Dessau', () => {
    expect(courses).toHaveLength(59);
    expect(count(courses, (course) => course.site === 'koethen')).toBe(28);
    expect(count(courses, (course) => course.site === 'bernburg')).toBe(21);
    expect(count(courses, (course) => course.site === 'dessau')).toBe(10);
  });

  it('needs 34 FLEX, 3 GYM, 13 SPECIAL and 9 without a card', () => {
    expect(count(courses, (course) => course.card === 'flex')).toBe(34);
    expect(count(courses, (course) => course.card === 'gym')).toBe(3);
    expect(count(courses, (course) => course.card === 'special')).toBe(13);
    expect(count(courses, (course) => course.card === 'none')).toBe(9);
  });

  it('marks 6 courses as staff only', () => {
    expect(
      courses
        .filter((course) => course.audience === 'staff')
        .map((course) => course.name)
        .sort(),
    ).toEqual(
      [
        'Fitness für Mitarbeitende Bernburg',
        'Fitness für Mitarbeitende Dessau',
        'Pausenexpress Bernburg',
        'Pausenexpress Dessau',
        'Pausenexpress Köthen',
        'Yoga für Mitarbeitende Bernburg',
      ].sort(),
    );
  });

  it('keeps the single SPECIAL fee of “Learn to swim”', () => {
    expect(courses.find((course) => course.name.startsWith('Learn to swim'))).toMatchObject({
      site: 'koethen',
      card: 'special',
      priceStudents: '50.00',
      priceStaff: null,
    });
  });

  it('turns the demo edge cases into info entries or courses as the rules say', () => {
    const demoServices = JSON.parse(
      readFileSync(join(FIXTURES, 'demo-services.json'), 'utf8'),
    ) as Services;
    const demo = (
      JSON.parse(readFileSync(join(FIXTURES, 'demo-resources.json'), 'utf8')) as Page
    ).data.map((resource) =>
      classifyEntry({
        sourceResourceId: resource.id,
        slug: resource.attributes.slug,
        name: resource.attributes.name,
        bookingsEnabled: resource.attributes.bookings_enabled,
        services: demoServices[resource.attributes.slug]!.data.map((service) => service.attributes),
      }),
    );
    expect(
      demo.map((result) => offerOf(result)).map(({ kind, site, card }) => ({ kind, site, card })),
    ).toEqual([
      { kind: 'info', site: 'koethen', card: null },
      { kind: 'info', site: 'bernburg', card: null },
      { kind: 'course', site: 'dessau', card: 'special' },
      { kind: 'course', site: null, card: 'flex' },
      { kind: 'course', site: 'koethen', card: 'flex' },
    ]);
  });
});
