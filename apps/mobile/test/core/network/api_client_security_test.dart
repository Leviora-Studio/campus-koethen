// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/api_client.dart';
import 'package:campus_koethen/core/network/api_failure.dart';
import 'package:campus_koethen/features/canteen/data/canteen_repository.dart';
import 'package:campus_koethen/features/contacts/data/contacts_repository.dart';
import 'package:campus_koethen/features/timetable/data/timetable_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/paced_body.dart';

void main() {
  test('Campus API reads never follow server-selected redirects', () async {
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (_) => FakeHttpResponse(envelope(<Object>[])),
    );
    final ApiClient client = fakeApiClient(adapter);

    await client.get<List<Object>>('/posts', parse: (_) => const <Object>[]);

    final RequestOptions request = adapter.requests.single;
    expect(request.followRedirects, isFalse);
  });

  test(
    'direct ApiClient.dio mutations also disable and enforce no redirects',
    () async {
      final FakeHttpAdapter adapter = FakeHttpAdapter(
        (_) => FakeHttpResponse(envelope(<Object>[])),
      );
      final ApiClient client = fakeApiClient(adapter);

      await client.dio.put<Object?>('/app/post-engagement/demo/reaction');
      expect(adapter.requests.single.followRedirects, isFalse);

      await expectLater(
        client.dio.put<Object?>(
          '/app/post-engagement/demo/reaction',
          options: Options(followRedirects: true),
        ),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests, hasLength(1));
    },
  );

  test(
    'refuses loopback HTTP when loopback is not opted in, and refuses userinfo',
    () async {
      final FakeHttpAdapter adapter = FakeHttpAdapter(
        (_) => FakeHttpResponse(envelope(<Object>[])),
      );
      final Dio loopbackDio = Dio(
        BaseOptions(baseUrl: 'http://127.0.0.1:3000/v1'),
      )..httpClientAdapter = adapter;
      final ApiClient locked = ApiClient(
        dio: loopbackDio,
        allowLoopback: false,
      );

      await expectLater(
        locked.dio.get<Object?>('/posts'),
        throwsA(isA<DioException>()),
      );

      final Dio userInfoDio = Dio(
        BaseOptions(baseUrl: 'https://user:pass@api.example.org/v1'),
      )..httpClientAdapter = adapter;
      final ApiClient userInfoClient = ApiClient(dio: userInfoDio);

      await expectLater(
        userInfoClient.dio.get<Object?>('/posts'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests, isEmpty);
    },
  );

  test('pins requests to the configured origin and /v1 prefix, refusing other hosts and traversal', () async {
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (_) => FakeHttpResponse(envelope(<Object>[])),
    );
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.example.org/v1'))
      ..httpClientAdapter = adapter;
    final ApiClient client = ApiClient(dio: dio, allowLoopback: false);

    await expectLater(
      client.dio.get<Object?>('https://other.example.org/v1/posts'),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      client.dio.get<Object?>('https://api.example.org:8443/v1/posts'),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      client.dio.get<Object?>('https://api.example.org/admin/secret'),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      client.dio.get<Object?>('/../admin/secret'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests, isEmpty);
  });

  test('canteen, contacts and timetable repositories percent-encode dynamic path segments', () async {
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (_) => FakeHttpResponse(envelope(<String, Object?>{})),
    );
    final ApiClient client = fakeApiClient(adapter);
    final ContentCache cache = MemoryContentCache();

    await CanteenRepository(client: client, cache: cache)
        .fetchMenu(locale: 'de', slug: '../evil?a=1')
        .then<void>((_) {}, onError: (_) {});
    await ContactsRepository(client: client, cache: cache)
        .fetchArea(locale: 'de', slug: '../evil#frag')
        .then<void>((_) {}, onError: (_) {});
    await TimetableRepository(client: client, cache: cache)
        .fetchGroup(locale: 'de', groupId: '../evil/extra')
        .then<void>((_) {}, onError: (_) {});

    expect(adapter.requests, hasLength(3));
    expect(adapter.requests[0].path, '/canteens/..%2Fevil%3Fa%3D1/menu');
    expect(adapter.requests[1].path, '/contact-areas/..%2Fevil%23frag');
    expect(adapter.requests[2].path, '/timetable/groups/..%2Fevil%2Fextra');
  });

  test('refuses oversized streamed API JSON responses instead of buffering unbounded memory', () async {
    final PacedBody body = PacedBody(chunks: 400);
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://localhost:3000/v1'))
      ..httpClientAdapter = PacedAdapter(
        (_) => body.response(200, 'application/json; charset=utf-8'),
      );
    final ApiClient client = ApiClient(dio: dio, allowLoopback: true);

    await expectLater(
      client.get<Object?>('/posts', parse: (Object? data) => data),
      throwsA(isA<ApiFailure>()),
    );
    expect(await body.stoppedAfterRefusal(), isTrue);
  });

  test(
    'refuses percent-encoded dot-segments and backslashes that escape /v1',
    () async {
      final FakeHttpAdapter adapter = FakeHttpAdapter(
        (_) => FakeHttpResponse(envelope(<Object>[])),
      );
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.example.org/v1'))
        ..httpClientAdapter = adapter;
      final ApiClient client = ApiClient(dio: dio, allowLoopback: false);

      for (final String bad in <String>[
        '/%2e%2e/admin/secret',
        '/%2E%2E/admin/secret',
        '/%2e%2e%2fadmin',
        '/posts/%2e%2e/secret',
        '/posts\\..\\secret',
        '/posts/%5csecret',
      ]) {
        await expectLater(
          client.dio.get<Object?>(bad),
          throwsA(isA<DioException>()),
          reason: bad,
        );
      }
      expect(adapter.requests, isEmpty);
    },
  );

  test('refuses oversized JSON responses before exhausting memory', () async {
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (_) => FakeHttpResponse(
        envelope(<String, Object?>{'blob': 'x' * (9 * 1024 * 1024)}),
      ),
    );
    final ApiClient client = fakeApiClient(adapter);

    await expectLater(
      client.get<Object?>('/posts', parse: (Object? d) => d),
      throwsA(
        isA<ApiFailure>().having(
          (ApiFailure f) => f.kind,
          'kind',
          ApiFailureKind.unknown,
        ),
      ),
    );
  });
}
