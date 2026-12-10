// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

import '../domain/chat_history_sync.dart';
import '../domain/chat_timeline.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
import 'community_providers.dart';
import 'talk_message_search.dart';

/// What the device knows of one chat: its messages and how far everyone
/// has read, so the read ticks come with the messages.
@immutable
class TalkChatMemo {
  const TalkChatMemo({
    required this.messages,
    this.lastCommonRead,
    this.complete = false,
  });

  /// Ascending by id.
  final List<TalkMessage> messages;
  final int? lastCommonRead;

  /// The messages reach back to the chat's first one.
  final bool complete;
}

/// The chats of this session, by token — in memory only, so a chat opens in
/// its first frame. Gone with the Talk session; on disk they live only in
/// the encrypted cache.
final Provider<Map<String, TalkChatMemo>> talkChatMemoryProvider =
    Provider<Map<String, TalkChatMemo>>((Ref ref) {
      ref.watch(talkSessionGenerationProvider);
      return <String, TalkChatMemo>{};
    });

/// Tokens of chats currently owned by an open [TalkChatController]. Background
/// sync skips them so it never races with the live chat controller.
final Provider<Set<String>> openTalkChatsProvider = Provider<Set<String>>((
  Ref ref,
) {
  ref.watch(talkSessionGenerationProvider);
  return <String>{};
});

/// How many of the most recently active chats are also kept in memory.
/// Every chat is kept up to date on the device; these open without even
/// reading the cache.
const int kTalkChatsKept = 12;

/// How many pages of older history one round loads, over all chats: the
/// history comes to the device bit by bit, without a burst of requests.
const int kTalkHistoryPagesPerRound = 10;

/// Loads a chat's history pages from Talk without moving its read marker.
ChatPageFetch talkPageFetch(Ref ref, String token) =>
    ({int? before, int limit = kChatFirstPageSize}) => ref
        .read(talkServiceProvider)
        .run(
          (api, credential) => api.messages(
            credential,
            token,
            lastKnownMessageId: before,
            limit: limit,
          ),
        );

/// Keeps every chat on the device, as a messenger does: each round brings
/// the chats with news up to date, then loads a few pages of older history,
/// until each chat is complete or holds as many messages as are kept.
/// Everything stays in the encrypted cache on the device; read markers are
/// not moved. One chat after the other, in the background.
///
/// Stops as soon as [ref]'s provider is gone: the chat list it serves was
/// left, and the next one starts over.
Future<void> keepTalkChatsReady(Ref ref, List<TalkRoom> rooms) async {
  if (!ref.mounted) return;
  final int generation = ref.read(talkSessionGenerationProvider);
  bool current() =>
      ref.mounted && ref.read(talkSessionGenerationProvider) == generation;
  final List<TalkRoom> recent = rooms.toList()
    ..sort((TalkRoom a, TalkRoom b) {
      final DateTime? x = a.lastActivity;
      final DateTime? y = b.lastActivity;
      if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
      return y.compareTo(x);
    });
  final TalkLocalStore store = ref.read(talkLocalStoreProvider);
  final Set<String> openChats = ref.read(openTalkChatsProvider);
  final List<(String, TalkChatMemo)> older = <(String, TalkChatMemo)>[];
  for (int i = 0; i < recent.length; i++) {
    if (!current()) return;
    final TalkRoom room = recent[i];
    final String token = room.token;
    if (openChats.contains(token)) continue;
    final Map<String, TalkChatMemo> memory = ref.read(talkChatMemoryProvider);
    final bool inMemory = i < kTalkChatsKept || memory.containsKey(token);
    TalkChatMemo? known = memory[token];
    if (known == null) {
      final List<TalkMessage> cached = withoutExpired(
        await store.readMessages(token) ?? const <TalkMessage>[],
        DateTime.now(),
      );
      final bool complete = await store.readHistoryComplete(token);
      final int? read = await store.readCommonRead(token);
      if (!current() || openChats.contains(token)) continue;
      known = TalkChatMemo(
        messages: cached,
        lastCommonRead: read,
        complete: complete,
      );
      // A chat opened meanwhile has put something newer there.
      if (inMemory && cached.isNotEmpty) {
        known = memory.putIfAbsent(token, () => known!);
      }
    }
    if (!_hasNews(room, known)) {
      older.add((token, known));
      continue;
    }
    try {
      final ChatHistory history = await syncChatHistory(
        talkPageFetch(ref, token),
        known: known.messages,
        knownComplete: known.complete,
        knownCommonRead: known.lastCommonRead,
      );
      if (!current()) return;
      if (openChats.contains(token)) continue;
      final TalkChatMemo kept = await _keep(ref, store, token, history, (
        inMemory: inMemory,
      ));
      older.add((token, kept));
    } catch (_) {
      // Getting ready is an optimisation; opening the chat loads it anyway.
    }
  }
  int pages = kTalkHistoryPagesPerRound;
  for (final (String token, TalkChatMemo known) in older) {
    if (pages <= 0 || !current()) return;
    if (openChats.contains(token) ||
        known.complete ||
        known.messages.isEmpty ||
        known.messages.length >= kTalkKeptMessagesPerChat) {
      continue;
    }
    final int remainingCapacity =
        kTalkKeptMessagesPerChat - known.messages.length;
    final int allowedPages = math.min(
      pages,
      (remainingCapacity / kChatHistoryPageSize).ceil(),
    );
    if (allowedPages <= 0) continue;
    int used = 0;
    final ChatPageFetch fetch = talkPageFetch(ref, token);
    try {
      final ChatHistory history = await loadOlderChatHistory(
        ({int? before, int limit = kChatHistoryPageSize}) {
          used++;
          return fetch(before: before, limit: limit);
        },
        known: known.messages,
        maxPages: allowedPages,
        knownCommonRead: known.lastCommonRead,
      );
      if (!current()) return;
      if (openChats.contains(token)) continue;
      await _keep(ref, store, token, history, (
        inMemory: ref.read(talkChatMemoryProvider).containsKey(token),
      ));
    } catch (_) {
      // Tried again in the next round.
    }
    pages -= used;
  }
}

