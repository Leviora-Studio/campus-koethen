// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/chat_timeline.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo data only.
TalkMessage _m(int id, [String text = 'Demo', bool edited = false]) =>
    TalkMessage(
      id: id,
      actorId: 'demo',
      authorName: 'Demo',
      timestamp: DateTime.utc(2026, 12, 1, 0, id),
      text: text,
      edited: edited,
    );

void main() {
  _clearedHistory();
  test('merges pages ascending by id without duplicates', () {
    final List<TalkMessage> result = mergeChatMessages(<TalkMessage>[
      _m(3),
      _m(1),
    ], TalkChatPage(messages: <TalkMessage>[_m(5), _m(3), _m(4)]));
    expect(result.map((TalkMessage m) => m.id), <int>[1, 3, 4, 5]);
  });

  test('applies updates to known messages and ignores unknown ones', () {
    final List<TalkMessage> result = mergeChatMessages(
      <TalkMessage>[_m(1), _m(2)],
      TalkChatPage(
        messages: const <TalkMessage>[],
        updates: <TalkMessage>[_m(2, 'Neu', true), _m(9, 'Fremd')],
      ),
    );
    expect(result.map((TalkMessage m) => m.text), <String>['Demo', 'Neu']);
    expect(result.last.edited, isTrue);
  });

  test('a newer copy of a message replaces the older one', () {
    final List<TalkMessage> result = mergeChatMessages(<TalkMessage>[
      _m(1, 'Alt'),
    ], TalkChatPage(messages: <TalkMessage>[_m(1, 'Neu')]));
    expect(result.single.text, 'Neu');
  });

  test('replaces one message in place', () {
    expect(
      replaceChatMessage(<TalkMessage>[_m(1), _m(2)], _m(2, 'X')).last.text,
      'X',
    );
    expect(replaceChatMessage(<TalkMessage>[_m(1)], _m(7)), hasLength(1));
  });

  test('newest and oldest ids', () {
    expect(newestMessageId(<TalkMessage>[_m(2), _m(8)]), 8);
    expect(oldestMessageId(<TalkMessage>[_m(2), _m(8)]), 2);
    expect(newestMessageId(const <TalkMessage>[]), isNull);
  });

  test('recent emojis: own reactions newest first, then the most used', () {
    TalkMessage reacted(int id, Map<String, int> all, Set<String> own) =>
        TalkMessage(
          id: id,
          actorId: 'demo',
          authorName: 'Demo',
          timestamp: DateTime.utc(2026, 12, 1, 0, id),
          text: 'Demo',
          reactions: all,
          ownReactions: own,
        );
    final List<String> recent = recentChatEmojis(<TalkMessage>[
      reacted(1, <String, int>{'👍': 1, '😂': 5}, <String>{'👍'}),
      reacted(2, <String, int>{'🎉': 1, '❤️': 2}, <String>{'🎉'}),
    ]);
    expect(recent, <String>['🎉', '👍', '😂', '❤️']);
  });
}

void _clearedHistory() {
  test('a history cleared in Talk takes the older messages along', () {
    final List<TalkMessage> result = mergeChatMessages(<TalkMessage>[
      _m(1),
      _m(2),
      _m(3),
    ], TalkChatPage(messages: <TalkMessage>[_m(4), _m(5)], clearedBefore: 4));
    expect(result.map((TalkMessage m) => m.id), <int>[4, 5]);
  });
}
