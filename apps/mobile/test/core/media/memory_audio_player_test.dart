// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/media/memory_audio_player.dart';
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
      final player = MemoryAudioPlayer(channel: channel, sessionId: 'demo');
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

  test('reports the end of its own session only', () async {
    const channel = MethodChannel('test/audio-end');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);
    final mine = MemoryAudioPlayer(channel: channel, sessionId: 'mine');
    final ends = <String>[];
    final sub = mine.finished.listen((_) => ends.add('mine'));
    Future<void> nativeSays(String id) => TestDefaultBinaryMessengerBinding
        .instance
        .defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('finished', <String, Object>{'id': id}),
          ),
          (_) {},
        );
    await nativeSays('other');
    await nativeSays('mine');
    await Future<void>.delayed(Duration.zero);
    expect(ends, <String>['mine']);
    await sub.cancel();
  });
}
