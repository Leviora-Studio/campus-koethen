// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_koethen/core/images/bounded_image.dart';
import 'package:campus_koethen/core/images/encoded_image_size.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/crafted_images.dart';

final Uint8List _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2xUAAAAASUVORK5CYII=',
);

/// Resolves [provider] for real and reports what came of it.
Future<Object> _resolve(WidgetTester tester, ImageProvider provider) async {
  final Object? outcome = await tester.runAsync(() {
    final Completer<Object> done = Completer<Object>();
    final ImageStream stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo image, bool _) {
        done.complete(
          Size(image.image.width.toDouble(), image.image.height.toDouble()),
        );
        stream.removeListener(listener);
      },
      onError: (Object error, StackTrace? _) {
        done.complete(error);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return done.future;
  });
  return outcome!;
}

void main() {
  group('a picture opened on purpose', () {
    Uint8List jpeg(int width, int height) => Uint8List.fromList(<int>[
      0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, //
      height >> 8, height & 0xFF, width >> 8, width & 0xFF, 0x01, 0, 0, 0,
    ]);
    Future<Object> keyOf(ImageProvider provider) =>
        provider.obtainKey(ImageConfiguration.empty);

    test('a JPEG of more pixels than may be decoded — a 108-megapixel '
        'photo — is decoded at a fraction of its size', () async {
      final Uint8List photo = jpeg(12000, 9000);
      expect(
        await keyOf(openedImage(photo)),
        await keyOf(
          boundedMemoryImage(
            photo,
            cacheWidth: 5880,
            maxPixels: maxScaledOpenedImagePixels,
            maxTargetPixels: maxOpenedImagePixels,
          ),
        ),
      );
    });

    test('clamps post-EXIF target dimensions when orientation swaps axes', () {
      // A 16000 × 6000 JPEG rotated 90° by EXIF is handed to getTargetSize as
      // 6000 × 16000. A pre-rotation width target of 7840 would leave it at
      // 96 MP (> 64 MP) unless BoundedImage enforces maxTargetPixels on the
      // codec's true post-orientation dimensions.
      final target = boundedTargetImageSize(
        width: 6000,
        height: 16000,
        requestedWidth: 7840,
        requestedHeight: null,
        maxTargetPixels: maxOpenedImagePixels,
      );
      expect(target.width, isNotNull);
      expect(target.height, isNotNull);
      expect(
        imageDimensionsExceedMaxPixels(
          target.width!,
          target.height!,
          maxOpenedImagePixels,
        ),
        isFalse,
      );
    });

    test('one within the limit is decoded at its own size', () async {
      final Uint8List photo = jpeg(8000, 6000);
      expect(
        await keyOf(openedImage(photo)),
        await keyOf(boundedMemoryImage(photo, maxPixels: maxOpenedImagePixels)),
      );
    });

    test('a PNG, decoded whole, and a JPEG past any photo are held to the '
        'limit', () async {
      for (final Uint8List picture in <Uint8List>[
        hugePng(12000, 9000),
        jpeg(20000, 16000),
      ]) {
        expect(
          await keyOf(openedImage(picture)),
          await keyOf(
            boundedMemoryImage(picture, maxPixels: maxOpenedImagePixels),
          ),
        );
      }
    });
  });

  group('the size a picture declares', () {
    test('is read from a PNG header without decoding', () {
      expect(encodedImageSize(hugePng(8000, 6000)), (
        width: 8000,
        height: 6000,
      ));
      expect(encodedImageSize(_onePixelPng), (width: 1, height: 1));
    });

    test('is read from GIF, JPEG and the three kinds of WebP', () {
      final Uint8List gif = Uint8List.fromList(<int>[
        ...'GIF89a'.codeUnits, 0x40, 0x1F, 0x70, 0x17, 0, 0, 0, //
      ]);
      expect(encodedImageSize(gif), (width: 8000, height: 6000));

      final Uint8List jpeg = Uint8List.fromList(<int>[
        0xFF, 0xD8, // start of image
        0xFF, 0xE0, 0x00, 0x04, 0x4A, 0x46, // APP0, skipped by its length
        0xFF, 0xC2, 0x00, 0x0B, 0x08, 0x17, 0x70, 0x1F, 0x40, 0x01, 0, 0, 0,
      ]);
      expect(encodedImageSize(jpeg), (width: 8000, height: 6000));

      Uint8List webp(String kind, List<int> payload) =>
          Uint8List.fromList(<int>[
            ...'RIFF'.codeUnits,
            0,
            0,
            0,
            0,
            ...'WEBP'.codeUnits,
            ...kind.codeUnits,
            payload.length,
            0,
            0,
            0,
            ...payload,
          ]);
      // VP8X: flags, three reserved bytes, width - 1 and height - 1 in 24 bit.
      expect(
        encodedImageSize(
          webp('VP8X', <int>[0, 0, 0, 0, 0x3F, 0x1F, 0, 0x6F, 0x17, 0]),
        ),
        (width: 8000, height: 6000),
      );
      // VP8L: signature, then width - 1 and height - 1 in 14 bit each.
      const int bits = (8000 - 1) | ((6000 - 1) << 14);
      expect(
        encodedImageSize(
          webp('VP8L', <int>[
            0x2F,
            bits & 0xFF,
            (bits >> 8) & 0xFF,
            (bits >> 16) & 0xFF,
            (bits >> 24) & 0xFF,
          ]),
        ),
        (width: 8000, height: 6000),
      );
      // VP8: frame tag, start code, then width and height in 14 bit.
      expect(
        encodedImageSize(
          webp('VP8 ', <int>[
            0,
            0,
            0,
            0x9D,
            0x01,
            0x2A,
            0x40,
            0x1F,
            0x70,
            0x17,
          ]),
        ),
        (width: 8000, height: 6000),
      );
    });

    test('is unknown for anything else or a header cut short', () {
      expect(encodedImageSize(Uint8List.fromList(<int>[1, 2, 3])), isNull);
      expect(encodedImageSize(hugePng(10, 10).sublist(0, 20)), isNull);
      expect(
        encodedImageSize(Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9])),
        isNull,
      );
    });

    test('rejects zero or out-of-spec PNG dimensions', () {
      expect(encodedImageSize(hugePng(0, 10)), isNull);
      expect(encodedImageSize(hugePng(10, 0)), isNull);
      // PNG dimensions must not exceed 2^31 - 1 (0x7FFFFFFF).
      expect(encodedImageSize(hugePng(0x80000000, 1)), isNull);
    });
  });

  group('BoundedImage', () {
    test('detects pixel overflow without 64-bit wraparound', () {
      // (1 << 32) * (1 << 32) wraps to 0 in signed 64-bit arithmetic.
      expect(
        imageDimensionsExceedMaxPixels(1 << 32, 1 << 32, maxDecodedImagePixels),
        isTrue,
      );
      expect(
        imageDimensionsExceedMaxPixels(0, 10, maxDecodedImagePixels),
        isTrue,
      );
      expect(
        imageDimensionsExceedMaxPixels(-1, 10, maxDecodedImagePixels),
        isTrue,
      );
      expect(
        imageDimensionsExceedMaxPixels(4000, 3000, maxDecodedImagePixels),
        isFalse,
      );
    });
    testWidgets('refuses a picture larger than it may decode, before '
        'decoding it', (WidgetTester tester) async {
      final Object outcome = await _resolve(
        tester,
        BoundedImage(MemoryImage(hugePng(8000, 8000))),
      );

      expect(outcome, isA<ImageTooLargeException>());
    });

    testWidgets('decodes an ordinary picture as before, resized on request', (
      WidgetTester tester,
    ) async {
      expect(
        await _resolve(tester, BoundedImage(MemoryImage(hugePng(1, 1)))),
        const Size(1, 1),
      );
      expect(
        await _resolve(
          tester,
          boundedMemoryImage(hugePng(400, 200), cacheWidth: 100),
        ),
        const Size(100, 50),
      );
    });

    test('keeps the limit in its cache key', () {
      final MemoryImage inner = MemoryImage(_onePixelPng);
      expect(
        BoundedImage(inner, maxPixels: 10),
        isNot(BoundedImage(inner, maxPixels: 20)),
      );
      expect(BoundedImage(inner), BoundedImage(inner));
    });
  });
}
