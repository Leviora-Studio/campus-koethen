// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/community/application/chat_list_controller.dart';
import 'package:campus_koethen/features/community/domain/chat_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late InMemoryKeyValueStore store;

  ProviderContainer container() {
    final ProviderContainer c = ProviderContainer(
      overrides: [keyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() => store = InMemoryKeyValueStore());

  test('starts with the defaults', () {
    expect(container().read(chatListOptionsProvider), const ChatListOptions());
  });

  test('keeps sort, favourites and archive across starts', () async {
    final ProviderContainer first = container();
    await first
        .read(chatListOptionsProvider.notifier)
        .update(
          const ChatListOptions(
            sort: ChatSort.name,
            favoritesFirst: false,
            showArchived: true,
            unreadOnly: true,
          ),
        );
    expect(store.getString(PreferenceKeys.chatsSort), 'name');
    final ChatListOptions restored = container().read(chatListOptionsProvider);
    expect(restored.sort, ChatSort.name);
    expect(restored.favoritesFirst, isFalse);
    expect(restored.showArchived, isTrue);
    // "Only unread" is a quick look, not a lasting setting.
    expect(restored.unreadOnly, isFalse);
  });

  test('resetting local preferences restores the defaults', () async {
    final ProviderContainer c = container();
    await c
        .read(chatListOptionsProvider.notifier)
        .update(const ChatListOptions(sort: ChatSort.name));
    await c.read(settingsProvider.notifier).resetLocalPreferences();
    expect(c.read(chatListOptionsProvider), const ChatListOptions());
  });

  test('tab and search start empty and are not stored', () {
    final ProviderContainer c = container();
    expect(c.read(chatListViewProvider), const ChatListView());
    c.read(chatListViewProvider.notifier).setKind(ChatKind.people);
    c.read(chatListViewProvider.notifier).setQuery('demo');
    expect(
      c.read(chatListViewProvider),
      const ChatListView(kind: ChatKind.people, query: 'demo'),
    );
    expect(container().read(chatListViewProvider), const ChatListView());
  });

  test('a narrowed list is one filtered by tab, search or unread', () {
    const ChatListOptions plain = ChatListOptions();
    expect(const ChatListView().isNarrowed(plain), isFalse);
    expect(const ChatListView(kind: ChatKind.groups).isNarrowed(plain), isTrue);
    expect(const ChatListView(query: '  ').isNarrowed(plain), isFalse);
    expect(const ChatListView(query: 'a').isNarrowed(plain), isTrue);
    expect(
      const ChatListView().isNarrowed(const ChatListOptions(unreadOnly: true)),
      isTrue,
    );
  });
}
