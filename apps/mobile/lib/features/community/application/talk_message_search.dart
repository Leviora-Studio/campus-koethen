// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/chat_message_search.dart';
import '../domain/chat_timeline.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
import 'community_controllers.dart';
import 'community_providers.dart';
import 'talk_chat_memory.dart';

/// The messages of every chat prepared for searching, built on the first
/// search and kept for the Talk session, in memory only. A chat whose
/// messages change is prepared again on the next search.
class TalkSearchIndex {
  final Map<String, List<ChatSearchEntry>> _byToken =
      <String, List<ChatSearchEntry>>{};
  final Map<String, int> _versions = <String, int>{};

  /// The chat changed; it is read again for the next search.
  void invalidate(String token) {
    _versions[token] = (_versions[token] ?? 0) + 1;
    _byToken.remove(token);
  }

  /// The prepared messages of [tokens], reading those not prepared yet from
  /// memory or the encrypted cache — one chat at a time, so the screen
  /// stays responsive while a first search prepares a long history.
  Future<Map<String, List<ChatSearchEntry>>> entries(
    Iterable<String> tokens, {
    required Map<String, TalkChatMemo> memory,
    required TalkLocalStore store,
  }) async {
    final Map<String, List<ChatSearchEntry>> result =
        <String, List<ChatSearchEntry>>{};
    for (final String token in tokens) {
      List<ChatSearchEntry>? prepared = _byToken[token];
      if (prepared == null) {
        final int version = _versions[token] ?? 0;
        final List<TalkMessage> messages = withoutExpired(
          memory[token]?.messages ??
              await store.readMessages(token) ??
              const <TalkMessage>[],
          DateTime.now(),
        );
        prepared = chatSearchEntries(messages, now: DateTime.now());
        if ((_versions[token] ?? 0) == version) {
          _byToken[token] = prepared;
        }
        await Future<void>.delayed(Duration.zero);
      }
      result[token] = prepared;
    }
    return result;
  }
}

final Provider<TalkSearchIndex> talkSearchIndexProvider =
    Provider<TalkSearchIndex>((Ref ref) {
      ref.watch(talkSessionGenerationProvider);
      return TalkSearchIndex();
    });

/// The messages of all chats that contain the words of [query], newest
/// first — searched on the device only, in what it keeps of each chat.
final chatMessageSearchProvider = FutureProvider.autoDispose
    .family<List<ChatMessageHit>, String>((Ref ref, String query) async {
      ref.watch(talkSessionGenerationProvider);
      if (query.trim().length < 2) return const <ChatMessageHit>[];
      final List<TalkRoom> rooms =
          ref.watch(talkRoomsControllerProvider).value?.rooms ??
          const <TalkRoom>[];
      final Map<String, List<ChatSearchEntry>> byToken = await ref
          .read(talkSearchIndexProvider)
          .entries(
            rooms.map((TalkRoom r) => r.token),
            memory: ref.read(talkChatMemoryProvider),
            store: ref.read(talkLocalStoreProvider),
          );
      return searchChatMessages(byToken, query);
    });
