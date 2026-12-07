// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/app/app_modules.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/start/application/start_layout_controller.dart';
import 'package:campus_koethen/features/start/domain/start_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

ProviderContainer _container(KeyValueStore store) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[keyValueStoreProvider.overrideWithValue(store)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('the layout', () {
    test('starts with all four blocks and a set of shortcuts', () {
      expect(StartLayout.defaults.blocks, <StartBlock>[
        StartBlock.shortcuts,
        StartBlock.today,
        StartBlock.canteenToday,
        StartBlock.unreadTodos,
      ]);
      expect(StartLayout.defaults.hiddenBlocks, isEmpty);
      expect(StartLayout.defaults.shortcuts, isNotEmpty);
      expect(StartLayout.defaults.shortcuts, isNot(contains(AppModule.start)));
      expect(
        StartLayout.fromStorage(blocks: null, shortcuts: null),
        StartLayout.defaults,
      );
    });

    test('repairs stored input instead of failing on it', () {
      final StartLayout layout = StartLayout.fromStorage(
        blocks: <String>['today', 'nope', 'today', 'shortcuts'],
        shortcuts: <String>['start', 'grades', 'grades', 'gone', 'mail'],
      );
      expect(layout.blocks, <StartBlock>[
        StartBlock.today,
        StartBlock.shortcuts,
      ]);
      expect(layout.hiddenBlocks, <StartBlock>[
        StartBlock.canteenToday,
        StartBlock.unreadTodos,
      ]);
      expect(layout.shortcuts, <AppModule>[AppModule.grades, AppModule.mail]);
    });

    test('keeps no more shortcuts than fit', () {
      final StartLayout layout = StartLayout.fromStorage(
        blocks: null,
        shortcuts: AppModule.values
            .map((AppModule m) => m.storageValue)
            .toList(),
      );
      expect(layout.shortcuts, hasLength(StartLayout.maxShortcuts));
    });

    test('counts mail, chats and tasks unless told otherwise', () {
      expect(StartLayout.defaults.counts, <StartCount>[
        StartCount.mail,
        StartCount.chats,
        StartCount.todos,
      ]);
      final StartLayout layout = StartLayout.fromStorage(
        blocks: null,
        shortcuts: null,
        counts: <String>['todos', 'nope', 'todos', 'mail'],
      );
      // Always in their fixed order, whatever the storage says.
      expect(layout.counts, <StartCount>[StartCount.mail, StartCount.todos]);
      expect(
        StartLayout.fromStorage(
          blocks: null,
          shortcuts: null,
          counts: const <String>[],
        ).counts,
        isEmpty,
      );
    });

    test('an empty stored list is a choice, not a gap', () {
      final StartLayout layout = StartLayout.fromStorage(
        blocks: const <String>[],
        shortcuts: const <String>[],
      );
      expect(layout.blocks, isEmpty);
      expect(layout.shortcuts, isEmpty);
    });
  });

  group('the controller', () {
    test('hides, shows and moves blocks and keeps them', () async {
      final InMemoryKeyValueStore store = InMemoryKeyValueStore();
      final ProviderContainer container = _container(store);
      final StartLayoutController controller = container.read(
        startLayoutProvider.notifier,
      );

      await controller.setBlockShown(StartBlock.canteenToday, false);
      await controller.moveBlock(StartBlock.unreadTodos, -2);
      await controller.setBlockShown(StartBlock.canteenToday, true);

      const List<StartBlock> expected = <StartBlock>[
        StartBlock.unreadTodos,
        StartBlock.shortcuts,
        StartBlock.today,
        StartBlock.canteenToday,
      ];
      expect(container.read(startLayoutProvider).blocks, expected);
      expect(_container(store).read(startLayoutProvider).blocks, expected);
    });

    test('adds and removes shortcuts within the limit', () async {
      final InMemoryKeyValueStore store = InMemoryKeyValueStore();
      final ProviderContainer container = _container(store);
      final StartLayoutController controller = container.read(
        startLayoutProvider.notifier,
      );
      final AppModule first = StartLayout.defaults.shortcuts.first;

      await controller.setShortcut(first, false);
      await controller.setShortcut(AppModule.library, true);

      final List<AppModule> shortcuts = container
          .read(startLayoutProvider)
          .shortcuts;
      expect(shortcuts, isNot(contains(first)));
      expect(shortcuts.last, AppModule.library);
      expect(
        store.getStringList(PreferenceKeys.startShortcuts),
        shortcuts.map((AppModule m) => m.storageValue).toList(),
      );
    });

    test('moves a shortcut to another place and keeps it', () async {
      final InMemoryKeyValueStore store = InMemoryKeyValueStore();
      final ProviderContainer container = _container(store);
      final StartLayoutController controller = container.read(
        startLayoutProvider.notifier,
      );
      final List<AppModule> before = StartLayout.defaults.shortcuts;
      final AppModule last = before.last;

      await controller.moveShortcut(last, 0);
      // Out of range lands at the end, an unknown module changes nothing.
      await controller.moveShortcut(before.first, 99);
      await controller.moveShortcut(AppModule.start, 0);

      final List<AppModule> expected = <AppModule>[
        last,
        ...before.sublist(1, before.length - 1),
        before.first,
      ];
      expect(container.read(startLayoutProvider).shortcuts, expected);
      expect(_container(store).read(startLayoutProvider).shortcuts, expected);
    });

    test('turns single counts off and on and keeps them', () async {
      final InMemoryKeyValueStore store = InMemoryKeyValueStore();
      final ProviderContainer container = _container(store);
      final StartLayoutController controller = container.read(
        startLayoutProvider.notifier,
      );

      await controller.setCountShown(StartCount.chats, false);
      await controller.setCountShown(StartCount.mail, false);
      await controller.setCountShown(StartCount.mail, true);

      const List<StartCount> expected = <StartCount>[
        StartCount.mail,
        StartCount.todos,
      ];
      expect(container.read(startLayoutProvider).counts, expected);
      expect(_container(store).read(startLayoutProvider).counts, expected);
    });

    test('a reset of the preferences restores the default layout', () async {
      final InMemoryKeyValueStore store = InMemoryKeyValueStore();
      final ProviderContainer container = _container(store);
      await container
          .read(startLayoutProvider.notifier)
          .setBlockShown(StartBlock.today, false);
      await container
          .read(startLayoutProvider.notifier)
          .setCountShown(StartCount.todos, false);

      await container.read(settingsProvider.notifier).resetLocalPreferences();

      expect(container.read(startLayoutProvider), StartLayout.defaults);
      expect(store.getStringList(PreferenceKeys.startBlocks), isNull);
      expect(store.getStringList(PreferenceKeys.startCounts), isNull);
    });
  });
}
