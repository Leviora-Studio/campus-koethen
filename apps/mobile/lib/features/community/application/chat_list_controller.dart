// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/prefs/key_value_store.dart';
import '../../../core/prefs/preference_keys.dart';
import '../../../core/prefs/settings_controller.dart';
import '../domain/chat_list.dart';

/// The filter button's choices. Order, favourites and archive are small
/// scalar settings and survive a restart; "only unread" is a quick look and
/// does not.
class ChatListOptionsController extends Notifier<ChatListOptions> {
  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  @override
  ChatListOptions build() {
    ref.watch(keyValueStoreProvider);
    ref.watch(preferencesResetGenerationProvider);
    return ChatListOptions(
      sort: ChatSort.fromStorage(_store.getString(PreferenceKeys.chatsSort)),
      favoritesFirst: _store.getInt(PreferenceKeys.chatsFavoritesFirst) != 0,
      showArchived: _store.getInt(PreferenceKeys.chatsShowArchived) == 1,
    );
  }

  Future<void> update(ChatListOptions options) async {
    state = options;
    await _store.setString(PreferenceKeys.chatsSort, options.sort.storageValue);
    await _store.setInt(
      PreferenceKeys.chatsFavoritesFirst,
      options.favoritesFirst ? 1 : 0,
    );
    await _store.setInt(
      PreferenceKeys.chatsShowArchived,
      options.showArchived ? 1 : 0,
    );
  }

  Future<void> reset() => update(const ChatListOptions());
}

final NotifierProvider<ChatListOptionsController, ChatListOptions>
chatListOptionsProvider =
    NotifierProvider<ChatListOptionsController, ChatListOptions>(
      ChatListOptionsController.new,
    );

/// Tab and search text of the chat list. Both are a momentary view and are
/// never stored.
@immutable
class ChatListView {
  const ChatListView({this.kind = ChatKind.all, this.query = ''});

  final ChatKind kind;
  final String query;

  /// Whether sections that end up without chats are hidden: they are only
  /// worth showing empty in the plain list, where one can fill them.
  bool isNarrowed(ChatListOptions options) =>
      kind != ChatKind.all || query.trim().isNotEmpty || options.unreadOnly;

  @override
  bool operator ==(Object other) =>
      other is ChatListView && other.kind == kind && other.query == query;

  @override
  int get hashCode => Object.hash(kind, query);
}

class ChatListViewController extends Notifier<ChatListView> {
  @override
  ChatListView build() => const ChatListView();

  void setKind(ChatKind kind) =>
      state = ChatListView(kind: kind, query: state.query);

  void setQuery(String query) =>
      state = ChatListView(kind: state.kind, query: query);
}

final NotifierProvider<ChatListViewController, ChatListView>
chatListViewProvider = NotifierProvider<ChatListViewController, ChatListView>(
  ChatListViewController.new,
);
