// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/services.dart';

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
