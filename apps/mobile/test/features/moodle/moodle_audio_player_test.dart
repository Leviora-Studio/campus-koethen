// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer


import 'package:campus_koethen/features/moodle/data/moodle_audio_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'audio player sends only bounded bytes and stops its own session',
    () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('test/audio');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      final player = MoodleAudioPlayer(channel: channel, sessionId: 'demo');
      await player.play(Uint8List.fromList([1, 2, 3]));
      await player.pause();
      await player.stop();
      expect(calls.map((call) => call.method), ['play', 'pause', 'stop']);
      expect(
        (calls.first.arguments as Map)['bytes'],
        Uint8List.fromList([1, 2, 3]),
      );
      expect((calls.last.arguments as Map)['id'], 'demo');
      expect(() => player.play(Uint8List(0)), throwsArgumentError);
      expect(calls, hasLength(3));
    },
  );
}
