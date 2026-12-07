// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/app/app_modules.dart';
import 'package:campus_koethen/core/cache/cache_providers.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/locale/locale_mode.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/core/theme/app_theme.dart';
import 'package:campus_koethen/core/time/clock.dart';
import 'package:campus_koethen/features/calendar/application/calendar_providers.dart';
import 'package:campus_koethen/features/calendar/domain/calendar_entry.dart';
import 'package:campus_koethen/features/canteen/data/canteen_models.dart';
import 'package:campus_koethen/features/start/application/start_layout_controller.dart';
import 'package:campus_koethen/features/start/application/start_providers.dart';
import 'package:campus_koethen/features/start/domain/start_layout.dart';
import 'package:campus_koethen/features/start/presentation/start_customize_sheet.dart';
import 'package:campus_koethen/features/start/presentation/start_screen.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _FixedClock implements Clock {
  const _FixedClock(this.value);
  final DateTime value;
  @override
  DateTime now() => value;
}

final DateTime _now = DateTime(2026, 12, 7, 10, 15);

// Demo data, marked as such (AGENTS.md § 5).
final CalendarEntry _lecture = CalendarEntry(
  id: 'demo-1',
  source: CalendarSource.timetable,
  title: 'Demo-Vorlesung',
  start: DateTime(2026, 12, 7, 10),
  end: DateTime(2026, 12, 7, 11, 30),
  location: 'Demo-Raum',
);
final CalendarEntry _seminar = CalendarEntry(
  id: 'demo-2',
  source: CalendarSource.timetable,
  title: 'Demo-Seminar',
  start: DateTime(2026, 12, 7, 13),
  end: DateTime(2026, 12, 7, 14, 30),
  isCancelled: true,
);

const Meal _meal = Meal(
  id: 'demo-meal',
  name: 'Demo-Gericht',
  prices: <MealPrice>[
    MealPrice(
      group: MealPrice.studentGroup,
      label: 'Studierende',
      amount: '2.50',
      currency: 'EUR',
    ),
  ],
);

