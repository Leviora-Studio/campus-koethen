// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/network/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';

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
}
