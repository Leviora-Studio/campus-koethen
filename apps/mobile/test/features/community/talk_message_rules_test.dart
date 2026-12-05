// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_message_rules.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 12, 5, 12);

  TalkMessage message({
    Duration age = Duration.zero,
    bool own = true,
    TalkMessageKind kind = TalkMessageKind.comment,
    TalkSharedFile? file,
  }) => TalkMessage(
    id: 1,
    actorId: 'demo-user',
    authorName: 'Demo',
    timestamp: now.subtract(age),
    text: 'Demo',
    kind: kind,
    isOwn: own,
    file: file,
  );

  const TalkCapabilities caps = TalkCapabilities(
    features: <String>{'edit-messages', 'delete-messages'},
  );

  group('edit', () {
    test('own messages until 5 minutes before Talk\'s 24 hours end', () {
      expect(
        canEditTalkMessage(
          message(age: const Duration(hours: 23, minutes: 54)),
          caps: caps,
          roomType: TalkRoomType.group,
          now: now,
        ),
        isTrue,
      );
      expect(
        canEditTalkMessage(
          message(age: const Duration(hours: 23, minutes: 56)),
          caps: caps,
          roomType: TalkRoomType.group,
          now: now,
        ),
        isFalse,
      );
    });

    test('note to self without limit when Talk offers it', () {
      final TalkMessage old = message(age: const Duration(days: 30));
      expect(
        canEditTalkMessage(
          old,
          caps: caps,
          roomType: TalkRoomType.noteToSelf,
          now: now,
        ),
        isFalse,
      );
      expect(
        canEditTalkMessage(
          old,
          caps: const TalkCapabilities(
            features: <String>{'edit-messages', 'edit-messages-note-to-self'},
          ),
          roomType: TalkRoomType.noteToSelf,
          now: now,
        ),
        isTrue,
      );
    });

    test('never other people, files, system messages or without feature', () {
      for (final TalkMessage m in <TalkMessage>[
        message(own: false),
        message(
          file: const TalkSharedFile(name: 'a.pdf', path: '/Talk/a.pdf'),
        ),
        message(kind: TalkMessageKind.system),
      ]) {
        expect(
          canEditTalkMessage(
            m,
            caps: caps,
            roomType: TalkRoomType.group,
            now: now,
          ),
          isFalse,
        );
      }
      expect(
        canEditTalkMessage(
          message(),
          caps: const TalkCapabilities(features: <String>{'chat-v2'}),
          roomType: TalkRoomType.group,
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('delete', () {
    test('own messages until 5 minutes before 6 hours, or always', () {
      expect(
        canDeleteTalkMessage(
          message(age: const Duration(hours: 5, minutes: 54)),
          caps: caps,
          now: now,
        ),
        isTrue,
      );
      expect(
        canDeleteTalkMessage(
          message(age: const Duration(hours: 5, minutes: 56)),
          caps: caps,
          now: now,
        ),
        isFalse,
      );
      expect(
        canDeleteTalkMessage(
          message(age: const Duration(days: 3)),
          caps: const TalkCapabilities(
            features: <String>{'delete-messages', 'delete-messages-unlimited'},
          ),
          now: now,
        ),
        isTrue,
      );
    });

    test('never other people or system messages', () {
      expect(
        canDeleteTalkMessage(message(own: false), caps: caps, now: now),
        isFalse,
      );
      expect(
        canDeleteTalkMessage(
          message(kind: TalkMessageKind.system),
          caps: caps,
          now: now,
        ),
        isFalse,
      );
    });
  });
}
