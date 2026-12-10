// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:campus_koethen/core/network/campus_media_cache.dart';
import 'package:campus_koethen/core/widgets/remote_image.dart';
import 'package:campus_koethen/features/news/data/news_models.dart';
import 'package:campus_koethen/features/news/presentation/post_image_preview.dart';
import 'package:dio/dio.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/crafted_images.dart';
import '../../support/pump_app.dart';

final Uint8List _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2xUAAAAASUVORK5CYII=',
);

class _MediaReply {
  const _MediaReply({
    required this.statusCode,
    this.bytes = const <int>[],
    this.chunks,
    this.headers = const <String, List<String>>{},
  });

  final int statusCode;
  final List<int> bytes;
  final List<List<int>>? chunks;
  final Map<String, List<String>> headers;
}

class _FakeMediaAdapter implements HttpClientAdapter {
  _FakeMediaAdapter(this.handler);

  final FutureOr<_MediaReply> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final _MediaReply reply = await handler(options);
    final Stream<Uint8List> stream = reply.chunks != null
        ? Stream<Uint8List>.fromIterable(reply.chunks!.map(Uint8List.fromList))
        : Stream<Uint8List>.value(Uint8List.fromList(reply.bytes));
    return ResponseBody(stream, reply.statusCode, headers: reply.headers);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const String origin = 'https://api.example.org';
  const String validUrl = '$origin/v1/media/uploads/campus_photo.png';

  CampusMediaFileService service(
    _FakeMediaAdapter adapter, {
    String baseUrl = origin,
    bool allowLoopback = false,
    int maxBytes = kCampusMediaMaxBytes,
  }) => CampusMediaFileService(
    dio: Dio()..httpClientAdapter = adapter,
    baseUrl: baseUrl,
    allowLoopback: allowLoopback,
    maxBytes: maxBytes,
  );

