// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Lets the engine decode pictures for real, pumping until [finder] shows or
/// about two seconds have passed.
Future<void> decodeUntil(WidgetTester tester, Finder finder) async {
  for (int i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

/// A valid, all-black PNG of [width] × [height] pixels at one bit per pixel:
/// a few kilobytes that decode into `width * height * 4` bytes — the
/// picture any sender can put into a mail to exhaust the device's memory.
Uint8List hugePng(int width, int height) => _png(width, height, bitDepth: 1);

/// A PNG whose header declares [width] × [height] pixels like any other, but
/// at a bit depth no decoder accepts: it passes every check of its size and
/// then fails to decode.
Uint8List undecodablePng(int width, int height) =>
    _png(width, height, bitDepth: 3);

Uint8List _png(int width, int height, {required int bitDepth}) {
  final int rowBytes = 1 + (width + 7) ~/ 8; // filter byte + 1-bit pixels
  final ZLibEncoder zlib = ZLibEncoder(level: 9);
  final List<int> pixels = zlib.convert(Uint8List(rowBytes * height));
  final BytesBuilder out = BytesBuilder()
    ..add(const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> data) {
    final List<int> typed = <int>[...type.codeUnits, ...data];
    out
      ..add(_uint32(data.length))
      ..add(typed)
      ..add(_uint32(_crc32(typed)));
  }

  chunk('IHDR', <int>[
    ..._uint32(width),
    ..._uint32(height),
    bitDepth,
    0, // grayscale
    0, // deflate
    0, // adaptive filtering
    0, // no interlace
  ]);
  chunk('IDAT', pixels);
  chunk('IEND', const <int>[]);
  return out.toBytes();
}

List<int> _uint32(int value) => <int>[
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];

final List<int> _crcTable = List<int>.generate(256, (int n) {
  int c = n;
  for (int k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  int crc = 0xFFFFFFFF;
  for (final int byte in bytes) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return crc ^ 0xFFFFFFFF;
}
