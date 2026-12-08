// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// A resource taken down in the CMS is gone in every language. Its copy
/// in the other language must not stay visible offline after one view
/// learned it.
library;

import 'package:campus_koethen/core/cache/cache_keys.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/api_client.dart';
import 'package:campus_koethen/core/network/api_failure.dart';
import 'package:campus_koethen/features/canteen/data/canteen_repository.dart';
import 'package:campus_koethen/features/contacts/data/contacts_repository.dart';
import 'package:campus_koethen/features/timetable/data/timetable_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';

typedef _Case = ({
  String code,
  String Function(String locale) key,
  Future<Object?> Function(ApiClient client, ContentCache cache) load,
});

final Map<String, _Case> _cases = <String, _Case>{
  'a contact area': (
    code: 'CONTACT_AREA_NOT_FOUND',
    key: (String locale) => CacheKeys.contactArea(locale, 'demo'),
    load: (ApiClient client, ContentCache cache) => ContactsRepository(
      client: client,
      cache: cache,
    ).fetchArea(locale: 'de', slug: 'demo'),
  ),
  'a canteen menu': (
    code: 'CANTEEN_NOT_FOUND',
    key: (String locale) => CacheKeys.canteenMenu(locale, 'demo'),
    load: (ApiClient client, ContentCache cache) => CanteenRepository(
      client: client,
      cache: cache,
    ).fetchMenu(locale: 'de', slug: 'demo'),
  ),
  'a timetable group': (
    code: 'TIMETABLE_GROUP_NOT_FOUND',
    key: (String locale) => CacheKeys.timetableGroup(locale, 'demo-group'),
    load: (ApiClient client, ContentCache cache) => TimetableRepository(
      client: client,
      cache: cache,
    ).fetchGroup(locale: 'de', groupId: 'demo-group'),
  ),
};

void main() {
  _cases.forEach((String name, _Case resource) {
    test('$name the API says is gone leaves no copy in any language', () async {
      final MemoryContentCache cache = MemoryContentCache();
      for (final String locale in <String>['de', 'en']) {
        await cache.write(resource.key(locale), <String, dynamic>{
          'data': <String, dynamic>{},
          'meta': <String, dynamic>{},
        });
      }
      final FakeHttpAdapter adapter = FakeHttpAdapter(
        (_) => FakeHttpResponse(<String, dynamic>{
          'error': <String, dynamic>{
            'status': 404,
            'code': resource.code,
            'message': 'Demo',
          },
        }, statusCode: 404),
      );

      await expectLater(
        resource.load(fakeApiClient(adapter), cache),
        throwsA(isA<ApiFailure>()),
      );

      expect(await cache.read(resource.key('de')), isNull);
      expect(await cache.read(resource.key('en')), isNull);
    });
  });
}
