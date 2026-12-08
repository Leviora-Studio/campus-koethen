// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

/// The size in pixels that a PNG, GIF, JPEG or WebP picture declares in its
/// header, read without decoding anything — or `null` when [bytes] are none
/// of these or end before the size.
///
/// What a picture costs once decoded follows from this size alone, four
/// bytes a pixel, whatever the size of its file: a few kilobytes of PNG can
/// declare a quarter of a gigabyte. The decoders read the size from the same
/// place.
({int width, int height})? encodedImageSize(Uint8List bytes) =>
    _png(bytes) ?? _gif(bytes) ?? _jpeg(bytes) ?? _webp(bytes);

/// Whether [bytes] are a JPEG or WebP: pictures the decoders read straight
/// at a fraction of their size when a smaller one is asked for. A PNG or GIF
/// is decoded at full size first, whatever size is asked for.
bool encodedImageDecodesScaled(Uint8List bytes) =>
    _startsWith(bytes, const <int>[0xFF, 0xD8, 0xFF]) ||
    (_startsWith(bytes, 'RIFF'.codeUnits) &&
        _startsWith(bytes, 'WEBP'.codeUnits, 8));

bool _startsWith(Uint8List bytes, List<int> signature, [int offset = 0]) {
  if (bytes.length < offset + signature.length) return false;
  for (int i = 0; i < signature.length; i++) {
    if (bytes[offset + i] != signature[i]) return false;
  }
  return true;
}

int _uint16Be(Uint8List b, int i) => b[i] << 8 | b[i + 1];
int _uint16Le(Uint8List b, int i) => b[i] | b[i + 1] << 8;
int _uint24Le(Uint8List b, int i) => b[i] | b[i + 1] << 8 | b[i + 2] << 16;
int _uint32Be(Uint8List b, int i) =>
    b[i] << 24 | b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3];

/// The `IHDR` chunk, which a PNG must begin with.
({int width, int height})? _png(Uint8List b) {
  if (!_startsWith(b, const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]) ||
      !_startsWith(b, 'IHDR'.codeUnits, 12) ||
      b.length < 24) {
    return null;
  }
  final int width = _uint32Be(b, 16);
  final int height = _uint32Be(b, 20);
  // PNG spec limits width and height to 1 .. 2^31 - 1.
  if (width <= 0 || height <= 0 || width > 0x7FFFFFFF || height > 0x7FFFFFFF) {
    return null;
  }
  return (width: width, height: height);
}

/// The logical screen, which every frame is drawn into.
({int width, int height})? _gif(Uint8List b) {
  if (!_startsWith(b, 'GIF8'.codeUnits) || b.length < 10) return null;
  final int width = _uint16Le(b, 6);
  final int height = _uint16Le(b, 8);
  if (width <= 0 || height <= 0) return null;
  return (width: width, height: height);
}

/// The first start-of-frame segment, found by skipping every segment before
/// it by its length, as the decoder does.
({int width, int height})? _jpeg(Uint8List b) {
  if (!_startsWith(b, const <int>[0xFF, 0xD8])) return null;
  int i = 2;
  while (i + 1 < b.length) {
    if (b[i] != 0xFF) return null;
    final int marker = b[i + 1];
    i += 2;
    if (marker == 0xFF) {
      i--; // a fill byte before the marker
      continue;
    }
    // Markers without a segment: TEM, the restart markers and SOI.
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) continue;
    // The end of the picture or its scan data, with no frame before it.
    if (marker == 0xD9 || marker == 0xDA) return null;
    if (i + 2 > b.length) return null;
    final int length = _uint16Be(b, i);
    if (length < 2) return null;
    final bool frame =
        marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 && // Huffman tables
        marker != 0xC8 && // reserved
        marker != 0xCC; // arithmetic coding conditioning
    if (frame) {
      // Length, sample precision, then height and width.
      if (i + 7 > b.length) return null;
      final int width = _uint16Be(b, i + 5);
      final int height = _uint16Be(b, i + 3);
      if (width <= 0 || height <= 0) return null;
      return (width: width, height: height);
    }
    i += length;
  }
  return null;
}

/// The canvas of an extended WebP, or the frame of a simple lossy or
/// lossless one.
({int width, int height})? _webp(Uint8List b) {
  if (!_startsWith(b, 'RIFF'.codeUnits) ||
      !_startsWith(b, 'WEBP'.codeUnits, 8)) {
    return null;
  }
  const int payload = 20;
  if (_startsWith(b, 'VP8X'.codeUnits, 12)) {
    if (b.length < payload + 10) return null;
    return (
      width: _uint24Le(b, payload + 4) + 1,
      height: _uint24Le(b, payload + 7) + 1,
    );
  }
  if (_startsWith(b, 'VP8L'.codeUnits, 12)) {
    if (b.length < payload + 5 || b[payload] != 0x2F) return null;
    final int bits =
        b[payload + 1] |
        b[payload + 2] << 8 |
        b[payload + 3] << 16 |
        b[payload + 4] << 24;
    return (width: (bits & 0x3FFF) + 1, height: ((bits >> 14) & 0x3FFF) + 1);
  }
  if (_startsWith(b, 'VP8 '.codeUnits, 12)) {
    if (b.length < payload + 10 ||
        !_startsWith(b, const <int>[0x9D, 0x01, 0x2A], payload + 3)) {
      return null;
    }
    final int width = _uint16Le(b, payload + 6) & 0x3FFF;
    final int height = _uint16Le(b, payload + 8) & 0x3FFF;
    if (width <= 0 || height <= 0) return null;
    return (width: width, height: height);
  }
  return null;
}
