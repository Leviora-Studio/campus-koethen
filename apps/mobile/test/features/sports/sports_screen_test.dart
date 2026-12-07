// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/links/safe_link_launcher.dart';
import 'package:campus_koethen/core/locale/locale_mode.dart';
import 'package:campus_koethen/core/network/api_failure.dart';
import 'package:campus_koethen/core/network/api_meta.dart';
import 'package:campus_koethen/core/network/loaded.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/features/sports/application/sports_providers.dart';
import 'package:campus_koethen/features/sports/data/sports_models.dart';
import 'package:campus_koethen/features/sports/presentation/sports_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/pump_app.dart';
import 'sports_fixture.dart';

/// Finds a [Text] whose content equals [expected] once the non-breaking
/// spaces the currency format uses are read as ordinary ones.
Finder _text(String expected) => find.byWidgetPredicate(
  (Widget widget) =>
      widget is Text && widget.data?.replaceAll(' ', ' ') == expected,
  description: 'text "$expected"',
);

Loaded<SportsCatalog> _loaded({
  Map<String, dynamic>? payload,
  bool fromCache = false,
  bool dataStale = false,
  bool translationFallback = false,
}) => Loaded<SportsCatalog>(
  value: SportsCatalog.fromJson(payload ?? sportsPayload()),
  meta: ApiMeta(dataStale: dataStale, translationFallback: translationFallback),
  fromCache: fromCache,
  cachedAt: fromCache ? DateTime(2026, 12, 6, 18) : null,
);

class _RecordingLauncher implements SafeLinkLauncher {
  final List<String> opened = <String>[];

  @override
  Future<LinkLaunchResult> open(String? rawUrl) async {
    if (rawUrl != null) opened.add(rawUrl);
    return LinkLaunchResult.opened;
  }
}

Future<_RecordingLauncher> _pump(
  WidgetTester tester, {
  Future<Loaded<SportsCatalog>> Function()? load,
  Locale locale = AppLocales.german,
  ThemeMode themeMode = ThemeMode.light,
  TextScaler textScaler = TextScaler.noScaling,
  String? preferredSite,
}) async {
  // Tall enough that the whole list is built, so nothing has to be scrolled
  // into existence before it can be found.
  tester.view.physicalSize = const Size(1200, 12000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final _RecordingLauncher launcher = _RecordingLauncher();
  await pumpScreen(
    tester,
    const SportsScreen(),
    locale: locale,
    themeMode: themeMode,
    textScaler: textScaler,
    keyValueStore: InMemoryKeyValueStore(<String, Object>{
      PreferenceKeys.campusSite: ?preferredSite,
    }),
    overrides: <Override>[
      sportsCatalogProvider.overrideWith(
        (_) => (load ?? () async => _loaded())(),
      ),
      linkLauncherProvider.overrideWithValue(launcher),
    ],
  );
  await tester.pumpAndSettle();
  return launcher;
}

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text).first).dy;

/// Site names also label the filter chips and the events above the courses,
/// so the group heading is the last occurrence.
double _heading(WidgetTester tester, String site) =>
    tester.getTopLeft(find.text(site).last).dy;

