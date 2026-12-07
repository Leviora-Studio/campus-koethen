// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';

import 'package:campus_koethen/app/app_router.dart';
import 'package:campus_koethen/app/app_routes.dart';
import 'package:campus_koethen/app/campus_app.dart';
import 'package:campus_koethen/app/takt_navigation_bar.dart';
import 'package:campus_koethen/core/cache/cache_providers.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/core/documents/document_viewer_screen.dart';
import 'package:campus_koethen/core/locale/locale_mode.dart';
import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/core/theme/app_icons.dart';
import 'package:campus_koethen/core/theme/app_colors.dart';
import 'package:campus_koethen/core/theme/app_motion.dart';
import 'package:campus_koethen/core/theme/app_theme.dart';
import 'package:campus_koethen/core/theme/appearance_preferences.dart';
import 'package:campus_koethen/features/more/presentation/more_screen.dart';
import 'package:campus_koethen/features/news/presentation/news_list_screen.dart';
import 'package:campus_koethen/features/start/presentation/start_screen.dart';
import 'package:campus_koethen/features/notifications/application/notification_providers.dart';
import 'package:campus_koethen/features/notifications/data/device_time_zone.dart';
import 'package:campus_koethen/features/settings/presentation/settings_screen.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_http_adapter.dart';
import '../support/fake_notification_gateway.dart';

