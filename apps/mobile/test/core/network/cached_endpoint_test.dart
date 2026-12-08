// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// A structurally broken response must never replace the last good list
/// (AGENTS.md §4, G-03).
///
/// Every list endpoint of the contract delivers `data` as a JSON array — an
/// empty one when there is nothing to show. The tolerant JSON readers turn
/// anything else (`null`, an object, a string) into an empty list, which used
/// to be cached over the last successful canteen list, news feed, contact
/// list or room catalogue.
library;

import 'dart:async';

import 'package:campus_koethen/core/cache/cache_keys.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/api_failure.dart';
import 'package:campus_koethen/core/network/cached_endpoint.dart';
import 'package:campus_koethen/core/network/loaded.dart';
import 'package:campus_koethen/features/canteen/data/canteen_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';

const String _cacheKey = 'canteens.de';

Map<String, dynamic> _canteen(String slug) => <String, dynamic>{
  'slug': slug,
  'displayName': 'Demo-Mensa $slug',
};

/// Serves whatever [body] currently holds, or fails when it is `null`.
class _Server {
  Object? body;
  bool fail = false;
  int statusCode = 200;

  FakeHttpAdapter get adapter => FakeHttpAdapter((RequestOptions options) {
    if (fail) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    return FakeHttpResponse(body, statusCode: statusCode);
  });
}

Map<String, dynamic> _error(String code) => <String, dynamic>{
  'error': <String, dynamic>{'status': 404, 'code': code, 'message': 'Demo'},
};

Future<Loaded<List<Canteen>>> _load(_Server server, ContentCache cache) =>
    CachedEndpoint(
      client: fakeApiClient(server.adapter),
      cache: cache,
    ).load<List<Canteen>>(
      path: '/canteens',
      cacheKey: _cacheKey,
      locale: 'de',
      parse: Canteen.listFromJson,
    );

Future<Loaded<List<Canteen>>> _loadMenu(
  ContentCache cache,
  FakeHttpAdapter adapter,
  String locale,
) => CachedEndpoint(client: fakeApiClient(adapter), cache: cache).load(
  path: '/canteens/demo/menu',
  cacheKey: 'menu.$locale.demo',
  sameResourceCacheKeys: const ['menu.de.demo', 'menu.en.demo'],
  locale: locale,
  parse: Canteen.listFromJson,
);

class _DelayedWriteCache extends MemoryContentCache {
  final writeStarted = Completer<void>();
  final finishWrite = Completer<void>();
  final germanDeleted = Completer<void>();

  @override
  Future<void> write(String key, Map<String, dynamic> payload) async {
    writeStarted.complete();
    await finishWrite.future;
    await super.write(key, payload);
  }

  @override
  Future<void> delete(String key) async {
    await super.delete(key);
    if (key == 'menu.de.demo') germanDeleted.complete();
  }
}

