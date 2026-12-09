// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer
//
// Synthetic Talk answers with values at the edge of what the server may send.

import 'package:campus_koethen/features/community/data/talk_parsers.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:flutter_test/flutter_test.dart';

bool _hasUnpairedSurrogate(String text) => RegExp(
  r'[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
).hasMatch(text);

/// Past the largest instant a `DateTime` can hold.
const int _absurdSeconds = 9000000000000000;

Map<String, Object?> _room({Object? lastActivity, String? lastMessage}) =>
    <String, Object?>{
      'token': 'demoraum1',
      'type': 2,
      'displayName': 'Demo-Gruppe',
      'lastActivity': ?lastActivity,
      if (lastMessage != null)
        'lastMessage': <String, Object?>{'message': lastMessage},
    };

Map<String, Object?> _message({required int id, required int timestamp}) =>
    <String, Object?>{
      'id': id,
      'timestamp': timestamp,
      'message': 'Demo',
      'actorType': 'users',
      'actorId': 'demo',
      'messageType': 'comment',
    };

void main() {
  test('a room preview never ends on half an emoji', () {
    // 199 letters, then an emoji whose two code units straddle the cut.
    final TalkRoom room = parseRoom(
      _room(lastMessage: '${'a' * 199}😀 und weiter'),
      selfUserId: 'me',
    );

    expect(room.lastMessagePreview, isNotNull);
    expect(_hasUnpairedSurrogate(room.lastMessagePreview!), isFalse);
    expect(room.lastMessagePreview, endsWith('…'));
  });

  test('a room with an absurd last activity still loads', () {
    final TalkRoom room = parseRoom(
      _room(lastActivity: _absurdSeconds),
      selfUserId: 'me',
    );

    expect(room.lastActivity, isNull);
  });

  test('one message with an absurd time does not take the chat with it', () {
    final ParsedChat chat = parseChat(<Object?>[
      _message(id: 1, timestamp: 1704067200),
      _message(id: 2, timestamp: _absurdSeconds),
      <String, Object?>{
        ..._message(id: 3, timestamp: 1704067260),
        'lastEditTimestamp': _absurdSeconds,
      },
    ], selfUserId: 'me');

    expect(chat.messages.map((TalkMessage m) => m.id), <int>[1, 3]);
    expect(chat.messages.last.editedAt, isNull);
  });

  test('a status that clears at an absurd time has no clear time', () {
    final TalkUserStatus status = parseUserStatus(<String, Object?>{
      'status': 'online',
      'clearAt': _absurdSeconds,
    });

    expect(status.clearAt, isNull);
  });
}
