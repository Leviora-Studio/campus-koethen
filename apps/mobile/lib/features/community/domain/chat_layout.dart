// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'talk_message.dart';

/// One row of an open chat: a day, the start of what is unread, or a
/// message with its place in a run of messages from the same sender.
@immutable
sealed class ChatItem {
  const ChatItem();
}

/// Opens a calendar day (local time).
final class ChatDayItem extends ChatItem {
  const ChatDayItem(this.day);

  final DateTime day;
}

/// Everything below arrived after the chat was last read.
final class ChatUnreadItem extends ChatItem {
  const ChatUnreadItem();
}

final class ChatMessageItem extends ChatItem {
  const ChatMessageItem(
    this.message, {
    required this.startsGroup,
    required this.endsGroup,
  });

  final TalkMessage message;

  /// First of a run from one sender: the bubble shows the name.
  final bool startsGroup;

  /// Last of the run: more room follows before the next sender.
  final bool endsGroup;
}

/// Messages closer than this belong to one run.
const Duration kChatGroupGap = Duration(minutes: 5);

/// Lays out [ascending] messages (oldest first) for display, oldest first.
///
/// A day row opens every local calendar day. Consecutive messages of one
/// sender within [kChatGroupGap] form a run; system messages stand alone.
/// With [lastReadId], an unread row goes before the first later message
/// someone else wrote.
List<ChatItem> layoutChat(List<TalkMessage> ascending, {int? lastReadId}) {
  final List<ChatItem> items = <ChatItem>[];
  final int? firstUnread = lastReadId == null
      ? null
      : ascending
            .where((TalkMessage m) => m.id > lastReadId && !m.isOwn)
            .map((TalkMessage m) => m.id)
            .firstOrNull;
  DateTime? day;
  for (int i = 0; i < ascending.length; i++) {
    final TalkMessage m = ascending[i];
    final DateTime local = m.timestamp.toLocal();
    final DateTime thisDay = DateTime(local.year, local.month, local.day);
    if (day != thisDay) {
      items.add(ChatDayItem(thisDay));
      day = thisDay;
    }
    if (m.id == firstUnread) items.add(const ChatUnreadItem());
    final TalkMessage? before = i > 0 ? ascending[i - 1] : null;
    final TalkMessage? after = i + 1 < ascending.length
        ? ascending[i + 1]
        : null;
    items.add(
      ChatMessageItem(
        m,
        startsGroup: before == null || !_joins(before, m, firstUnread),
        endsGroup: after == null || !_joins(m, after, firstUnread),
      ),
    );
  }
  return List<ChatItem>.unmodifiable(items);
}

bool _bubble(TalkMessage m) =>
    m.kind == TalkMessageKind.comment || m.kind == TalkMessageKind.deleted;

bool _joins(TalkMessage a, TalkMessage b, int? firstUnread) {
  if (!_bubble(a) || !_bubble(b) || a.actorId != b.actorId) return false;
  if (b.id == firstUnread) return false;
  final DateTime la = a.timestamp.toLocal();
  final DateTime lb = b.timestamp.toLocal();
  if (la.year != lb.year || la.month != lb.month || la.day != lb.day) {
    return false;
  }
  return lb.difference(la).abs() <= kChatGroupGap;
}

/// The suggestions Talk's own clients offer for "remind me later".
enum ChatReminderPreset { laterToday, tomorrow, thisWeekend, nextWeek }

@immutable
class ChatReminderOption {
  const ChatReminderOption(this.preset, this.at);

  final ChatReminderPreset preset;
  final DateTime at;
}

/// Later today at 18:00 (until 17:00), tomorrow at 8:00, Saturday at 8:00
/// (Monday to Thursday) and Monday at 8:00 — each only when it is not
/// already one of the earlier ones.
List<ChatReminderOption> chatReminderOptions(DateTime now) {
  DateTime at(int daysAhead, int hour) =>
      DateTime(now.year, now.month, now.day + daysAhead, hour);
  final List<ChatReminderOption> options = <ChatReminderOption>[
    if (now.hour < 17)
      ChatReminderOption(ChatReminderPreset.laterToday, at(0, 18)),
    ChatReminderOption(ChatReminderPreset.tomorrow, at(1, 8)),
  ];
  // DateTime.saturday is 6, monday 1.
  final int toSaturday = (DateTime.saturday - now.weekday) % 7;
  if (now.weekday < DateTime.friday && toSaturday > 1) {
    options.add(
      ChatReminderOption(ChatReminderPreset.thisWeekend, at(toSaturday, 8)),
    );
  }
  final int toMonday = (DateTime.monday - now.weekday) % 7;
  if (toMonday > 1) {
    options.add(
      ChatReminderOption(ChatReminderPreset.nextWeek, at(toMonday, 8)),
    );
  }
  return List<ChatReminderOption>.unmodifiable(options);
}

/// One emoji, as a reaction must be: a pictograph with its variation
/// selector, skin tone and joined parts, a flag or a keycap.
// The lint checks the pattern without `unicode: true`, where Unicode
// property escapes do not exist; the tests run it as Dart does.
final RegExp _singleEmoji = RegExp(
  // ignore: valid_regexps
  r'^(?:\p{Regional_Indicator}{2}'
  r'|[#*0-9]\uFE0F?\u20E3'
  r'|\p{Extended_Pictographic}(?:\uFE0F|\p{Emoji_Modifier})*'
  r'(?:\u200D\p{Extended_Pictographic}(?:\uFE0F|\p{Emoji_Modifier})*)*)$',
  unicode: true,
);

bool isSingleEmoji(String value) => _singleEmoji.hasMatch(value);
