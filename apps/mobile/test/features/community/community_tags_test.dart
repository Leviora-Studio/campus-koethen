// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/community_tags.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo vocabulary — Strapi supplies the real one at runtime.
const CommunityVocabulary vocabulary = CommunityVocabulary(
  locations: <CommunityTagOption>[
    CommunityTagOption(slug: 'koethen', germanName: 'Köthen'),
    CommunityTagOption(slug: 'bernburg', germanName: 'Bernburg'),
    CommunityTagOption(slug: 'dessau', germanName: 'Dessau'),
  ],
  categories: <CommunityTagOption>[
    CommunityTagOption(
      slug: 'freizeit',
      germanName: 'Freizeit',
      otherNames: <String>['Leisure'],
    ),
    CommunityTagOption(
      slug: 'lerngruppe',
      germanName: 'Lerngruppe',
      otherNames: <String>['Study group'],
    ),
    CommunityTagOption(
      slug: 'ag',
      germanName: 'AG',
      otherNames: <String>['Club'],
    ),
  ],
);

CommunityTags parse(String? text) =>
    parseCommunityDescription(text, vocabulary);

void main() {
  group('normalizeCommunityTerm', () {
    test('lowercases, transliterates umlauts and collapses spaces', () {
      expect(normalizeCommunityTerm('  KÖTHEN  '), 'koethen');
      expect(normalizeCommunityTerm('Straße'), 'strasse');
      expect(normalizeCommunityTerm('Ärger  Über\tÖl'), 'aerger ueber oel');
      expect(normalizeCommunityTerm('ÄÖÜ'), 'aeoeue');
    });
  });

  group('parseCommunityDescription', () {
    test('reads a German tag block and strips it from the description', () {
      final CommunityTags tags = parse(
        'Wir spielen jeden Dienstag Schach.\n\n'
        'Standort: Köthen, Bernburg\n'
        'Kategorie: Freizeit',
      );
      expect(tags.locationSlugs, <String>{'koethen', 'bernburg'});
      expect(tags.categorySlugs, <String>{'freizeit'});
      expect(tags.allLocations, isFalse);
      expect(tags.hasTagBlock, isTrue);
      expect(tags.hasValidLocation, isTrue);
      expect(tags.displayDescription, 'Wir spielen jeden Dienstag Schach.');
    });

    test('accepts English keys and names, any case', () {
      final CommunityTags tags = parse(
        'Chess.\nLOCATION: dessau\ncategory: study group, LEISURE',
      );
      expect(tags.locationSlugs, <String>{'dessau'});
      expect(tags.categorySlugs, <String>{'lerngruppe', 'freizeit'});
      expect(tags.displayDescription, 'Chess.');
    });

    test('matches slug and name with or without umlauts', () {
      for (final String value in <String>[
        'Köthen',
        'köthen',
        'Koethen',
        'koethen',
        'KÖTHEN',
      ]) {
        expect(parse('Standort: $value').locationSlugs, <String>{
          'koethen',
        }, reason: value);
      }
    });

    test('collapses repeated whitespace inside values', () {
      expect(
        parse('Kategorie: Study    group\nStandort: Köthen').categorySlugs,
        <String>{'lerngruppe'},
      );
    });

    test('recognises every spelling of "all locations"', () {
      for (final String value in <String>[
        'Alle',
        'alle standorte',
        'All',
        'ALL LOCATIONS',
        'Alle  Standorte',
      ]) {
        final CommunityTags tags = parse('Standort: $value');
        expect(tags.allLocations, isTrue, reason: value);
        expect(tags.hasValidLocation, isTrue, reason: value);
      }
    });

    test('"Alle" is not a category', () {
      final CommunityTags tags = parse('Standort: Köthen\nKategorie: Alle');
      expect(tags.categorySlugs, isEmpty);
    });

    test('ignores unknown values but keeps the known ones', () {
      final CommunityTags tags = parse(
        'Standort: Köthen, Atlantis, , Bernburg',
      );
      expect(tags.locationSlugs, <String>{'koethen', 'bernburg'});
    });

    test('only unknown values leave no valid location', () {
      final CommunityTags tags = parse('Text\n\nStandort: Atlantis, Mars');
      expect(tags.locationSlugs, isEmpty);
      expect(tags.allLocations, isFalse);
      expect(tags.hasValidLocation, isFalse);
      expect(tags.hasTagBlock, isTrue);
      expect(tags.displayDescription, 'Text');
    });

    test('deduplicates repeated values and repeated lines', () {
      final CommunityTags tags = parse(
        'Standort: Köthen, koethen\nStandort: Koethen\nKategorie: AG, ag',
      );
      expect(tags.locationSlugs, <String>{'koethen'});
      expect(tags.categorySlugs, <String>{'ag'});
    });

    test('ignores trailing blank lines after the block', () {
      final CommunityTags tags = parse('Text\n\nStandort: Köthen\n\n  \n');
      expect(tags.locationSlugs, <String>{'koethen'});
      expect(tags.displayDescription, 'Text');
    });

    test('tag lines in the middle of the text do not count', () {
      final CommunityTags tags = parse(
        'Standort: Köthen\nWir treffen uns montags.\nMehr Text.',
      );
      expect(tags.hasTagBlock, isFalse);
      expect(tags.locationSlugs, isEmpty);
      expect(
        tags.displayDescription,
        'Standort: Köthen\nWir treffen uns montags.\nMehr Text.',
      );
    });

    test(
      'a blank line ends the block: only the last contiguous run counts',
      () {
        final CommunityTags tags = parse(
          'Text\nStandort: Bernburg\n\nKategorie: Freizeit',
        );
        expect(tags.categorySlugs, <String>{'freizeit'});
        expect(tags.locationSlugs, isEmpty);
        expect(tags.displayDescription, 'Text\nStandort: Bernburg');
      },
    );

    test('a description of only tag lines has an empty display text', () {
      final CommunityTags tags = parse('Standort: Alle\nKategorie: AG');
      expect(tags.displayDescription, isEmpty);
      expect(tags.allLocations, isTrue);
    });

    test('handles CRLF line endings and surrounding spaces', () {
      final CommunityTags tags = parse(
        'Hallo\r\n\r\n  Standort :  Köthen  \r\n',
      );
      expect(tags.locationSlugs, <String>{'koethen'});
      expect(tags.displayDescription, 'Hallo');
    });

    test('empty and null descriptions have no tags', () {
      for (final String? text in <String?>[null, '', '   \n ']) {
        final CommunityTags tags = parse(text);
        expect(tags.hasTagBlock, isFalse);
        expect(tags.hasValidLocation, isFalse);
        expect(tags.displayDescription, isEmpty);
      }
    });

    test('a key without a colon is ordinary text', () {
      final CommunityTags tags = parse('Text\nStandort Köthen');
      expect(tags.hasTagBlock, isFalse);
    });

    test('keeps the order of the vocabulary for display', () {
      final CommunityTags tags = parse('Standort: Dessau, Köthen');
      expect(tags.orderedLocationSlugs(vocabulary), <String>[
        'koethen',
        'dessau',
      ]);
    });
  });

  group('writeCommunityDescription', () {
    const List<CommunityTagOption> locations = <CommunityTagOption>[
      CommunityTagOption(slug: 'koethen', germanName: 'Köthen'),
      CommunityTagOption(slug: 'bernburg', germanName: 'Bernburg'),
    ];

    test('appends a German tag block with one blank line', () {
      expect(
        writeCommunityDescription(
          'Wir spielen Schach.',
          selection: CommunityTagSelection(
            locationSlugs: const <String>{'bernburg', 'koethen'},
            categorySlugs: const <String>{'freizeit'},
          ),
          vocabulary: vocabulary,
          maxLength: 2000,
        ),
        'Wir spielen Schach.\n\nStandort: Köthen, Bernburg\nKategorie: Freizeit',
      );
    });

    test('replaces an existing block, also an English one', () {
      expect(
        writeCommunityDescription(
          'Chess.\n\nLocation: Dessau\nCategory: Club\n',
          selection: CommunityTagSelection(
            locationSlugs: const <String>{'koethen'},
          ),
          vocabulary: vocabulary,
          maxLength: 2000,
        ),
        'Chess.\n\nStandort: Köthen',
      );
    });

    test('writes "Alle" and omits the category line without categories', () {
      expect(
        writeCommunityDescription(
          '',
          selection: const CommunityTagSelection(allLocations: true),
          vocabulary: vocabulary,
          maxLength: 2000,
        ),
        'Standort: Alle',
      );
      expect(locations, hasLength(2));
    });

    test('keeps tag lines in the middle of the text untouched', () {
      expect(
        writeCommunityDescription(
          'Standort: irgendwo\nText',
          selection: CommunityTagSelection(
            locationSlugs: const <String>{'koethen'},
          ),
          vocabulary: vocabulary,
          maxLength: 2000,
        ),
        'Standort: irgendwo\nText\n\nStandort: Köthen',
      );
    });

    test('round-trips through the parser', () {
      final String written = writeCommunityDescription(
        'Lerngruppe Mathe.',
        selection: CommunityTagSelection(
          locationSlugs: const <String>{'dessau'},
          categorySlugs: const <String>{'lerngruppe', 'ag'},
        ),
        vocabulary: vocabulary,
        maxLength: 2000,
      );
      final CommunityTags tags = parse(written);
      expect(tags.locationSlugs, <String>{'dessau'});
      expect(tags.categorySlugs, <String>{'lerngruppe', 'ag'});
      expect(tags.displayDescription, 'Lerngruppe Mathe.');
    });

    test('ignores slugs the vocabulary does not know', () {
      expect(
        writeCommunityDescription(
          'X',
          selection: CommunityTagSelection(
            locationSlugs: const <String>{'koethen', 'atlantis'},
            categorySlugs: const <String>{'unbekannt'},
          ),
          vocabulary: vocabulary,
          maxLength: 2000,
        ),
        'X\n\nStandort: Köthen',
      );
    });

    test('refuses a selection without any location', () {
      expect(
        () => writeCommunityDescription(
          'X',
          selection: CommunityTagSelection(categorySlugs: const <String>{'ag'}),
          vocabulary: vocabulary,
          maxLength: 2000,
        ),
        throwsA(isA<CommunityDescriptionException>()),
      );
    });

    test('respects the server length limit', () {
      final String long = 'a' * 1990;
      expect(
        () => writeCommunityDescription(
          long,
          selection: CommunityTagSelection(
            locationSlugs: const <String>{'koethen'},
          ),
          vocabulary: vocabulary,
          maxLength: 2000,
        ),
        throwsA(
          isA<CommunityDescriptionException>().having(
            (CommunityDescriptionException e) => e.reason,
            'reason',
            CommunityDescriptionFailure.tooLong,
          ),
        ),
      );
      expect(
        writeCommunityDescription(
          'a' * 1980,
          selection: CommunityTagSelection(
            locationSlugs: const <String>{'koethen'},
          ),
          vocabulary: vocabulary,
          maxLength: 2000,
        ).length,
        lessThanOrEqualTo(2000),
      );
    });
  });

  group('stripCommunityTagBlock', () {
    test('removes the block for a private group', () {
      expect(
        stripCommunityTagBlock('Text\n\nStandort: Köthen\nKategorie: AG'),
        'Text',
      );
      expect(stripCommunityTagBlock('Nur Text'), 'Nur Text');
    });
  });

  group('replaceCommunityDescriptionText', () {
    test('changes the text and keeps the tag block as it is', () {
      expect(
        replaceCommunityDescriptionText(
          'Alt\n\nStandort: Köthen\nKategorie: AG',
          '  Neu  ',
        ),
        'Neu\n\nStandort: Köthen\nKategorie: AG',
      );
    });

    test('works without a block and with empty text', () {
      expect(replaceCommunityDescriptionText('Alt', 'Neu'), 'Neu');
      expect(
        replaceCommunityDescriptionText('Alt\n\nStandort: Köthen', ''),
        'Standort: Köthen',
      );
      expect(replaceCommunityDescriptionText(null, 'Neu'), 'Neu');
    });
  });
}