void main() {
  testWidgets('shows the note, the cards, the actions and the courses', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    expect(
      find.text(
        'Angebot des Hochschulsports der Hochschule Anhalt, Buchung über anny. '
        'Preise und Kartenangaben ohne Gewähr.',
      ),
      findsOneWidget,
    );
    for (final String heading in <String>['KARTEN', 'AKTIONEN', 'KURSE']) {
      expect(find.text(heading), findsOneWidget);
    }
    expect(find.text('GYM-CARD - WiSe26/27'), findsOneWidget);
    expect(_text('Studierende 35 € · Mitarbeitende 70 €'), findsOneWidget);
    expect(_text('Studierende 20 € · Mitarbeitende 40 €'), findsOneWidget);
    // SPECIAL-CARD is an info link: the fee is per course.
    expect(find.text('Gebühr je Kurs'), findsOneWidget);

    expect(
      _top(tester, 'KARTEN'),
      lessThan(_top(tester, 'AKTIONEN')),
      reason: 'cards come first',
    );
    expect(_top(tester, 'AKTIONEN'), lessThan(_top(tester, 'KURSE')));
    expect(
      _top(tester, 'Darm-Vital-Check in Köthen 14.12.2026'),
      lessThan(_top(tester, 'KURSE')),
    );
  });

  testWidgets('the section headings line up with the cards', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    final double cardLeft = tester.getTopLeft(find.byType(Card).first).dx;
    for (final String heading in <String>['KARTEN', 'AKTIONEN', 'KURSE']) {
      expect(
        tester.getTopLeft(find.text(heading)).dx,
        cardLeft,
        reason: heading,
      );
    }
  });

  testWidgets('labels every course with text, never with colour alone', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    expect(find.text('FLEX-CARD'), findsNWidgets(2));
    expect(find.text('GYM-CARD'), findsOneWidget);
    expect(_text('SPECIAL · Studierende 10 € · Mitarbeitende 20 €'), findsOne);
    // A missing price is left out rather than shown as empty.
    expect(_text('SPECIAL · Studierende 50 €'), findsOneWidget);
    expect(find.text('Ohne Karte'), findsOneWidget);
    expect(find.text('Nur für Mitarbeitende'), findsOneWidget);
    // Kegelbahn and Campus Care carry no card rule: details are on anny.
    expect(find.text('Infos auf anny'), findsNWidgets(2));
  });

  testWidgets('groups courses by site, own site first, cross-site last', (
    WidgetTester tester,
  ) async {
    await _pump(tester, preferredSite: 'bernburg');

    final double bernburg = _heading(tester, 'Bernburg');
    final double koethen = _heading(tester, 'Köthen');
    final double dessau = _heading(tester, 'Dessau');
    final double across = _top(tester, 'Standortübergreifend');
    expect(bernburg, lessThan(koethen));
    expect(koethen, lessThan(dessau));
    expect(dessau, lessThan(across));
    expect(_top(tester, 'Badminton Bernburg'), lessThan(koethen));
    expect(
      _top(tester, 'Campus Care - Projekt „Bewegt Studieren“'),
      greaterThan(across),
    );
  });

  testWidgets('the site chips narrow the list but keep cross-site entries', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    final Finder all = find.widgetWithText(ChoiceChip, 'Alle');
    expect(tester.widget<ChoiceChip>(all).selected, isTrue);
    expect(tester.getSize(all).height, greaterThanOrEqualTo(48));

    await tester.tap(find.widgetWithText(ChoiceChip, 'Dessau'));
    await tester.pumpAndSettle();

    expect(find.text('GYM Dessau'), findsOneWidget);
    expect(find.text('Volleyball Köthen'), findsNothing);
    expect(find.text('Darm-Vital-Check in Köthen 14.12.2026'), findsNothing);
    expect(find.text('Darm-Vital-Check in Dessau 16.12.2026'), findsOneWidget);
    expect(
      find.text('Campus Care - Projekt „Bewegt Studieren“'),
      findsOneWidget,
    );
    // The cards do not depend on a site.
    expect(find.text('GYM-CARD - WiSe26/27'), findsOneWidget);
  });

  testWidgets('tapping a course opens its booking page on anny', (
    WidgetTester tester,
  ) async {
    final _RecordingLauncher launcher = await _pump(tester);

    await tester.tap(find.text('Volleyball Köthen'));
    await tester.tap(find.text('GYM-CARD - WiSe26/27'));
    await tester.pumpAndSettle();

    expect(launcher.opened, <String>[
      'https://anny.co/b/book/o10',
      'https://anny.co/b/book/hs-gym-card',
    ]);
  });

  testWidgets('reads a course to a screen reader as one labelled button', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _pump(tester);

    final SemanticsNode node = tester.getSemantics(
      find.text('Pausenexpress Köthen'),
    );
    expect(node.label, contains('Pausenexpress Köthen'));
    expect(node.label, contains('Ohne Karte'));
    expect(node.label, contains('Nur für Mitarbeitende'));
    expect(node.hint, 'Öffnet anny im Browser');
    expect(node.flagsCollection.isButton, isTrue);
    expect(
      tester.getSize(find.text('Pausenexpress Köthen')).height,
      lessThan(tester.getSize(_row('Pausenexpress Köthen')).height),
    );
    expect(
      tester.getSize(_row('Pausenexpress Köthen')).height,
      greaterThanOrEqualTo(48),
    );
    semantics.dispose();
  });

  testWidgets('says when the list comes from the cache or is out of date', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      load: () async => _loaded(fromCache: true, dataStale: true),
    );

    expect(find.text('Offline gespeicherte Inhalte'), findsOneWidget);
    expect(find.text('Daten möglicherweise veraltet'), findsOneWidget);
  });

  testWidgets('an empty list points to anny', (WidgetTester tester) async {
    final _RecordingLauncher launcher = await _pump(
      tester,
      load: () async => _loaded(
        payload: <String, dynamic>{'cards': <Object>[], 'offers': <Object>[]},
      ),
    );

    expect(find.text('Keine Kurse gefunden'), findsOneWidget);
    await tester.tap(find.text('Hochschulsport auf anny öffnen'));
    await tester.pumpAndSettle();
    expect(launcher.opened, <String>['https://anny.co/b/hochschulsport']);
  });

  testWidgets('an error offers a retry and the way to anny', (
    WidgetTester tester,
  ) async {
    final _RecordingLauncher launcher = await _pump(
      tester,
      load: () async => throw const ApiFailure(kind: ApiFailureKind.network),
    );

    expect(find.text('Erneut versuchen'), findsOneWidget);
    await tester.tap(find.text('Hochschulsport auf anny öffnen'));
    await tester.pumpAndSettle();
    expect(launcher.opened, <String>['https://anny.co/b/hochschulsport']);
  });

  testWidgets('speaks English, keeps course names as they are', (
    WidgetTester tester,
  ) async {
    await _pump(tester, locale: AppLocales.english);

    expect(find.text('CARDS'), findsOneWidget);
    expect(find.text('Across sites'), findsOneWidget);
    expect(find.text('Staff only'), findsOneWidget);
    expect(_text('SPECIAL · Students €10.00 · Staff €20.00'), findsNothing);
    expect(_text('SPECIAL · Students €10 · Staff €20'), findsOneWidget);
    expect(find.text('Bogenschießen Köthen'), findsOneWidget);
  });

  testWidgets('holds up in the dark theme with large text', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      themeMode: ThemeMode.dark,
      textScaler: const TextScaler.linear(2),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Nur für Mitarbeitende'), findsOneWidget);
  });
}

/// The tappable row a course name sits in.
Finder _row(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
