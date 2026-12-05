// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/services.dart';

import '../documents/app_document.dart';

/// Plays audio held in memory; what a widget needs from a player.
abstract interface class AudioPlayback {
  Future<void> play(Uint8List bytes);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();

  /// The length of [bytes] as audio, without playing them. Throws when the
  /// device cannot play them.
  Future<Duration> probe(Uint8List bytes);

  /// Where this playback is.
  Future<Duration> position();

  /// Moves this playback to [to].
  Future<void> seek(Duration to);

  /// Fires when this playback ends: at its end, or because another audio
  /// took over or the app went to the background.
  Stream<void> get finished;
}

/// Plays one in-memory audio at a time (Moodle audio, chat voice messages).
/// Native bridges never write the bytes to a file; a session id prevents an
/// old widget stopping a new player.
class MemoryAudioPlayer implements AudioPlayback {
  MemoryAudioPlayer({MethodChannel? channel, required this.sessionId})
    : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel = MethodChannel(
    'dev.erikengler.campuskoethen/moodle_audio',
  );

  /// Ends the native side reports, by session id; one listener per channel.
  static final StreamController<String> _ended =
      StreamController<String>.broadcast();
  static final Set<String> _listening = <String>{};

  final MethodChannel _channel;
  final String sessionId;

  void _listen() {
    if (!_listening.add(_channel.name)) return;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method != 'finished') return;
      if (call.arguments case {'id': final String id}) _ended.add(id);
    });
  }

  @override
  Stream<void> get finished {
    _listen();
    return _ended.stream.where((String id) => id == sessionId);
  }

  @override
  Future<void> play(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > kMaxInMemoryPreviewBytes) {
      throw ArgumentError('Invalid audio length');
    }
    _listen();
    return _channel.invokeMethod<void>('play', {
      'id': sessionId,
      'bytes': bytes,
    });
  }

  @override
  Future<Duration> probe(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > kMaxInMemoryPreviewBytes) {
      throw ArgumentError('Invalid audio length');
    }
    final int? ms = await _channel.invokeMethod<int>('probe', {
      'id': sessionId,
      'bytes': bytes,
    });
    if (ms == null || ms <= 0) throw PlatformException(code: 'playback');
    return Duration(milliseconds: ms);
  }

  @override
  Future<Duration> position() async {
    final int? ms = await _channel.invokeMethod<int>('position', {
      'id': sessionId,
    });
    return Duration(milliseconds: ms ?? 0);
  }

  @override
  Future<void> seek(Duration to) => _channel.invokeMethod<void>('seek', {
    'id': sessionId,
    'ms': to.inMilliseconds,
  });

  @override
  Future<void> pause() =>
      _channel.invokeMethod<void>('pause', {'id': sessionId});
  @override
  Future<void> resume() =>
      _channel.invokeMethod<void>('resume', {'id': sessionId});
  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop', {'id': sessionId});
}
