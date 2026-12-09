// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'talk_message.dart';

/// Merges a fetched [page] into the [current] messages of one chat.
///
/// The result is ascending by id and free of duplicates. A message in the
/// page replaces an older copy with the same id; [TalkChatPage.updates]
/// (edits, deletions, reactions of earlier messages) only touch messages
/// that are already known. A history cleared in Talk
/// ([TalkChatPage.clearedBefore]) takes every older message with it.
List<TalkMessage> mergeChatMessages(
  List<TalkMessage> current,
  TalkChatPage page,
) {
  final int cleared = page.clearedBefore ?? 0;
  final Map<int, TalkMessage> byId = <int, TalkMessage>{
    for (final TalkMessage m in current)
      if (m.id >= cleared) m.id: m,
  };
  for (final TalkMessage m in page.messages) {
    if (m.id >= cleared) byId[m.id] = m;
  }
  for (final TalkMessage m in page.updates) {
    if (byId.containsKey(m.id)) byId[m.id] = m;
  }
  final List<TalkMessage> result = byId.values.toList()
    ..sort((TalkMessage a, TalkMessage b) => a.id.compareTo(b.id));
  return List<TalkMessage>.unmodifiable(result);
}

/// [messages] without those whose expiration, set in Talk for disappearing
/// messages, has passed at [now]. Talk deletes them on its side; the device
/// must neither show nor keep them.
List<TalkMessage> withoutExpired(List<TalkMessage> messages, DateTime now) {
  bool live(TalkMessage m) => m.expiresAt?.isAfter(now) ?? true;
  if (messages.every(live)) return messages;
  return List<TalkMessage>.unmodifiable(messages.where(live));
}

/// Replaces the message with [message]'s id; unknown ids leave the list.
List<TalkMessage> replaceChatMessage(
  List<TalkMessage> current,
  TalkMessage message,
) => List<TalkMessage>.unmodifiable(<TalkMessage>[
  for (final TalkMessage m in current) m.id == message.id ? message : m,
]);

int? newestMessageId(List<TalkMessage> messages) => messages.isEmpty
    ? null
    : messages
          .map((TalkMessage m) => m.id)
          .reduce((int a, int b) => a > b ? a : b);

int? oldestMessageId(List<TalkMessage> messages) => messages.isEmpty
    ? null
    : messages
          .map((TalkMessage m) => m.id)
          .reduce((int a, int b) => a < b ? a : b);

/// The emojis used last in a chat, for the picker's first tab: this
/// account's own reactions, newest message first, then everyone else's by
/// how often they were used. At most [limit].
List<String> recentChatEmojis(List<TalkMessage> messages, {int limit = 24}) {
  final List<String> recent = <String>[];
  final List<TalkMessage> newestFirst = messages.toList()
    ..sort((TalkMessage a, TalkMessage b) => b.id.compareTo(a.id));
  for (final TalkMessage m in newestFirst) {
    for (final String emoji in m.ownReactions) {
      if (!recent.contains(emoji)) recent.add(emoji);
    }
  }
  final Map<String, int> used = <String, int>{};
  for (final TalkMessage m in messages) {
    for (final MapEntry<String, int> r in m.reactions.entries) {
      used[r.key] = (used[r.key] ?? 0) + r.value;
    }
  }
  final List<String> others =
      used.keys.where((String e) => !recent.contains(e)).toList()
        ..sort((String a, String b) => used[b]!.compareTo(used[a]!));
  return <String>[...recent, ...others].take(limit).toList(growable: false);
}