  group('CampusMediaFileService', () {
    test('fetches a valid raster image from the exact API origin', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => _MediaReply(
          statusCode: 200,
          bytes: _onePixelPng,
          headers: <String, List<String>>{
            'content-type': <String>['image/png'],
            'etag': <String>['"abc123"'],
            'cache-control': <String>['public, max-age=3600'],
          },
        ),
      );

      final FileServiceResponse response = await service(adapter).get(
        validUrl,
        headers: const <String, String>{
          'If-None-Match': '"old"',
          'X-Ignored': 'secret',
        },
      );

      expect(response.statusCode, 200);
      expect(response.eTag, '"abc123"');
      expect(response.fileExtension, '.png');
      final List<int> body = await response.content.expand((e) => e).toList();
      expect(body, _onePixelPng);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.followRedirects, isFalse);
      expect(adapter.requests.single.headers['if-none-match'], '"old"');
      expect(adapter.requests.single.headers.containsKey('X-Ignored'), isFalse);
    });

    test('caps a max-age no date can be moved by at thirty days', () async {
      // 9e12 seconds is past the largest instant a DateTime can hold; adding
      // it to "now" threw, and the image never appeared.
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => _MediaReply(
          statusCode: 200,
          bytes: _onePixelPng,
          headers: <String, List<String>>{
            'content-type': <String>['image/png'],
            'cache-control': <String>['public, max-age=9000000000000'],
          },
        ),
      );
      final DateTime before = DateTime.now();

      final FileServiceResponse response = await service(adapter).get(validUrl);

      expect(response.statusCode, 200);
      expect(
        response.validTill.isAfter(before.add(const Duration(days: 29))),
        isTrue,
      );
      expect(
        response.validTill.isBefore(before.add(const Duration(days: 31))),
        isTrue,
      );
    });

    test(
      'honors max-age=0 and never lets max-age override no-cache/no-store',
      () async {
        for (final String header in <String>[
          'max-age=0',
          'no-cache, max-age=3600',
          'no-store, max-age=3600',
        ]) {
          final _FakeMediaAdapter adapter = _FakeMediaAdapter(
            (_) => _MediaReply(
              statusCode: 200,
              bytes: _onePixelPng,
              headers: <String, List<String>>{
                'content-type': <String>['image/png'],
                'cache-control': <String>[header],
              },
            ),
          );

          final FileServiceResponse response = await service(adapter)
              .get(validUrl);
          final DateTime after = DateTime.now();

          expect(
            response.validTill.isAfter(after.add(const Duration(seconds: 1))),
            isFalse,
            reason: 'Cache-Control "$header" must expire immediately',
          );
        }
      },
    );

    test('forwards 304 Not Modified without requiring a body', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => const _MediaReply(
          statusCode: 304,
          headers: <String, List<String>>{
            'etag': <String>['"same"'],
          },
        ),
      );

      final FileServiceResponse response = await service(adapter).get(
        validUrl,
        headers: const <String, String>{'If-None-Match': '"same"'},
      );

      expect(response.statusCode, 304);
      expect(response.eTag, '"same"');
    });

    test('never follows 3xx redirects', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => const _MediaReply(
          statusCode: 302,
          headers: <String, List<String>>{
            'location': <String>['https://evil.example/track.png'],
          },
        ),
      );

      await expectLater(
        service(adapter).get(validUrl),
        throwsA(isA<CampusMediaRejectedException>()),
      );
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.followRedirects, isFalse);
    });

    test('refuses foreign hosts, cleartext HTTP, userinfo, query, and non-media paths', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => _MediaReply(statusCode: 200, bytes: _onePixelPng),
      );
      final CampusMediaFileService client = service(adapter);

      for (final String bad in <String>[
        'https://evil.example/v1/media/uploads/campus_photo.png',
        'http://api.example.org/v1/media/uploads/campus_photo.png',
        'https://api.example.org:8443/v1/media/uploads/campus_photo.png',
        'https://user@api.example.org/v1/media/uploads/campus_photo.png',
        '$validUrl?track=1',
        '$validUrl#frag',
        '$origin/v1/media/files/secret.pdf',
        '$origin/v1/media/uploads/../secret.png',
      ]) {
        await expectLater(
          client.get(bad),
          throwsA(isA<CampusMediaRejectedException>()),
          reason: bad,
        );
      }
      expect(adapter.requests, isEmpty);
    });

    test('refuses loopback HTTP unless explicitly opted in', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => _MediaReply(
          statusCode: 200,
          bytes: _onePixelPng,
          headers: <String, List<String>>{
            'content-type': <String>['image/png'],
          },
        ),
      );
      const String localUrl = 'http://127.0.0.1:3000/v1/media/uploads/a.png';

      await expectLater(
        service(
          adapter,
          baseUrl: 'http://127.0.0.1:3000',
          allowLoopback: false,
        ).get(localUrl),
        throwsA(isA<CampusMediaRejectedException>()),
      );
      expect(adapter.requests, isEmpty);

      final FileServiceResponse allowed = await service(
        adapter,
        baseUrl: 'http://127.0.0.1:3000',
        allowLoopback: true,
      ).get(localUrl);
      expect(allowed.statusCode, 200);
    });

    test('refuses SVG, HTML, and non-raster responses', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => _MediaReply(
          statusCode: 200,
          bytes: utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"/>'),
          headers: <String, List<String>>{
            'content-type': <String>['image/svg+xml'],
          },
        ),
      );

      await expectLater(
        service(adapter).get(validUrl),
        throwsA(isA<CampusMediaRejectedException>()),
      );
    });

    test('refuses responses exceeding the byte cap', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => _MediaReply(
          statusCode: 200,
          chunks: <List<int>>[List<int>.filled(64, 0), List<int>.filled(64, 0)],
          headers: <String, List<String>>{
            'content-type': <String>['image/png'],
          },
        ),
      );

      await expectLater(
        service(adapter, maxBytes: 100).get(validUrl),
        throwsA(isA<CampusMediaRejectedException>()),
      );
    });

    test('refuses decompression bombs before caching or decoding', () async {
      final _FakeMediaAdapter adapter = _FakeMediaAdapter(
        (_) => _MediaReply(
          statusCode: 200,
          bytes: hugePng(8000, 8000),
          headers: <String, List<String>>{
            'content-type': <String>['image/png'],
          },
        ),
      );

      await expectLater(
        service(adapter).get(validUrl),
        throwsA(isA<CampusMediaRejectedException>()),
      );
    });
  });

  group('editorial image widgets', () {
    testWidgets('RemoteImage uses CampusMediaCacheManager', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: RemoteImage(url: '/v1/media/uploads/artikel.png'),
          ),
        ),
      );

      final CachedNetworkImage image = tester.widget<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );
      expect(image.cacheManager, same(CampusMediaCacheManager.instance));
    });

    testWidgets('PostImagePreview uses CampusMediaCacheManager everywhere', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: PostImagePreview(
            image: NewsImage(
              url: '/v1/media/uploads/banner.jpg',
              alternativeText: 'Demo',
              width: 1600,
              height: 900,
            ),
          ),
        ),
      );

      final List<CachedNetworkImage> preview = tester
          .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .toList();
      expect(preview, hasLength(2));
      for (final CachedNetworkImage image in preview) {
        expect(image.cacheManager, same(CampusMediaCacheManager.instance));
      }
    });
  });
}
