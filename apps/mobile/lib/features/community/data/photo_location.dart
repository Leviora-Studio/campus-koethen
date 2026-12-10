// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/services.dart';

import '../domain/talk_api.dart';

/// Builds the upload for cleaned photo [bytes], updating [original]'s media
/// type and file extension when native metadata stripping re-encoded a format
/// such as HEIC or WebP into JPEG or PNG.
TalkUploadFile cleanedPhotoUpload(TalkUploadFile original, Uint8List bytes) {
  String mediaType = original.mediaType;
  String filename = original.filename;
  if (_isJpeg(bytes) && mediaType.toLowerCase() != 'image/jpeg') {
    mediaType = 'image/jpeg';
    filename = _replaceExtension(filename, '.jpg');
  } else if (_isPng(bytes) && mediaType.toLowerCase() != 'image/png') {
    mediaType = 'image/png';
    filename = _replaceExtension(filename, '.png');
  }
  return TalkUploadFile(
    filename: filename,
    mediaType: mediaType,
    length: bytes.length,
    openRead: () => Stream<Uint8List>.value(bytes),
  );
}

bool _isJpeg(Uint8List b) =>
    b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

bool _isPng(Uint8List b) =>
    b.length >= 8 &&
    b[0] == 0x89 &&
    b[1] == 0x50 &&
    b[2] == 0x4E &&
    b[3] == 0x47 &&
    b[4] == 0x0D &&
    b[5] == 0x0A &&
    b[6] == 0x1A &&
    b[7] == 0x0A;

String _replaceExtension(String name, String ext) {
  final int dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name$ext';
  return '${name.substring(0, dot)}$ext';
}

/// Finds and removes the location (GPS metadata) a photo file carries.
/// Works on the device only; the photo never leaves it for this.
abstract interface class PhotoLocationTool {
  /// Whether the photo at [path] records where it was taken.
  Future<bool> hasLocation(String path);

  /// The photo at [path] as bytes in the same format, without its
  /// location; everything else is kept. Throws when the location cannot be
  /// removed or is still there afterwards.
  Future<Uint8List> withoutLocation(String path);
}

/// iOS: ImageIO; Android: ExifInterface (both native, `AppDelegate.swift`
/// and `PhotoLocationBridge.kt`). The copy is written to memory or to a
/// temporary file that is deleted before the bytes are returned.
class PlatformPhotoLocationTool implements PhotoLocationTool {
  const PlatformPhotoLocationTool();

  static const MethodChannel _channel = MethodChannel(
    'campus_koethen/photo_location',
  );

  @override
  Future<bool> hasLocation(String path) async =>
      await _channel.invokeMethod<bool>('hasLocation', <String, Object>{
        'path': path,
      }) ??
      false;

  @override
  Future<Uint8List> withoutLocation(String path) async {
    final Uint8List? bytes = await _channel.invokeMethod<Uint8List>(
      'withoutLocation',
      <String, Object>{'path': path},
    );
    if (bytes == null || bytes.isEmpty) {
      throw PlatformException(code: 'failed');
    }
    return bytes;
  }
}
