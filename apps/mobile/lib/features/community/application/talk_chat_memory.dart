// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

import '../domain/chat_timeline.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
import 'community_providers.dart';

/// What the device knows of one chat: its newest messages and how far
/// everyone has read, so the read ticks come with the messages.
@immutable
class TalkChatMemo {
  const TalkChatMemo({required this.messages, this.lastCommonRead});

  /// Ascending by id.
  final List<TalkMessage> messages;
  final int? lastCommonRead;
}

/// The chats of this session, by token — in memory only, so a chat opens in
/// its first frame. Gone with the Talk session; on disk they live only in
/// the encrypted cache.
final Provider<Map<String, TalkChatMemo>> talkChatMemoryProvider =
    Provider<Map<String, TalkChatMemo>>((Ref ref) {
      ref.watch(talkSessionGenerationProvider);
      return <String, TalkChatMemo>{};
    });

/// How many of the most recently active chats are kept ready.
const int kTalkChatsKeptReady = 12;

/// Gets the most recently active chats ready before they are opened: what
/// the encrypted cache holds goes into memory, and a chat with activity
/// newer than its newest known message is loaded from Talk — without
/// moving its read marker. One chat after the other, in the background.
///
/// Stops as soon as [ref]'s provider is gone: the chat list it serves was
/// left, and the next one starts over.
Future<void> keepTalkChatsReady(Ref ref, List<TalkRoom> rooms) async {
  if (!ref.mounted) return;
  final int generation = ref.read(talkSessionGenerationProvider);
  bool current() =>
      ref.mounted && ref.read(talkSessionGenerationProvider) == generation;
  final List<TalkRoom> recent =
      rooms.where((TalkRoom r) => r.lastActivity != null).toList()..sort(
        (TalkRoom a, TalkRoom b) => b.lastActivity!.compareTo(a.lastActivity!),
      );
  final TalkLocalStore store = ref.read(talkLocalStoreProvider);
  for (final TalkRoom room in recent.take(kTalkChatsKeptReady)) {
    if (!current()) return;
    final Map<String, TalkChatMemo> memory = ref.read(talkChatMemoryProvider);
    TalkChatMemo? known = memory[room.token];
    if (known == null) {
      final List<TalkMessage> cached = withoutExpired(
        await store.readMessages(room.token) ?? const <TalkMessage>[],
        DateTime.now(),
      );
      final int? read = await store.readCommonRead(room.token);
      if (!current()) return;
      if (cached.isNotEmpty) {
        // A chat opened meanwhile has put something newer there.
        known = memory.putIfAbsent(
          room.token,
          () => TalkChatMemo(messages: cached, lastCommonRead: read),
        );
      }
    }
    if (known != null && !_hasNews(room, known.messages)) continue;
    try {
      final TalkChatPage page = await ref
          .read(talkServiceProvider)
          .run((api, credential) => api.messages(credential, room.token));
      if (!current()) return;
      final TalkChatMemo? latest = memory[room.token];
      final List<TalkMessage> messages = withoutExpired(
        mergeChatMessages(latest?.messages ?? const <TalkMessage>[], page),
        DateTime.now(),
      );
      final int? read = page.lastCommonRead ?? latest?.lastCommonRead;
      memory[room.token] = TalkChatMemo(
        messages: messages,
        lastCommonRead: read,
      );
      await store.writeMessages(room.token, messages);
      if (read != null) await store.writeCommonRead(room.token, read);
    } catch (_) {
      // Getting ready is an optimisation; opening the chat loads it anyway.
    }
  }
}

/// Talk reports activity after the newest message the device has.
bool _hasNews(TalkRoom room, List<TalkMessage> messages) {
  final DateTime? activity = room.lastActivity;
  if (activity == null || messages.isEmpty) return messages.isEmpty;
  final DateTime newest = messages
      .map((TalkMessage m) => m.timestamp)
      .reduce((DateTime a, DateTime b) => a.isAfter(b) ? a : b);
  // Talk counts activity in whole seconds.
  return activity.isAfter(newest.add(const Duration(seconds: 1)));
}
