// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/services.dart';
import '../../../core/documents/app_document.dart';

/// Plays one in-memory Moodle audio at a time. Native bridges never write the
/// bytes to a file; a session id prevents an old widget stopping a new player.
class MoodleAudioPlayer {
  MoodleAudioPlayer({MethodChannel? channel, required this.sessionId})
    : _channel =
          channel ??
          const MethodChannel('dev.erikengler.campuskoethen/moodle_audio');
  final MethodChannel _channel;
  final String sessionId;

  Future<void> play(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > kMaxInMemoryPreviewBytes) {
      throw ArgumentError('Invalid audio length');
    }
    return _channel.invokeMethod<void>('play', {
      'id': sessionId,
      'bytes': bytes,
    });
  }

  Future<void> pause() =>
      _channel.invokeMethod<void>('pause', {'id': sessionId});
  Future<void> resume() =>
      _channel.invokeMethod<void>('resume', {'id': sessionId});
  Future<void> stop() => _channel.invokeMethod<void>('stop', {'id': sessionId});
}