/// Stores [history] for the chat and, where it is kept there, in memory.
/// What an open chat added meanwhile — newer messages — is joined in, so
/// the background never takes a message away from it.
Future<TalkChatMemo> _keep(
  Ref ref,
  TalkLocalStore store,
  String token,
  ChatHistory history,
  ({bool inMemory}) where,
) async {
  final Map<String, TalkChatMemo> memory = ref.read(talkChatMemoryProvider);
  final TalkChatMemo? latest = memory[token];
  final int newest = newestMessageId(history.messages) ?? 0;
  List<TalkMessage> messages = withoutExpired(
    mergeChatMessages(
      history.messages,
      TalkChatPage(
        messages: <TalkMessage>[
          for (final TalkMessage m in latest?.messages ?? const <TalkMessage>[])
            if (m.id > newest) m,
        ],
      ),
    ),
    DateTime.now(),
  );
  bool complete = history.complete;
  if (messages.length > kTalkKeptMessagesPerChat) {
    messages = messages.sublist(messages.length - kTalkKeptMessagesPerChat);
    complete = false;
  }
  final TalkChatMemo kept = TalkChatMemo(
    messages: messages,
    lastCommonRead: history.lastCommonRead ?? latest?.lastCommonRead,
    complete: complete,
  );
  if (where.inMemory) memory[token] = kept;
  await store.writeMessages(token, messages, historyComplete: kept.complete);
  if (kept.lastCommonRead case final int read) {
    await store.writeCommonRead(token, read);
  }
  ref.read(talkSearchIndexProvider).invalidate(token);
  return kept;
}

/// Talk reports a newer message id, unread messages, or activity after the
/// newest message the device has.
bool _hasNews(TalkRoom room, TalkChatMemo known) {
  final List<TalkMessage> messages = known.messages;
  // An empty chat Talk has answered for is asked again when it is opened,
  // unless Talk now reports unread or a newest message id.
  if (messages.isEmpty) {
    return !known.complete ||
        room.unreadMessages > 0 ||
        (room.lastMessageId != null && room.lastMessageId! > 0);
  }
  final int? newestId = newestMessageId(messages);
  if (room.lastMessageId != null &&
      newestId != null &&
      room.lastMessageId! > newestId) {
    return true;
  }
  if (room.unreadMessages > 0) return true;
  final DateTime? activity = room.lastActivity;
  if (activity == null) return false;
  final DateTime newest = messages
      .map((TalkMessage m) => m.timestamp)
      .reduce((DateTime a, DateTime b) => a.isAfter(b) ? a : b);
  // Talk counts activity in whole seconds.
  return activity.isAfter(newest.add(const Duration(seconds: 1)));
}
