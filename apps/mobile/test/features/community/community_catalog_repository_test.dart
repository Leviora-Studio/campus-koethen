// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/content/content_block.dart';
import 'package:campus_koethen/features/community/data/community_catalog_repository.dart';
import 'package:campus_koethen/features/community/domain/community_flags.dart';
import 'package:campus_koethen/features/community/domain/community_guidelines.dart';
import 'package:campus_koethen/features/community/domain/community_tags.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';

// Demo data only.

Map<String, dynamic> _paragraph(String text) => <String, dynamic>{
  'type': 'paragraph',
  'children': <Map<String, dynamic>>[
    <String, dynamic>{'type': 'text', 'text': text},
  ],
};

void main() {
  late FakeHttpAdapter adapter;
  late MemoryContentCache cache;
  bool offline = false;
  bool categoriesMissing = false;
  Object? guidelines;

  setUp(() {
    offline = false;
    categoriesMissing = false;
    guidelines = <String, dynamic>{
      'title': 'Demo-Regeln',
      'body': <Object?>[_paragraph('Demo-Text')],
    };
    cache = MemoryContentCache();
    adapter = FakeHttpAdapter((RequestOptions o) {
      if (offline) {
        throw DioException.connectionError(
          requestOptions: o,
          reason: 'offline',
        );
      }
      final String locale = o.queryParameters['locale'] as String? ?? 'de';
      return switch (o.path) {
        '/locations' => FakeHttpResponse(
          envelope(<Object?>[
            <String, dynamic>{'slug': 'koethen', 'name': 'Köthen'},
            <String, dynamic>{'slug': 'bernburg', 'name': 'Bernburg'},
          ]),
        ),
        '/community/categories' when categoriesMissing =>
          const FakeHttpResponse(null, statusCode: 404),
        '/community/categories' => FakeHttpResponse(
          envelope(<Object?>[
            <String, dynamic>{
              'slug': 'freizeit',
              'name': locale == 'en' ? 'Leisure' : 'Freizeit',
            },
            <String, dynamic>{'slug': 'sport', 'name': 'Sport'},
          ]),
        ),
        '/community/group-flags' => FakeHttpResponse(
          envelope(<String, dynamic>{
            'recommended': <Object?>[
              <String, dynamic>{
                'joinUrl': 'https://cloud.hs-anhalt.de/call/demo1234',
                'sortOrder': 2,
              },
              <String, dynamic>{
                'joinUrl': 'https://evil.example/call/demo9999',
                'sortOrder': 1,
              },
            ],
            'hidden': <Object?>[
              <String, dynamic>{
                'joinUrl': 'https://cloud.hs-anhalt.de/call/demo5678',
              },
            ],
          }),
        ),
        '/community/guidelines' => FakeHttpResponse(envelope(guidelines)),
        _ => const FakeHttpResponse(null, statusCode: 404),
      };
    });
  });

  CommunityCatalogRepository repository() =>
      CommunityCatalogRepository(client: fakeApiClient(adapter), cache: cache);

  test(
    'builds the vocabulary from locations and both category locales',
    () async {
      final CommunityVocabulary vocabulary = await repository().vocabulary();
      expect(
        vocabulary.locations.map((CommunityTagOption o) => o.slug),
        <String>['koethen', 'bernburg'],
      );
      expect(vocabulary.locationBySlug('koethen')?.germanName, 'Köthen');
      final CommunityTagOption freizeit = vocabulary.categoryBySlug(
        'freizeit',
      )!;
      expect(freizeit.germanName, 'Freizeit');
      expect(freizeit.otherNames, <String>['Leisure']);
      expect(vocabulary.categoryBySlug('sport')!.otherNames, isEmpty);
      final Set<String?> locales = <String?>{
        for (final RequestOptions o in adapter.requests)
          if (o.path == '/community/categories')
            o.queryParameters['locale'] as String?,
      };
      expect(locales, <String>{'de', 'en'});
    },
  );

  test('vocabulary survives offline from the cache', () async {
    await repository().vocabulary();
    offline = true;
    final CommunityVocabulary vocabulary = await repository().vocabulary();
    expect(vocabulary.categoryBySlug('freizeit')?.otherNames, <String>[
      'Leisure',
    ]);
  });

  test('a new group needs the locations, not the categories', () async {
    // A Campus API without the community endpoints answers 404 to the
    // categories; creating a group must still work, just without them.
    categoriesMissing = true;
    await expectLater(repository().vocabulary(), throwsA(anything));

    final CommunityVocabulary vocabulary = await repository()
        .creationVocabulary();
    expect(vocabulary.locations.map((CommunityTagOption o) => o.slug), <String>[
      'koethen',
      'bernburg',
    ]);
    expect(vocabulary.categories, isEmpty);
  });

  test('a new group still fails without any locations', () async {
    offline = true;
    await expectLater(repository().creationVocabulary(), throwsA(anything));
  });

  test('flags keep only valid cloud.hs-anhalt.de join links', () async {
    final CommunityGroupFlags flags = await repository().flags();
    expect(flags.isRecommended('demo1234'), isTrue);
    expect(flags.isRecommended('demo9999'), isFalse);
    expect(flags.isHidden('demo5678'), isTrue);
  });

  test('flags fall back to none when offline without a cache', () async {
    offline = true;
    expect(await repository().flags(), same(CommunityGroupFlags.none));
  });

  test('guidelines return the published version', () async {
    final CommunityGuidelines? g = await repository().guidelines('en');
    expect(g?.title, 'Demo-Regeln');
    expect(g?.body.single, isA<ParagraphBlock>());
    expect(adapter.requests.last.queryParameters['locale'], 'en');
  });

  test('guidelines are null when nothing is published', () async {
    guidelines = null;
    expect(await repository().guidelines('de'), isNull);
  });

  test('guidelines are null when offline without a cache', () async {
    offline = true;
    expect(await repository().guidelines('de'), isNull);
  });
}
