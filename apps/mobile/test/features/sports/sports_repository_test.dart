// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/loaded.dart';
import 'package:campus_koethen/features/sports/data/sports_models.dart';
import 'package:campus_koethen/features/sports/data/sports_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';
import 'sports_fixture.dart';

void main() {
  late SafeContentCache cache;

  setUp(() => cache = SafeContentCache(MemoryContentCache()));

  SportsRepository repository(FakeHttpAdapter adapter) =>
      SportsRepository(client: fakeApiClient(adapter), cache: cache);

  test('reads the whole catalogue from /sports, without a site', () async {
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (RequestOptions _) => FakeHttpResponse(
        envelope(
          sportsPayload(),
          meta: <String, dynamic>{
            'lastSuccessfulSyncAt': '2026-12-06T18:00:00.000Z',
            'dataStale': false,
          },
        ),
      ),
    );

    final Loaded<SportsCatalog> loaded = await repository(
      adapter,
    ).fetchCatalog(locale: 'de');

    expect(adapter.requests.single.uri.path, '/v1/sports');
    expect(adapter.requests.single.uri.queryParameters, <String, String>{
      'locale': 'de',
    });
    expect(loaded.fromCache, isFalse);
    expect(loaded.value.offers, hasLength(10));
    expect(loaded.meta.lastSuccessfulSyncAt, DateTime.utc(2026, 12, 6, 18));
  });

  test('falls back to the cached list when offline, and says so', () async {
    await repository(
      FakeHttpAdapter(
        (RequestOptions _) => FakeHttpResponse(envelope(sportsPayload())),
      ),
    ).fetchCatalog(locale: 'de');

    final Loaded<SportsCatalog> offline = await repository(
      FakeHttpAdapter((RequestOptions options) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }),
    ).fetchCatalog(locale: 'de');

    expect(offline.fromCache, isTrue);
    expect(offline.cachedAt, isNotNull);
    expect(offline.value.offers, hasLength(10));
  });

  test('never caches a broken answer over the last good list', () async {
    await repository(
      FakeHttpAdapter(
        (RequestOptions _) => FakeHttpResponse(envelope(sportsPayload())),
      ),
    ).fetchCatalog(locale: 'de');

    final Loaded<SportsCatalog> afterBroken = await repository(
      FakeHttpAdapter(
        (RequestOptions _) =>
            FakeHttpResponse(envelope(<String, dynamic>{'offers': null})),
      ),
    ).fetchCatalog(locale: 'de');

    expect(afterBroken.fromCache, isTrue);
    expect(afterBroken.value.offers, hasLength(10));
  });

  test('keeps the languages apart in the cache', () async {
    await repository(
      FakeHttpAdapter(
        (RequestOptions _) => FakeHttpResponse(envelope(sportsPayload())),
      ),
    ).fetchCatalog(locale: 'de');

    await expectLater(
      repository(
        FakeHttpAdapter((RequestOptions options) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
        }),
      ).fetchCatalog(locale: 'en'),
      throwsA(anything),
    );
  });
}
