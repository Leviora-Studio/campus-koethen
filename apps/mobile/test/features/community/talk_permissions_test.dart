// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/talk_permissions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('community default permissions', () {
    test('chat, reactions, joining and microphone only', () {
      // Custom 1 + join call 4 + audio 16 + chat 128 + reactions 256. No
      // starting calls, lobby bypass, camera or screen sharing.
      expect(TalkPermissions.communityDefault(reactPermission: true), 405);
    });

    test('without the separate reaction bit the chat bit covers it', () {
      expect(TalkPermissions.communityDefault(reactPermission: false), 149);
    });

    test('never grants call start, lobby bypass, camera or screen', () {
      final int p = TalkPermissions.communityDefault(reactPermission: true);
      for (final int bit in <int>[
        TalkPermissions.startCall,
        TalkPermissions.ignoreLobby,
        TalkPermissions.publishVideo,
        TalkPermissions.publishScreen,
      ]) {
        expect(p & bit, 0);
      }
    });
  });
}
