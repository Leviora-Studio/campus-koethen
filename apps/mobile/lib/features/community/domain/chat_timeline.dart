// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'talk_message.dart';

/// Merges a fetched [page] into the [current] messages of one chat.
///
/// The result is ascending by id and free of duplicates. A message in the
/// page replaces an older copy with the same id; [TalkChatPage.updates]
/// (edits, deletions, reactions of earlier messages) only touch messages
/// that are already known.
List<TalkMessage> mergeChatMessages(
  List<TalkMessage> current,
  TalkChatPage page,
) {
  final Map<int, TalkMessage> byId = <int, TalkMessage>{
    for (final TalkMessage m in current) m.id: m,
  };
  for (final TalkMessage m in page.messages) {
    byId[m.id] = m;
  }
  for (final TalkMessage m in page.updates) {
    if (byId.containsKey(m.id)) byId[m.id] = m;
  }
  final List<TalkMessage> result = byId.values.toList()
    ..sort((TalkMessage a, TalkMessage b) => a.id.compareTo(b.id));
  return List<TalkMessage>.unmodifiable(result);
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
