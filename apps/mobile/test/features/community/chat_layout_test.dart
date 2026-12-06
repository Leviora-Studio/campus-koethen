// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/chat_layout.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_test/flutter_test.dart';

TalkMessage msg(
  int id,
  String actor,
  DateTime at, {
  TalkMessageKind kind = TalkMessageKind.comment,
  bool own = false,
}) => TalkMessage(
  id: id,
  actorId: actor,
  authorName: 'Demo $actor',
  timestamp: at,
  text: 'Demo $id',
  kind: kind,
  isOwn: own,
);

void main() {
  final DateTime day1 = DateTime(2026, 12, 4, 10);
  final DateTime day2 = DateTime(2026, 12, 5, 9);

  List<String> shape(List<ChatItem> items) => <String>[
    for (final ChatItem item in items)
      switch (item) {
        ChatDayItem(:final DateTime day) => 'day ${day.day}',
        ChatUnreadItem() => 'unread',
        ChatMessageItem(
          :final TalkMessage message,
          :final bool startsGroup,
          :final bool endsGroup,
        ) =>
          '${message.id} ${startsGroup ? 'S' : '-'}${endsGroup ? 'E' : '-'}',
      },
  ];

  test('a day separator opens every calendar day', () {
    final List<ChatItem> items = layoutChat(<TalkMessage>[
      msg(1, 'a', day1),
      msg(2, 'a', day2),
    ]);
    expect(shape(items), <String>['day 4', '1 SE', 'day 5', '2 SE']);
  });

  test('messages of one sender close together form a group', () {
    final List<ChatItem> items = layoutChat(<TalkMessage>[
      msg(1, 'a', day1),
      msg(2, 'a', day1.add(const Duration(minutes: 1))),
      msg(3, 'a', day1.add(const Duration(minutes: 3))),
      msg(4, 'b', day1.add(const Duration(minutes: 4))),
      // More than five minutes later starts anew.
      msg(5, 'b', day1.add(const Duration(minutes: 10))),
    ]);
    expect(shape(items), <String>[
      'day 4',
      '1 S-',
      '2 --',
      '3 -E',
      '4 SE',
      '5 SE',
    ]);
  });

  test('system messages stand alone and break a group', () {
    final List<ChatItem> items = layoutChat(<TalkMessage>[
      msg(1, 'a', day1),
      msg(2, 'a', day1, kind: TalkMessageKind.system),
      msg(3, 'a', day1),
    ]);
    expect(shape(items), <String>['day 4', '1 SE', '2 SE', '3 SE']);
  });

  test('the unread divider sits before the first unread message', () {
    final List<ChatItem> items = layoutChat(<TalkMessage>[
      msg(1, 'a', day1),
      msg(2, 'a', day1),
      msg(3, 'a', day1),
    ], lastReadId: 1);
    expect(shape(items), <String>['day 4', '1 SE', 'unread', '2 S-', '3 -E']);
  });

  test('own messages are never unread; nothing unread, no divider', () {
    expect(
      shape(
        layoutChat(<TalkMessage>[
          msg(1, 'a', day1),
          msg(2, 'me', day1, own: true),
        ], lastReadId: 1),
      ),
      <String>['day 4', '1 SE', '2 SE'],
    );
    expect(
      shape(layoutChat(<TalkMessage>[msg(1, 'a', day1)], lastReadId: 1)),
      <String>['day 4', '1 SE'],
    );
  });

  group('reminder times', () {
    List<String> labels(DateTime now) => <String>[
      for (final ChatReminderOption o in chatReminderOptions(now))
        '${o.preset.name} ${o.at.weekday} ${o.at.hour}:${o.at.minute}',
    ];

    test('on a Wednesday morning: today, tomorrow, weekend, next week', () {
      // 2 Dec 2026 is a Wednesday.
      expect(labels(DateTime(2026, 12, 2, 9)), <String>[
        'laterToday 3 18:0',
        'tomorrow 4 8:0',
        'thisWeekend 6 8:0',
        'nextWeek 1 8:0',
      ]);
    });

    test('late in the day there is no "later today"', () {
      expect(
        labels(DateTime(2026, 12, 2, 17, 30)).first,
        startsWith('tomorrow'),
      );
    });

    test('on Friday the weekend is tomorrow; on Sunday so is Monday', () {
      expect(labels(DateTime(2026, 12, 4, 20)), <String>[
        'tomorrow 6 8:0',
        'nextWeek 1 8:0',
      ]);
      expect(labels(DateTime(2026, 12, 6, 20)), <String>['tomorrow 1 8:0']);
    });

    test('times are in the future and dates are real calendar days', () {
      final DateTime now = DateTime(2026, 12, 31, 9);
      for (final ChatReminderOption o in chatReminderOptions(now)) {
        expect(o.at.isAfter(now), isTrue);
      }
      expect(chatReminderOptions(now)[1].at, DateTime(2027, 1, 1, 8));
    });
  });

  group('a reaction', () {
    test('is exactly one emoji', () {
      for (final String ok in <String>[
        '👍',
        '❤️',
        '🇩🇪',
        '👩‍💻',
        '👍🏽',
        '1️⃣',
      ]) {
        expect(isSingleEmoji(ok), isTrue, reason: ok);
      }
      for (final String bad in <String>['', 'a', '👍👍', 'ok', ' 👍', '1']) {
        expect(isSingleEmoji(bad), isFalse, reason: bad);
      }
    });
  });
}
