// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:campus_koethen/core/cache/cache_keys.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hive writes a key's UTF-8 length into a single byte.
const int _hiveKeyLimit = 255;

/// As many and as long slugs as the API accepts in one request.
final List<String> _manySlugs = <String>[
  for (int i = 0; i < 50; i++) 'oeffentlicher-kalender-mit-langem-namen-$i',
];

int _bytes(String key) => utf8.encode(key).length;

void main() {
  group('keys built from a selection', () {
    test('stay within Hive\'s key limit however large the selection', () {
      final List<String> keys = <String>[
        CacheKeys.publicCalendarEvents(
          locale: 'de',
          slugs: _manySlugs,
          from: '2026-12-01',
          to: '2027-01-31',
        ),
        CacheKeys.postEvents(
          locale: 'de',
          channels: _manySlugs,
          page: 12,
          from: '2026-12-01',
          to: '2027-12-31',
        ),
        CacheKeys.postsFirstPage('de', _manySlugs, _manySlugs),
      ];

      for (final String key in keys) {
        expect(_bytes(key), lessThanOrEqualTo(_hiveKeyLimit), reason: key);
      }
    });

    test('keep their namespace and range scope when shortened', () {
      final String key = CacheKeys.publicCalendarEvents(
        locale: 'de',
        slugs: _manySlugs,
        from: '2026-12-01',
        to: '2027-01-31',
      );
      final String otherWindow = CacheKeys.publicCalendarEvents(
        locale: 'de',
        slugs: _manySlugs,
        from: '2027-02-01',
        to: '2027-03-31',
      );
      final String events = CacheKeys.postEvents(
        locale: 'de',
        channels: _manySlugs,
        page: 1,
        from: '2026-12-01',
        to: '2027-12-31',
      );

      expect(
        CacheKeys.namespaceOf(key),
        CacheKeys.publicCalendarRangeNamespace,
      );
      expect(key, endsWith('.2026-12-01.2027-01-31'));
      expect(CacheKeys.rangeScopeOf(key), CacheKeys.rangeScopeOf(otherWindow));
      expect(CacheKeys.namespaceOf(events), CacheKeys.postEventRangeNamespace);
      expect(events, endsWith('.2026-12-01.2027-12-31.p1'));
    });

    test('still tell different selections apart when shortened', () {
      final List<String> oneLess = _manySlugs.sublist(1);
      final List<String> reversed = _manySlugs.reversed.toList();

      String key(List<String> slugs) => CacheKeys.publicCalendarEvents(
        locale: 'de',
        slugs: slugs,
        from: '2026-12-01',
        to: '2027-01-31',
      );

      expect(key(oneLess), isNot(key(_manySlugs)));
      expect(key(reversed), key(_manySlugs));
      expect(
        CacheKeys.postsFirstPage('de', _manySlugs, oneLess),
        isNot(CacheKeys.postsFirstPage('de', oneLess, _manySlugs)),
      );
    });

    test('an omitted filter keeps the key it always had; an empty one has '
        'its own', () {
      // Existing offline copies of the common case stay readable.
      expect(CacheKeys.postsFirstPage('de', null), 'posts.page1.de..tags-');
      expect(
        CacheKeys.postsFirstPage('de', const <String>[]),
        'posts.page1.de.-.tags-',
      );
      expect(
        CacheKeys.postsFirstPage('de', null, const <String>[]),
        'posts.page1.de..tags--',
      );
      expect(
        CacheKeys.postEvents(
          locale: 'de',
          channels: const <String>[],
          page: 1,
          from: '-',
          to: '-',
        ),
        isNot(
          CacheKeys.postEvents(
            locale: 'de',
            channels: null,
            page: 1,
            from: '-',
            to: '-',
          ),
        ),
      );
    });

    test('a short selection keeps its readable key', () {
      expect(
        CacheKeys.publicCalendarEvents(
          locale: 'de',
          slugs: <String>['sport', 'fachschaft'],
          from: '2026-12-01',
          to: '2027-01-31',
        ),
        'calendars.public.events.de.fachschaft+sport.2026-12-01.2027-01-31',
      );
      expect(
        CacheKeys.postsFirstPage('en', <String>['b', 'a'], <String>['t']),
        'posts.page1.en.a+b.tags-t',
      );
    });
  });
}
