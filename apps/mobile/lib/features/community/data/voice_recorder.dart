// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// The name a voice message is shared under (`AUD_20261205_192641.m4a`),
/// in the pattern photos and videos use.
String voiceMessageName(DateTime at) =>
    'AUD_${DateFormat('yyyyMMdd_HHmmss').format(at)}.m4a';

/// A finished recording, waiting in a private temporary file until it is
/// sent or discarded.
class VoiceRecording {
  const VoiceRecording({
    required this.duration,
    required this.length,
    required this.openRead,
    required this.discard,
  });

  final Duration duration;
  final int length;
  final Stream<Uint8List> Function() openRead;

  /// Deletes the recording; called once it is sent or thrown away.
  final Future<void> Function() discard;
}

/// Access to the microphone was refused.
class VoiceRecorderDenied implements Exception {
  const VoiceRecorderDenied();
}

/// The recording was too short to send (under [kMinVoiceRecording]); it is
/// already deleted.
class VoiceRecordingTooShort implements Exception {
  const VoiceRecordingTooShort();
}

/// Shorter recordings are taken for a slip of the finger and not sent.
const Duration kMinVoiceRecording = Duration(seconds: 1);

/// Records voice messages with the microphone, only while the user holds a
/// recording open. Nothing is recorded in the background.
abstract interface class VoiceRecorder {
  /// Asks for microphone access the first time, then starts recording.
  /// Throws [VoiceRecorderDenied] when access is refused.
  Future<void> start();

  /// Ends the recording and returns it. Throws [VoiceRecordingTooShort]
  /// for a recording too short to send.
  Future<VoiceRecording> stop();

  /// Ends the recording, if any, and deletes it.
  Future<void> cancel();
}

const MethodChannel voiceRecorderChannel = MethodChannel(
  'campus_koethen/voice_recorder',
);

/// AAC in an MP4 container (`.m4a`), mono; iOS AVAudioRecorder, Android
/// MediaRecorder (`AppDelegate.swift`, `VoiceRecorderBridge.kt`). The file
/// lies in the app's temporary directory.
class PlatformVoiceRecorder implements VoiceRecorder {
  const PlatformVoiceRecorder();

  static const MethodChannel _channel = voiceRecorderChannel;

  @override
  Future<void> start() async {
    try {
      await _channel.invokeMethod<void>('start');
    } on PlatformException catch (error) {
      if (error.code == 'denied') throw const VoiceRecorderDenied();
      rethrow;
    }
  }

  @override
  Future<VoiceRecording> stop() async {
    final Map<Object?, Object?>? result;
    try {
      result = await _channel.invokeMethod<Map<Object?, Object?>>('stop');
    } on PlatformException catch (error) {
      if (error.code == 'tooShort') throw const VoiceRecordingTooShort();
      rethrow;
    }
    if (result case {'path': final String path, 'durationMs': final int ms}) {
      final File file = File(path);
      if (Duration(milliseconds: ms) < kMinVoiceRecording) {
        if (await file.exists()) await file.delete();
        throw const VoiceRecordingTooShort();
      }
      return VoiceRecording(
        duration: Duration(milliseconds: ms),
        length: await file.length(),
        openRead: () => file.openRead().map(Uint8List.fromList),
        discard: () async {
          if (await file.exists()) await file.delete();
        },
      );
    }
    throw PlatformException(code: 'failed');
  }

  @override
  Future<void> cancel() => _channel.invokeMethod<void>('cancel');
}
