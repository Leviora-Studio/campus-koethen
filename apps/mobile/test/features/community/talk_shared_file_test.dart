// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TalkSharedFile file(String name, [String? type]) =>
      TalkSharedFile(name: name, path: '/Talk/$name', mediaType: type);

  test('audio by type, or by extension when the type is missing', () {
    expect(file('a.m4a', 'audio/mp4').isAudio, isTrue);
    expect(file('a.bin', 'audio/mpeg').isAudio, isTrue);
    expect(file('AUD_20261205_221914.M4A').isAudio, isTrue);
    expect(file('a.mp3').isAudio, isTrue);
    expect(file('a.wav').isAudio, isTrue);
    expect(file('a.ogg', 'audio/ogg').isAudio, isTrue);
  });

  test('a voice message is audio whatever its name', () {
    expect(
      const TalkSharedFile(
        name: 'x',
        path: '/Talk/x',
        isVoiceMessage: true,
      ).isAudio,
      isTrue,
    );
  });

  test('video, pictures and documents are not', () {
    expect(file('a.mp4', 'video/mp4').isAudio, isFalse);
    expect(file('a.m4a', 'video/mp4').isAudio, isFalse);
    expect(file('a.png', 'image/png').isAudio, isFalse);
    expect(file('a.pdf').isAudio, isFalse);
    expect(file('m4a').isAudio, isFalse);
  });
}
