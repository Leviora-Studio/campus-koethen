// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import '../../../core/images/bounded_image.dart';
import '../../../core/images/encoded_image_size.dart';

/// The most pixels all pictures of one message may decode into together:
/// [maxDecodedImagePixels], 128 MiB. A message lays out every picture it
/// carries at once, and a few kilobytes of PNG can declare a quarter of a
/// gigabyte; one budget per message keeps hundreds of such pictures from
/// adding up. A newsletter's banners and logos take a few megapixels.
const int maxMailPicturePixels = maxDecodedImagePixels;

/// The most pixels the thumbnail of an attached picture may decode from:
/// 16 megapixels. A larger picture is shown with its icon until opened.
const int maxMailThumbnailPixels = 1 << 24;

/// The pixels [bytes] declare in their header ([encodedImageSize]), or
/// `null` when they declare none.
int? mailPicturePixels(Uint8List bytes) {
  final ({int width, int height})? size = encodedImageSize(bytes);
  return size == null ? null : size.width * size.height;
}

String? mailImageContentId(String? source) {
  if (source == null || !source.toLowerCase().startsWith('cid:')) return null;
  try {
    final id = Uri.decodeComponent(source.substring(4)).trim().toLowerCase();
    return id.isEmpty ? null : id;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

bool isSupportedMailImage(String? type) => const {
  'image/png',
  'image/jpeg',
  'image/gif',
  'image/webp',
}.contains(type?.toLowerCase());

Uint8List? decodeMailDataImage(String source) {
  if (!source.startsWith('data:') || source.length > 2 * 1024 * 1024) {
    return null;
  }
  try {
    final data = UriData.parse(source);
    if (!data.isBase64 || !isSupportedMailImage(data.mimeType)) return null;
    return data.contentAsBytes();
  } on FormatException {
    return null;
  }
}

/// The media type of supported picture bytes, read from their signature.
String? sniffMailImageType(Uint8List bytes) {
  bool startsWith(List<int> signature, [int offset = 0]) {
    if (bytes.length < offset + signature.length) return false;
    for (int i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  if (startsWith(const <int>[0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (startsWith(const <int>[0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (startsWith(const <int>[0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (startsWith(const <int>[0x52, 0x49, 0x46, 0x46]) &&
      startsWith(const <int>[0x57, 0x45, 0x42, 0x50], 8)) {
    return 'image/webp';
  }
  return null;
}
