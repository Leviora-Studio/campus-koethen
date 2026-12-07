// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/app/app_router.dart';
import 'package:campus_koethen/app/takt_navigation_bar.dart';
import 'package:campus_koethen/app/app_routes.dart';
import 'package:campus_koethen/app/app_modules.dart';
import 'package:campus_koethen/core/cache/cache_providers.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/locale/locale_mode.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/core/network/api_client.dart';
import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/theme/app_theme.dart';
import 'package:campus_koethen/features/calendar/presentation/calendar_screen.dart';
import 'package:campus_koethen/features/mail/presentation/mail_compose_screen.dart';
import 'package:campus_koethen/features/news/presentation/news_list_screen.dart';
import 'package:campus_koethen/features/contact_card/contact_card_screen.dart';
import 'package:campus_koethen/features/settings/presentation/settings_screen.dart';
import 'package:campus_koethen/features/start/presentation/start_screen.dart';
import 'package:campus_koethen/features/timetable/presentation/timetable_screen.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_http_adapter.dart';

/// Pumps the real router and shell on a phone-sized surface.
Future<void> pumpApp(
  WidgetTester tester, {
  KeyValueStore? store,
  Locale locale = AppLocales.german,
  String initialLocation = AppRoutes.news,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final ProviderContainer container = ProviderContainer(
    retry: (_, _) => null,
    overrides: <Override>[
      keyValueStoreProvider.overrideWithValue(store ?? InMemoryKeyValueStore()),
      contentCacheProvider.overrideWithValue(
        SafeContentCache(MemoryContentCache()),
      ),
      // No test ever reaches the network: every request answers immediately
      // with an empty envelope, so the tree settles and no timer outlives it.
      apiClientProvider.overrideWithValue(_emptyApi()),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        locale: locale,
        supportedLocales: AppLocales.supported,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routerConfig: createAppRouter(initialLocation: initialLocation),
      ),
    ),
  );
  // Some screens keep a progress indicator running while their service is not
  // configured, so settling is not always possible — a few frames are enough
  // to lay the shell out.
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
}

ApiClient _emptyApi() => fakeApiClient(
  FakeHttpAdapter(
    (RequestOptions options) => FakeHttpResponse(envelope(<Object>[])),
  ),
);

/// Finds text inside the navigation bar only — several section names also
/// appear as headings on the screen behind it.
Finder inBar(String label) => find.descendant(
  of: find.byType(TaktNavigationBar),
  matching: find.text(label),
);