/// Pumps the full app including the router and the bottom navigation.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  Locale locale = AppLocales.german,
  bool useCampusApp = false,
  KeyValueStore? store,
  bool userTestData = false,
  AppMotion motion = AppMotion.enabled,
  TargetPlatform? platform,
}) async {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      keyValueStoreProvider.overrideWithValue(store ?? InMemoryKeyValueStore()),
      contentCacheProvider.overrideWithValue(
        SafeContentCache(MemoryContentCache()),
      ),
      // An empty envelope rather than a thrown request: these tests assert the
      // navigation bar, not offline behaviour, and a throwing adapter leaves a
      // retry timer pending once the dashboard is the first screen.
      apiClientProvider.overrideWithValue(
        fakeApiClient(
          FakeHttpAdapter(
            (RequestOptions options) => FakeHttpResponse(
              envelope(
                options.path.endsWith('/environment')
                    ? <String, Object?>{'userTestData': userTestData}
                    : options.path.endsWith('/timetable/status')
                    ? <String, Object?>{
                        'featureEnabled': false,
                        'groupCount': 0,
                      }
                    : <Object>[],
              ),
            ),
          ),
        ),
      ),
      if (useCampusApp) ...<Override>[
        notificationGatewayProvider.overrideWithValue(
          FakeNotificationGateway(),
        ),
        timeZoneResolverProvider.overrideWithValue(
          FixedTimeZoneResolver('Europe/Berlin'),
        ),
      ],
    ],
  );
  addTearDown(container.dispose);

  if (useCampusApp) {
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const CampusApp()),
    );
    await tester.pumpAndSettle();
    return container;
  }

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        // The transition — and with it the iOS back swipe — is chosen from
        // `ThemeData.platform`, so a test names the platform here rather than
        // reaching for the global override.
        theme: platform == null
            ? AppTheme.light(motion: motion)
            : AppTheme.light(motion: motion).copyWith(platform: platform),
        locale: locale,
        supportedLocales: AppLocales.supported,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routerConfig: createAppRouter(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('offers five destinations in the agreed order', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    final TaktNavigationBar bar = tester.widget<TaktNavigationBar>(
      find.byType(TaktNavigationBar),
    );

    expect(
      bar.destinations.cast<TaktDestination>().map(
        (TaktDestination destination) => destination.label,
      ),
      // Four modules the user may change, then a fixed More. The four here are
      // the product defaults until the user picks otherwise.
      <String>['Start', 'News', 'Chats', 'E-Mail', 'Mehr'],
    );
    expect(bar.destinations.last.icon, AppIcons.grid_on_outlined);
    expect(bar.destinations.last.selectedIcon, AppIcons.grid_on_outlined);
  });

  testWidgets('navigates to the news feed', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(TaktNavigationBar),
        matching: find.text('News'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NewsListScreen), findsOneWidget);
  });

  testWidgets('starts on the Start overview', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.byType(StartScreen), findsOneWidget);
    expect(find.byType(NewsListScreen), findsNothing);
  });

  testWidgets('an install from before Start opens on its first tab', (
    WidgetTester tester,
  ) async {
    await pumpApp(
      tester,
      useCampusApp: true,
      store: InMemoryKeyValueStore(<String, Object>{
        PreferenceKeys.onboardingCompleted: 1,
      }),
    );

    expect(find.byType(NewsListScreen), findsOneWidget);
    expect(find.byType(StartScreen), findsNothing);
  });

  testWidgets('keeps five destinations usable on a narrow device', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);

    await pumpApp(tester);

    expect(tester.takeException(), isNull);
    for (final String label in <String>[
      'Start',
      'News',
      'Chats',
      'E-Mail',
      'Mehr',
    ]) {
      expect(
        find.descendant(
          of: find.byType(TaktNavigationBar),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: '$label is missing from the navigation bar',
      );
    }

    final Size barSize = tester.getSize(find.byType(TaktNavigationBar));
    expect(
      barSize.height,
      greaterThanOrEqualTo(48.0),
      reason: 'the navigation bar keeps a 48dp touch target',
    );
    expect(
      barSize.width / 5,
      greaterThanOrEqualTo(48.0),
      reason: 'every one of the five destinations stays hittable',
    );

    await tester.tap(
      find.descendant(
        of: find.byType(TaktNavigationBar),
        matching: find.text('News'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NewsListScreen), findsOneWidget);
  });

  testWidgets('renders the English navigation', (WidgetTester tester) async {
    await pumpApp(tester, locale: AppLocales.english);

    expect(
      find.descendant(
        of: find.byType(TaktNavigationBar),
        matching: find.text('Home'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();

    expect(find.byType(MoreScreen), findsOneWidget);
    expect(find.text('Calendar'), findsWidgets);
  });

  testWidgets('switches language without invalid inherited dependencies', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = await pumpApp(
      tester,
      useCampusApp: true,
      store: InMemoryKeyValueStore(<String, Object>{
        PreferenceKeys.onboardingCompleted: 1,
      }),
    );

    await tester.tap(find.text('Mehr'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Englisch'));

    expect(
      container.read(settingsProvider).localeMode,
      LocaleMode.german,
      reason: 'the app root must not rebuild inside the radio tap callback',
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('system brightness follows the OS and keeps the chosen accent', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final InMemoryKeyValueStore store = InMemoryKeyValueStore(<String, Object>{
      PreferenceKeys.onboardingCompleted: 1,
      PreferenceKeys.brightnessPreference:
          BrightnessPreference.system.storageValue,
      PreferenceKeys.accentScheme: AccentScheme.green.storageValue,
    });

    await pumpApp(tester, useCampusApp: true, store: store);

    final MaterialApp app = tester.widget<MaterialApp>(
      find.byType(MaterialApp),
    );
    expect(app.themeMode, ThemeMode.system);
    expect(
      app.theme!.extension<AppColors>()!.primary,
      AppColors.greenLight.primary,
    );
    expect(
      app.darkTheme!.extension<AppColors>()!.primary,
      AppColors.greenDark.primary,
    );
    expect(app.highContrastTheme!.extension<AppColors>()!.highContrast, isTrue);
    expect(
      app.highContrastDarkTheme!.extension<AppColors>()!.highContrast,
      isTrue,
    );
    expect(
      Theme.of(tester.element(find.byType(TaktNavigationBar))).brightness,
      Brightness.dark,
    );
    expect(
      Theme.of(tester.element(find.byType(TaktNavigationBar)))
          .extension<AppColors>()!
          .highContrast,
      isTrue,
    );

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(TaktNavigationBar))).brightness,
      Brightness.light,
    );
    expect(
      Theme.of(tester.element(find.byType(TaktNavigationBar)))
          .extension<AppColors>()!
          .highContrast,
      isTrue,
    );
  });

  group('iOS back swipe', () {
    /// Opens the settings page, which is pushed onto the "Mehr" branch and is
    /// therefore a sub-page with something to go back to.
    Future<void> openSettings(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(TaktNavigationBar),
          matching: find.text('Mehr'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(AppIcons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    }

    /// A drag from the left edge, slow enough not to count as a fling, so the
    /// distance alone decides whether the page goes back.
    Future<void> swipeFromLeftEdge(WidgetTester tester, double distance) async {
      final TestGesture gesture = await tester.startGesture(
        const Offset(2, 300),
      );
      for (int step = 0; step < 10; step++) {
        await gesture.moveBy(Offset(distance / 10, 0));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets('takes a pushed sub-page back', (WidgetTester tester) async {
      await pumpApp(tester, platform: TargetPlatform.iOS);
      await openSettings(tester);

      await swipeFromLeftEdge(tester, 600);

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(MoreScreen), findsOneWidget);
    });

    testWidgets('leaves the page open when the swipe is withdrawn', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, platform: TargetPlatform.iOS);
      await openSettings(tester);

      // Short of half the width and without the velocity of a fling: the
      // gesture is cancelled and the page settles back where it was.
      await swipeFromLeftEdge(tester, 60);

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // And the back arrow still gets out of the same page.
      await tester.tap(find.byIcon(AppIcons.arrow_back).first);
      await tester.pumpAndSettle();
      expect(find.byType(MoreScreen), findsOneWidget);
    });

    testWidgets('the back arrow keeps working after the change', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, platform: TargetPlatform.iOS);
      await openSettings(tester);

      await tester.tap(find.byIcon(AppIcons.arrow_back).first);
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(MoreScreen), findsOneWidget);
    });

    testWidgets('does nothing on a branch root', (WidgetTester tester) async {
      await pumpApp(tester, platform: TargetPlatform.iOS);
      await tester.tap(
        find.descendant(
          of: find.byType(TaktNavigationBar),
          matching: find.text('Mehr'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MoreScreen), findsOneWidget);

      await swipeFromLeftEdge(tester, 600);

      // The tab is still there — the swipe neither closed it nor fell through
      // to the tab underneath.
      expect(find.byType(MoreScreen), findsOneWidget);
      expect(find.byType(TaktNavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps each branch stack when tabs are switched', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, platform: TargetPlatform.iOS);
      await openSettings(tester);

      await tester.tap(
        find.descendant(
          of: find.byType(TaktNavigationBar),
          matching: find.text('News'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NewsListScreen), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(TaktNavigationBar),
          matching: find.text('Mehr'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('still works with reduced motion', (WidgetTester tester) async {
      await pumpApp(
        tester,
        motion: AppMotion.suppressed,
        platform: TargetPlatform.iOS,
      );
      await openSettings(tester);

      await swipeFromLeftEdge(tester, 600);

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(MoreScreen), findsOneWidget);
    });
  });

  testWidgets('Android has no edge swipe back', (WidgetTester tester) async {
    await pumpApp(tester, platform: TargetPlatform.android);
    await tester.tap(
      find.descendant(
        of: find.byType(TaktNavigationBar),
        matching: find.text('Mehr'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.settings_outlined));
    await tester.pumpAndSettle();

    final TestGesture gesture = await tester.startGesture(const Offset(2, 300));
    for (int step = 0; step < 10; step++) {
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    // Unchanged: Android goes back through the system, not through a drag.
    expect(find.byType(SettingsScreen), findsOneWidget);

    // And the system back does go back.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MoreScreen), findsOneWidget);
  });

  testWidgets(
    'the notice keeps the bar\'s bottom inset away from the screens',
    (WidgetTester tester) async {
      // A phone with a notch and a home indicator, in logical pixels × 3.
      tester.view.padding = const FakeViewPadding(top: 141, bottom: 102);
      tester.view.viewPadding = const FakeViewPadding(top: 141, bottom: 102);
      addTearDown(tester.view.reset);
      await pumpApp(tester, userTestData: true);

      // The bar spends the bottom inset; a screen above it that applies its
      // own SafeArea must not leave the same strip empty a second time.
      final EdgeInsets padding = MediaQuery.paddingOf(
        tester.element(find.byType(StatefulNavigationShell)),
      );
      expect(padding.bottom, 0);
      expect(padding.top, 0);
    },
  );

  testWidgets(
    'discloses synthetic content once for the whole test environment',
    (WidgetTester tester) async {
      await pumpApp(tester, userTestData: true);

      expect(
        find.text('Testumgebung – Inhalte können synthetisch sein'),
        findsOneWidget,
      );
    },
  );

  group('full-screen pages', () {
    /// Goes to [location] through the router, as a list tile would.
    Future<void> open(WidgetTester tester, String location) async {
      final GoRouter router = GoRouter.of(
        tester.element(find.byType(StatefulNavigationShell)),
      );
      unawaited(router.push(location));
      // Without a signed-in account these screens keep a spinner going, so
      // the transition is given its time instead of waiting for a settle.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    for (final (String name, String location) in <(String, String)>[
      ('a chat', AppRoutes.communityChat('demo-token')),
      ('an email', '/more/mail/message/demo-id'),
      ('the email composer', AppRoutes.mailCompose),
    ]) {
      testWidgets('$name covers the navigation bar until going back', (
        WidgetTester tester,
      ) async {
        await pumpApp(tester, platform: TargetPlatform.iOS);
        expect(find.byType(TaktNavigationBar), findsOneWidget);

        await open(tester, location);
        expect(find.byType(TaktNavigationBar), findsNothing);

        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(TaktNavigationBar), findsOneWidget);
      });
    }

    testWidgets('the test notice stays on a full-screen page', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, userTestData: true);

      await open(tester, AppRoutes.communityChat('demo-token'));

      expect(find.byType(TaktNavigationBar), findsNothing);
      expect(
        find.text('Testumgebung – Inhalte können synthetisch sein'),
        findsOneWidget,
      );
    });

    testWidgets('a file preview opened in a tab covers the navigation bar', (
      WidgetTester tester,
    ) async {
      await pumpApp(tester, userTestData: true);
      // A page inside a tab, as the Nextcloud files or a Moodle course are.
      final BuildContext tab = tester.element(find.byType(StartScreen));
      expect(
        Navigator.of(tab),
        isNot(same(Navigator.of(tab, rootNavigator: true))),
      );

      unawaited(
        openDocumentViewer(
          tab,
          AppDocument(
            filename: 'demo.txt',
            mediaType: 'text/plain',
            bytes: utf8.encode('Demo'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(DocumentViewerScreen), findsOneWidget);
      expect(find.byType(TaktNavigationBar), findsNothing);
      expect(
        find.text('Testumgebung – Inhalte können synthetisch sein'),
        findsOneWidget,
      );

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(DocumentViewerScreen), findsNothing);
      expect(find.byType(TaktNavigationBar), findsOneWidget);
    });
  });
}
