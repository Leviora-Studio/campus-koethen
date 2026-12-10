// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/notifications/application/notification_settings_controller.dart';
import 'package:campus_koethen/features/notifications/domain/notification_category.dart';
import 'package:campus_koethen/features/notifications/domain/notification_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

ProviderContainer containerWith(KeyValueStore store) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[keyValueStoreProvider.overrideWithValue(store)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('a fresh installation is opted out and shows no prompt', () {
    final NotificationPreferences preferences = containerWith(
      InMemoryKeyValueStore(),
    ).read(notificationSettingsProvider);

    expect(preferences.optedIn, isFalse);
    expect(preferences.prePromptDeclined, isFalse);
    expect(preferences.dailySummaryMinutes, 8 * 60);
  });

  test('the chosen overview time survives a restart', () async {
    final KeyValueStore store = InMemoryKeyValueStore();
    await containerWith(store)
        .read(notificationSettingsProvider.notifier)
        .setDailySummaryMinutes(6 * 60 + 45);

    expect(
      containerWith(store)
          .read(notificationSettingsProvider)
          .dailySummaryMinutes,
      6 * 60 + 45,
    );
  });

  test(
    'the default and one per-event reminder rule survive a restart',
    () async {
      final KeyValueStore store = InMemoryKeyValueStore();
      final NotificationSettingsController controller = containerWith(store)
          .read(notificationSettingsProvider.notifier);
      await controller.setEventReminderMinutes(6 * 60);
      await controller.setEventReminderOverride('publicCalendar:fsr:1', -1);

      final NotificationPreferences restarted = containerWith(store)
          .read(notificationSettingsProvider);
      expect(restarted.eventReminderMinutes, 6 * 60);
      expect(restarted.eventReminderOverrides, <String, int>{
        'publicCalendar:fsr:1': -1,
      });
    },
  );

  test('corrupted event rules are rejected closed', () {
    final KeyValueStore store = InMemoryKeyValueStore(<String, Object>{
      PreferenceKeys.notificationEventReminderMinutes: 17,
      PreferenceKeys.notificationEventReminderOverrides: <String>[
        'valid=17',
        '=60',
        'bad=id=60',
        'publicCalendar:ok=60',
      ],
    });
    final NotificationPreferences preferences = containerWith(store)
        .read(notificationSettingsProvider);
    expect(preferences.eventReminderMinutes, 24 * 60);
    expect(preferences.eventReminderOverrides, <String, int>{
      'publicCalendar:ok': 60,
    });
  });

  test(
    'rapid setEventReminderOverride writes serialize in call order (F9)',
    () async {
      final Completer<void> firstGate = Completer<void>();
      final _SlowFirstStringListStore store = _SlowFirstStringListStore(
        firstGate,
      );
      final ProviderContainer container = containerWith(store);
      final NotificationSettingsController controller = container.read(
        notificationSettingsProvider.notifier,
      );

      final Future<void> first = controller.setEventReminderOverride(
        'calendar:ev-1',
        -1,
      );
      final Future<void> second = controller.setEventReminderOverride(
        'calendar:ev-1',
        60,
      );
      await Future<void>.delayed(Duration.zero);
      firstGate.complete();
      await Future.wait<void>(<Future<void>>[first, second]);

      expect(
        store.getStringList(PreferenceKeys.notificationEventReminderOverrides),
        <String>['calendar:ev-1=60'],
      );
    },
  );

  test('event rules stay bounded and evict the oldest override', () async {
    final KeyValueStore store = InMemoryKeyValueStore();
    final NotificationSettingsController controller = containerWith(store)
        .read(notificationSettingsProvider.notifier);
    for (int index = 0; index < 200; index++) {
      await controller.setEventReminderOverride('event-$index', 60);
    }

    await controller.setEventReminderOverride('new-event', 360);

    final NotificationPreferences preferences = containerWith(store)
        .read(notificationSettingsProvider);
    expect(preferences.eventReminderOverrides, hasLength(200));
    expect(preferences.eventReminderOverrides, isNot(contains('event-0')));
    expect(preferences.eventReminderOverrides['new-event'], 360);
  });

  test('an invalid stored overview time falls back to 08:00', () {
    final KeyValueStore store = InMemoryKeyValueStore(<String, Object>{
      PreferenceKeys.notificationsDailySummaryMinutes: 24 * 60,
    });
    expect(
      containerWith(store)
          .read(notificationSettingsProvider)
          .dailySummaryMinutes,
      8 * 60,
    );
  });

  test('every category is on after the opt-in (P2)', () async {
    final ProviderContainer container = containerWith(InMemoryKeyValueStore());
    await container
        .read(notificationSettingsProvider.notifier)
        .setOptedIn(true);

    final NotificationPreferences preferences = container.read(
      notificationSettingsProvider,
    );
    expect(preferences.optedIn, isTrue);
    // N7 `talk.message` is the deliberate exception (ADR-0001, addendum of
    // 05.12.2026): it stays off until switched on, so readers of the
    // official Talk app do not get every hint twice.
    expect(preferences.enabledCategories, <NotificationCategory>{
      for (final NotificationCategory c in NotificationCategory.values)
        if (!c.isOffByDefault) c,
    });
    expect(
      preferences.isCategoryEnabled(NotificationCategory.talkMessage),
      isFalse,
    );
  });

  test('group chat notifications stay off until switched on', () async {
    final KeyValueStore store = InMemoryKeyValueStore();
    final ProviderContainer first = containerWith(store);
    await first.read(notificationSettingsProvider.notifier).setOptedIn(true);
    await first
        .read(notificationSettingsProvider.notifier)
        .setCategoryEnabled(NotificationCategory.talkMessage, true);
    final NotificationPreferences afterRestart = containerWith(store)
        .read(notificationSettingsProvider);
    expect(
      afterRestart.isCategoryEnabled(NotificationCategory.talkMessage),
      isTrue,
    );
    // Switching another category off must not switch N7 off again, and
    // N7 never lands in the off-set.
    await containerWith(store)
        .read(notificationSettingsProvider.notifier)
        .setCategoryEnabled(NotificationCategory.canteenFavourite, false);
    final NotificationPreferences later = containerWith(store)
        .read(notificationSettingsProvider);
    expect(later.isCategoryEnabled(NotificationCategory.talkMessage), isTrue);
    expect(
      store.getStringList(PreferenceKeys.notificationCategoriesDisabled),
      isNot(contains(NotificationCategory.talkMessage.storageValue)),
    );
    await containerWith(store)
        .read(notificationSettingsProvider.notifier)
        .setCategoryEnabled(NotificationCategory.talkMessage, false);
    expect(
      containerWith(store)
          .read(notificationSettingsProvider)
          .isCategoryEnabled(NotificationCategory.talkMessage),
      isFalse,
    );
  });

  test('the opt-in and the category switches survive a restart', () async {
    final KeyValueStore store = InMemoryKeyValueStore();
    final ProviderContainer first = containerWith(store);
    await first.read(notificationSettingsProvider.notifier).setOptedIn(true);
    await first
        .read(notificationSettingsProvider.notifier)
        .setCategoryEnabled(NotificationCategory.canteenFavourite, false);

    // A second container over the same store is what a cold start looks like.
    final NotificationPreferences afterRestart = containerWith(store)
        .read(notificationSettingsProvider);

    expect(afterRestart.optedIn, isTrue);
    expect(
      afterRestart.isCategoryEnabled(NotificationCategory.canteenFavourite),
      isFalse,
    );
    expect(
      afterRestart.isCategoryEnabled(NotificationCategory.dailySummary),
      isTrue,
    );
  });

  test(
    'switching a category back on removes it from the stored off-set',
    () async {
      final KeyValueStore store = InMemoryKeyValueStore();
      final ProviderContainer container = containerWith(store);
      final NotificationSettingsController controller = container.read(
        notificationSettingsProvider.notifier,
      );

      await controller.setCategoryEnabled(
        NotificationCategory.dailySummary,
        false,
      );
      await controller.setCategoryEnabled(
        NotificationCategory.dailySummary,
        true,
      );

      expect(
        store.getStringList(PreferenceKeys.notificationCategoriesDisabled),
        isEmpty,
      );
    },
  );

  test('a stored value from a category that no longer exists is ignored', () {
    final KeyValueStore store = InMemoryKeyValueStore(<String, Object>{
      PreferenceKeys.notificationCategoriesDisabled: <String>[
        'timetable',
        'summary',
      ],
    });

    final NotificationPreferences preferences = containerWith(store)
        .read(notificationSettingsProvider);

    expect(preferences.disabledCategories, <NotificationCategory>{
      NotificationCategory.dailySummary,
      // Off by default, independent of the stored off-set.
      NotificationCategory.talkMessage,
    });
  });

  test('a corrupted preference degrades to the default, it never throws', () {
    final KeyValueStore store = InMemoryKeyValueStore(<String, Object>{
      PreferenceKeys.notificationsOptedIn: 'not an int',
      PreferenceKeys.notificationCategoriesDisabled: 42,
    });

    final NotificationPreferences preferences = containerWith(store)
        .read(notificationSettingsProvider);

    expect(preferences.optedIn, isFalse);
    expect(preferences.disabledCategories, <NotificationCategory>{
      NotificationCategory.talkMessage,
    });
  });

  test('declining the pre-permission sheet is remembered', () async {
    final KeyValueStore store = InMemoryKeyValueStore();
    await containerWith(store)
        .read(notificationSettingsProvider.notifier)
        .markPrePromptDeclined();

    expect(
      containerWith(store).read(notificationSettingsProvider).prePromptDeclined,
      isTrue,
    );
  });
}

class _SlowFirstStringListStore extends InMemoryKeyValueStore {
  _SlowFirstStringListStore(this._firstGate);

  final Completer<void> _firstGate;
  int _writes = 0;

  @override
  Future<void> setStringList(String key, List<String> value) async {
    final int current = ++_writes;
    if (current == 1) await _firstGate.future;
    await super.setStringList(key, value);
  }
}