void main() {
  testWidgets('a native widget URL resolves to the calendar route', (
    tester,
  ) async {
    await pumpApp(
      tester,
      initialLocation: 'campuskoethen://calendar/?homeWidget=1',
      settle: false,
    );
    expect(find.byType(CalendarScreen), findsOneWidget);
  });

  testWidgets('a URL from outside opens no other screen than the start', (
    tester,
  ) async {
    // Any website (iOS) or app (Android) can open a campuskoethen:// URL; only
    // the home-screen widget's calendar link may choose the screen.
    for (final String outside in <String>[
      'campuskoethen://x/more/mail/compose',
      'campuskoethen://calendar/more/contact-card',
      'campuskoethen://calendar/settings',
    ]) {
      await pumpApp(tester, initialLocation: outside);
      // The router's home in this harness is the start screen.
      expect(find.byType(StartScreen), findsOneWidget, reason: outside);
      expect(find.byType(MailComposeScreen), findsNothing, reason: outside);
      expect(find.byType(ContactCardScreen), findsNothing, reason: outside);
      expect(find.byType(SettingsScreen), findsNothing, reason: outside);
    }
  });

  testWidgets('the app opens on News', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.byType(NewsListScreen), findsOneWidget);
  });

  testWidgets('the default bar shows the four modules and More', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    final TaktNavigationBar bar = tester.widget<TaktNavigationBar>(
      find.byType(TaktNavigationBar),
    );
    expect(bar.destinations, hasLength(5));
    expect(inBar('Start'), findsOneWidget);
    expect(inBar('News'), findsOneWidget);
    expect(inBar('Chats'), findsOneWidget);
    // The bar uses the short name; the full one is "Studentische E-Mail".
    expect(inBar('E-Mail'), findsOneWidget);
    expect(inBar('Mehr'), findsOneWidget);
    expect(inBar('Heute'), findsNothing);
  });

  testWidgets('a stored configuration changes all four tabs', (
    WidgetTester tester,
  ) async {
    final InMemoryKeyValueStore store = InMemoryKeyValueStore();
    await store.setStringList(PreferenceKeys.navigationTabs, <String>[
      AppModule.mail.storageValue,
      AppModule.todos.storageValue,
      AppModule.campusMap.storageValue,
      AppModule.grades.storageValue,
    ]);

    await pumpApp(
      tester,
      store: store,
      initialLocation: AppRoutes.mail,
      settle: false,
    );

    expect(inBar('Mehr'), findsOneWidget);
    expect(inBar('Aufgaben'), findsOneWidget);
    expect(inBar('Lageplan'), findsOneWidget);
    expect(inBar('Noten'), findsOneWidget);
    // …and the defaults are gone.
    expect(inBar('Kalender'), findsNothing);
    expect(inBar('Mensa'), findsNothing);
  });

  testWidgets('settings and contact cards can be tabs of their own', (
    WidgetTester tester,
  ) async {
    final InMemoryKeyValueStore store = InMemoryKeyValueStore();
    await store.setStringList(PreferenceKeys.navigationTabs, <String>[
      AppModule.news.storageValue,
      AppModule.settings.storageValue,
      AppModule.contactCard.storageValue,
      AppModule.mail.storageValue,
    ]);

    await pumpApp(tester, store: store, settle: false);
    await tester.tap(inBar('Einstellungen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(
      tester
          .widget<TaktNavigationBar>(find.byType(TaktNavigationBar))
          .selectedIndex,
      1,
    );

    await tester.tap(inBar('Kontaktkarten'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ContactCardScreen), findsOneWidget);
    expect(
      tester
          .widget<TaktNavigationBar>(find.byType(TaktNavigationBar))
          .selectedIndex,
      2,
    );
  });

  testWidgets('a pinned timetable opens its own module branch', (
    WidgetTester tester,
  ) async {
    final InMemoryKeyValueStore store = InMemoryKeyValueStore();
    await store.setStringList(PreferenceKeys.navigationTabs, <String>[
      AppModule.timetable.storageValue,
      AppModule.news.storageValue,
      AppModule.canteen.storageValue,
      AppModule.mail.storageValue,
    ]);

    await pumpApp(
      tester,
      store: store,
      initialLocation: AppRoutes.timetable,
      settle: false,
    );

    expect(inBar('Stundenplan'), findsOneWidget);
    expect(find.byType(TimetableScreen), findsOneWidget);
    expect(
      tester
          .widget<TaktNavigationBar>(find.byType(TaktNavigationBar))
          .selectedIndex,
      0,
    );
  });

  testWidgets('a corrupted configuration still yields a usable bar', (
    WidgetTester tester,
  ) async {
    final InMemoryKeyValueStore store = InMemoryKeyValueStore();
    await store.setStringList(PreferenceKeys.navigationTabs, <String>[
      'removed-module',
      'today',
      AppModule.about.storageValue,
    ]);

    await pumpApp(tester, store: store);

    final TaktNavigationBar bar = tester.widget<TaktNavigationBar>(
      find.byType(TaktNavigationBar),
    );
    expect(bar.destinations, hasLength(5));
    expect(inBar('Mehr'), findsOneWidget);
    expect(inBar('Einstellungen'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a tab switches module', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.byType(NewsListScreen), findsOneWidget);

    await tester.tap(inBar('Mehr'));
    await tester.pumpAndSettle();

    expect(find.byType(NewsListScreen), findsNothing);
    final TaktNavigationBar bar = tester.widget<TaktNavigationBar>(
      find.byType(TaktNavigationBar),
    );
    expect(bar.selectedIndex, 4);
  });

  testWidgets('a module reached outside the bar highlights More', (
    WidgetTester tester,
  ) async {
    // Grades is not in the default bar. Opening it must not leave the bar with
    // nothing selected — More is where it was reached from.
    await pumpApp(tester, initialLocation: AppRoutes.grades, settle: false);

    final TaktNavigationBar bar = tester.widget<TaktNavigationBar>(
      find.byType(TaktNavigationBar),
    );
    expect(bar.selectedIndex, 4);
  });

  testWidgets('the bar is localised', (WidgetTester tester) async {
    await pumpApp(tester, locale: AppLocales.english);
    expect(inBar('More'), findsOneWidget);
    expect(inBar('Email'), findsOneWidget);
    expect(inBar('Mehr'), findsNothing);
  });

  testWidgets('every tab keeps a 48dp touch target', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    final Size bar = tester.getSize(find.byType(TaktNavigationBar));
    expect(bar.height, greaterThanOrEqualTo(48));
  });

  testWidgets('the bar survives a narrow phone and large text', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        contentCacheProvider.overrideWithValue(
          SafeContentCache(MemoryContentCache()),
        ),
        apiClientProvider.overrideWithValue(_emptyApi()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          locale: AppLocales.german,
          supportedLocales: AppLocales.supported,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child ?? const SizedBox.shrink(),
          ),
          routerConfig: createAppRouter(initialLocation: AppRoutes.news),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
