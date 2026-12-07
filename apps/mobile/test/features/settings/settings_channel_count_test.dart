// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:ui' show Size;

import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/network/api_meta.dart';
import 'package:campus_koethen/core/network/loaded.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/features/news/application/news_providers.dart';
import 'package:campus_koethen/features/news/data/news_models.dart';
import 'package:campus_koethen/features/settings/presentation/settings_screen.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/pump_app.dart';

// Demo channels only. `demo-retired` was selected once and is no longer
// offered: it stays in the stored selection on purpose.
NewsChannel _channel(String slug) =>
    NewsChannel(slug: slug, name: slug, sortOrder: 0, defaultSubscribed: false);

InMemoryKeyValueStore _threeSelected() =>
    InMemoryKeyValueStore(<String, Object>{
      PreferenceKeys.channelStoreVersion:
          PreferenceKeys.channelStoreCurrentVersion,
      PreferenceKeys.channelSeenSlugs: <String>[
        'demo-a',
        'demo-b',
        'demo-retired',
      ],
      PreferenceKeys.channelSelectedSlugs: <String>[
        'demo-a',
        'demo-b',
        'demo-retired',
      ],
    });

Future<void> _pump(WidgetTester tester, Override channels) async {
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await pumpScreen(
    tester,
    const SettingsScreen(),
    keyValueStore: _threeSelected(),
    overrides: <Override>[
      channels,
      // Canteens and the timetable group answer with nothing.
      apiClientProvider.overrideWithValue(
        fakeApiClient(
          FakeHttpAdapter((_) => FakeHttpResponse(envelope(<Object>[]))),
        ),
      ),
    ],
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('counts only the channels offered right now', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      newsChannelsProvider.overrideWith(
        (_) async => Loaded<List<NewsChannel>>(
          value: <NewsChannel>[_channel('demo-a'), _channel('demo-b')],
          meta: const ApiMeta(),
        ),
      ),
    );

    expect(find.text('2 Kanäle ausgewählt'), findsOneWidget);
  });

  testWidgets(
    'names no count while the channel list is not there, rather than one '
    'that includes channels no longer offered',
    (WidgetTester tester) async {
      final Completer<Loaded<List<NewsChannel>>> never =
          Completer<Loaded<List<NewsChannel>>>();
      await _pump(
        tester,
        newsChannelsProvider.overrideWith((_) => never.future),
      );

      expect(find.text('3 Kanäle ausgewählt'), findsNothing);
      expect(find.textContaining('ausgewählt'), findsNothing);
      expect(
        find.text('Wähle aus, welche Kanäle in der News-Liste erscheinen.'),
        findsOneWidget,
      );
    },
  );
}