void main() {
  late _Server server;
  late MemoryContentCache cache;

  setUp(() async {
    server = _Server();
    cache = MemoryContentCache();
    // A previous, successful load.
    server.body = envelope(<Object>[_canteen('a'), _canteen('b')]);
    final Loaded<List<Canteen>> first = await _load(server, cache);
    expect(first.value, hasLength(2));
  });

  for (final MapEntry<String, Object?> broken in <String, Object?>{
    'missing': _missing,
    'null': null,
    'an object': <String, dynamic>{'slug': 'a'},
    'a string': 'kaputt',
  }.entries) {
    test(
      '`data` that is ${broken.key} does not overwrite the cached list',
      () async {
        server.body = broken.value == _missing
            ? <String, dynamic>{
                'meta': <String, dynamic>{'resolvedLocale': 'de'},
              }
            : envelope(broken.value);

        final Loaded<List<Canteen>> loaded = await _load(server, cache);

        expect(loaded.fromCache, isTrue);
        expect(loaded.value.map((Canteen c) => c.slug), <String>['a', 'b']);
        final CacheEntry? stored = await cache.read(_cacheKey);
        expect(stored!.payload['data'], hasLength(2));
      },
    );
  }

  test(
    'without a cached list a broken response is an error, not "empty"',
    () async {
      server.body = envelope(null);

      await expectLater(
        _load(server, MemoryContentCache()),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('a legitimately empty list is still accepted and cached', () async {
    server.body = envelope(<Object>[]);

    final Loaded<List<Canteen>> loaded = await _load(server, cache);

    expect(loaded.fromCache, isFalse);
    expect(loaded.value, isEmpty);
    final CacheEntry? stored = await cache.read(_cacheKey);
    expect(stored!.payload['data'], isEmpty);
  });

  test(
    'a resource the API says is gone is dropped, not served offline',
    () async {
      // A contact area taken down in the CMS: its staff data must not stay
      // visible under an "offline" notice until the cache happens to evict it.
      server
        ..statusCode = 404
        ..body = _error('CANTEEN_NOT_FOUND');

      await expectLater(
        _load(server, cache),
        throwsA(
          isA<ApiFailure>().having(
            (ApiFailure f) => f.kind,
            'kind',
            ApiFailureKind.notFound,
          ),
        ),
      );
      expect(await cache.read(_cacheKey), isNull);
    },
  );

  test(
    'a resource the API says is gone is dropped in every language',
    () async {
      // Taken down in the CMS, the area is gone in English as well; its English
      // copy must not stay visible offline after the German view learned it.
      String key(String locale) => 'canteen.menu.$locale.demo';
      await cache.write(key('de'), <String, dynamic>{'data': <Object>[]});
      await cache.write(key('en'), <String, dynamic>{'data': <Object>[]});
      await cache.write('canteen.menu.en.other', <String, dynamic>{
        'data': <Object>[],
      });
      server
        ..statusCode = 404
        ..body = _error('CANTEEN_NOT_FOUND');

      await expectLater(
        CachedEndpoint(
          client: fakeApiClient(server.adapter),
          cache: cache,
        ).load<List<Canteen>>(
          path: '/canteens/demo/menu',
          cacheKey: key('de'),
          sameResourceCacheKeys: CacheKeys.inEveryLocale(key),
          locale: 'de',
          parse: Canteen.listFromJson,
        ),
        throwsA(isA<ApiFailure>()),
      );

      expect(await cache.read(key('de')), isNull);
      expect(await cache.read(key('en')), isNull);
      expect(await cache.read('canteen.menu.en.other'), isNotNull);
    },
  );

  test('a 404 that names no resource still falls back to the cache', () async {
    // A route the edge or an older API does not know says nothing about
    // the content; the last good copy stays.
    server
      ..statusCode = 404
      ..body = _error('NOT_FOUND');

    final Loaded<List<Canteen>> loaded = await _load(server, cache);

    expect(loaded.fromCache, isTrue);
    expect(loaded.value, hasLength(2));
  });

  test(
    'a response already in flight cannot restore a withdrawn translation',
    () async {
      final oldStarted = Completer<void>();
      final oldResponse = Completer<FakeHttpResponse>();
      final adapter = FakeHttpAdapter((options) {
        if (options.queryParameters['locale'] == 'en') {
          oldStarted.complete();
          return oldResponse.future;
        }
        return FakeHttpResponse(_error('CANTEEN_NOT_FOUND'), statusCode: 404);
      });
      final older = _loadMenu(cache, adapter, 'en');
      await oldStarted.future;
      await expectLater(
        _loadMenu(cache, adapter, 'de'),
        throwsA(isA<ApiFailure>()),
      );
      final withdrawn = expectLater(older, throwsA(isA<ApiFailure>()));
      oldResponse.complete(FakeHttpResponse(envelope([_canteen('demo')])));
      await withdrawn;
      expect(await cache.read('menu.en.demo'), isNull);

      final republished = FakeHttpAdapter(
        (_) => FakeHttpResponse(envelope([_canteen('demo')])),
      );
      await _loadMenu(cache, republished, 'en');
      expect(await cache.read('menu.en.demo'), isNotNull);
    },
  );

  test(
    'withdrawal removes the result of an already started cache write',
    () async {
      final delayedCache = _DelayedWriteCache();
      final adapter = FakeHttpAdapter((options) {
        if (options.queryParameters['locale'] == 'en') {
          return FakeHttpResponse(envelope([_canteen('demo')]));
        }
        return FakeHttpResponse(_error('CANTEEN_NOT_FOUND'), statusCode: 404);
      });
      final oldLoad = expectLater(
        _loadMenu(delayedCache, adapter, 'en'),
        throwsA(isA<ApiFailure>()),
      );
      await delayedCache.writeStarted.future;
      final withdrawal = expectLater(
        _loadMenu(delayedCache, adapter, 'de'),
        throwsA(isA<ApiFailure>()),
      );
      await delayedCache.germanDeleted.future;
      delayedCache.finishWrite.complete();
      await Future.wait([oldLoad, withdrawal]);

      expect(await delayedCache.read('menu.de.demo'), isNull);
      expect(await delayedCache.read('menu.en.demo'), isNull);
    },
  );

  test('a broken cached envelope is not served as an empty list', () async {
    // Written before the check existed.
    await cache.write(_cacheKey, <String, dynamic>{
      'data': null,
      'meta': <String, dynamic>{},
    });
    server.fail = true;

    await expectLater(_load(server, cache), throwsA(isA<ApiFailure>()));
  });
}

/// Marks the case where the envelope has no `data` key at all.
const Object _missing = Object();