Future<KeyValueStore> _pump(
  WidgetTester tester, {
  KeyValueStore? store,
  List<Override> overrides = const <Override>[],
}) async {
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final KeyValueStore kv = store ?? InMemoryKeyValueStore();
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      keyValueStoreProvider.overrideWithValue(kv),
      contentCacheProvider.overrideWithValue(
        SafeContentCache(MemoryContentCache()),
      ),
      calendarClockProvider.overrideWithValue(_FixedClock(_now)),
      startTodayProvider.overrideWithValue(
        StartToday(
          lead: _lecture,
          leadIsNow: true,
          upcoming: <CalendarEntry>[_seminar],
        ),
      ),
      startCanteenTodayProvider.overrideWithValue(
        const AsyncData<StartCanteenToday?>(
          StartCanteenToday(
            canteenName: 'Demo-Mensa',
            meals: <Meal>[_meal],
            offered: 1,
          ),
        ),
      ),
      startUnreadMailProvider.overrideWith((Ref ref) async => 3),
      startUnreadChatsProvider.overrideWithValue(const AsyncData<int?>(null)),
      startOpenTodosProvider.overrideWithValue(const AsyncData<int>(1)),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);

  final GoRouter router = GoRouter(
    initialLocation: '/start',
    routes: <RouteBase>[
      GoRoute(path: '/start', builder: (_, _) => const StartScreen()),
      for (final AppModule module in AppModule.values)
        if (module != AppModule.start)
          GoRoute(
            path: module.route,
            builder: (_, _) => Text('opened ${module.storageValue}'),
          ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        locale: AppLocales.german,
        supportedLocales: AppLocales.supported,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return kv;
}

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(AppLocales.german);
  });

  testWidgets('shows the four blocks with what each area holds', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    expect(find.text(l10n.startTitle), findsOneWidget);
    for (final String heading in <String>[
      l10n.startBlockShortcuts,
      l10n.startBlockToday,
      l10n.startBlockCanteenToday,
      l10n.startBlockUnreadTodos,
    ]) {
      expect(find.bySemanticsLabel(heading), findsWidgets, reason: heading);
    }

    // Today: the running entry is named as running in words, not only by
    // the marker edge; a cancelled one says so.
    expect(find.text(l10n.startTodayNow), findsOneWidget);
    expect(find.text('Demo-Vorlesung'), findsOneWidget);
    expect(find.textContaining('Demo-Raum'), findsOneWidget);
    expect(find.textContaining(l10n.eventCancelledBadge), findsOneWidget);

    // Canteen today, with the reader's price.
    expect(find.text('Demo-Mensa'), findsOneWidget);
    expect(find.text('Demo-Gericht'), findsOneWidget);
    expect(find.textContaining('2,50'), findsOneWidget);

    // Unread and to-dos.
    expect(find.text(l10n.startUnreadMail(3)), findsOneWidget);
    expect(find.text(l10n.startNotConnected), findsOneWidget);
    expect(find.text(l10n.startOpenTodos(1)), findsOneWidget);
  });

  testWidgets('a shortcut opens its area', (WidgetTester tester) async {
    await _pump(tester);

    await tester.tap(find.bySemanticsLabel(AppModule.grades.title(l10n)));
    await tester.pumpAndSettle();

    expect(find.text('opened grades'), findsOneWidget);
  });

  testWidgets('a block opens its area', (WidgetTester tester) async {
    await _pump(tester);

    await tester.tap(find.text('Demo-Gericht'));
    await tester.pumpAndSettle();

    expect(find.text('opened canteen'), findsOneWidget);
  });

  testWidgets('blocks are hidden and moved in the customise sheet', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.byTooltip(l10n.startCustomize));
    await tester.pumpAndSettle();
    expect(find.text(l10n.startHiddenBlocks), findsNothing);
    await tester.tap(find.byKey(startBlockSwitchKey(StartBlock.canteenToday)));
    await tester.pumpAndSettle();
    // A hidden block moves into its own group, out of the order.
    expect(find.text(l10n.startHiddenBlocks), findsOneWidget);
    expect(
      find.byTooltip(l10n.startMoveUp(l10n.startBlockCanteenToday)),
      findsNothing,
    );
    await tester.tap(
      find.byTooltip(l10n.startMoveUp(l10n.startBlockUnreadTodos)),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Switch).first)).pop();
    await tester.pumpAndSettle();

    expect(find.text('Demo-Gericht'), findsNothing);
    final double unread = tester
        .getTopLeft(find.text(l10n.startUnreadMail(3)))
        .dy;
    final double today = tester.getTopLeft(find.text('Demo-Vorlesung')).dy;
    expect(unread, lessThan(today));
  });

  testWidgets('each count of "Unread & tasks" is chosen on its own', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.byTooltip(l10n.startCustomize));
    await tester.pumpAndSettle();
    final Finder mail = find.widgetWithText(
      FilterChip,
      AppModule.mail.shortTitle(l10n),
    );
    await tester.ensureVisible(mail);
    await tester.tap(mail);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Switch).first)).pop();
    await tester.pumpAndSettle();

    expect(find.text(l10n.startUnreadMail(3)), findsNothing);
    expect(find.text(l10n.startNotConnected), findsOneWidget);
    expect(find.text(l10n.startOpenTodos(1)), findsOneWidget);
  });

  testWidgets('the chosen shortcuts come first, with how many are left', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.byTooltip(l10n.startCustomize));
    await tester.pumpAndSettle();

    final int chosen = StartLayout.defaults.shortcuts.length;
    expect(
      find.text(l10n.startShortcutsCount(chosen, StartLayout.maxShortcuts)),
      findsOneWidget,
    );
    final Finder more = find.text(l10n.startShortcutsMore);
    await tester.ensureVisible(more);
    final double moreTop = tester.getTopLeft(more).dy;
    double previous = 0;
    for (final AppModule module in StartLayout.defaults.shortcuts) {
      final double top = tester
          .getTopLeft(find.byKey(startShortcutHandleKey(module)))
          .dy;
      // One below the other, in their order, above the others.
      expect(top, greaterThan(previous));
      expect(top, lessThan(moreTop));
      previous = top;
    }
  });

  testWidgets('a shortcut is dragged to another place by its handle', (
    WidgetTester tester,
  ) async {
    final KeyValueStore store = await _pump(tester);
    await tester.tap(find.byTooltip(l10n.startCustomize));
    await tester.pumpAndSettle();

    final List<AppModule> before = StartLayout.defaults.shortcuts;
    final Finder handle = find.byKey(startShortcutHandleKey(before.last));
    await tester.ensureVisible(handle);
    await tester.pumpAndSettle();
    final Offset target = tester.getCenter(
      find.byKey(startShortcutHandleKey(before.first)),
    );
    final Offset start = tester.getCenter(handle);
    final TestGesture drag = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 100));
    for (int i = 1; i <= 10; i++) {
      await drag.moveTo(
        Offset.lerp(start, target - const Offset(0, 12), i / 10)!,
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await drag.up();
    await tester.pumpAndSettle();

    expect(
      store.getStringList(PreferenceKeys.startShortcuts)!.first,
      before.last.storageValue,
    );
  });

  testWidgets('a chosen shortcut is removed with its button', (
    WidgetTester tester,
  ) async {
    final KeyValueStore store = await _pump(tester);
    await tester.tap(find.byTooltip(l10n.startCustomize));
    await tester.pumpAndSettle();

    final AppModule first = StartLayout.defaults.shortcuts.first;
    await tester.tap(
      find.byTooltip(l10n.startShortcutRemove(first.title(l10n))),
    );
    await tester.pumpAndSettle();

    expect(
      store.getStringList(PreferenceKeys.startShortcuts),
      isNot(contains(first.storageValue)),
    );
    // It waits among the other areas to be added again.
    expect(find.widgetWithText(FilterChip, first.title(l10n)), findsWidgets);
  });

  testWidgets('with every block hidden it offers the way back', (
    WidgetTester tester,
  ) async {
    final InMemoryKeyValueStore store = InMemoryKeyValueStore();
    await _pump(tester, store: store);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(StartScreen)),
    );
    for (final StartBlock block in StartBlock.values) {
      await container
          .read(startLayoutProvider.notifier)
          .setBlockShown(block, false);
    }
    await tester.pumpAndSettle();

    expect(find.text(l10n.startEmpty), findsOneWidget);
    expect(find.text(l10n.startCustomize), findsOneWidget);
  });

  testWidgets('every control is at least a 48dp target', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    final SemanticsHandle handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });
}
