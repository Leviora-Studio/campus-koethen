// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/features/calendar/application/calendar_providers.dart';
import 'package:campus_koethen/features/calendar/domain/calendar_entry.dart';
import 'package:campus_koethen/features/calendar/home_widget/calendar_home_widget_gateway.dart';
import 'package:campus_koethen/features/calendar/home_widget/calendar_home_widget_host.dart';
import 'package:campus_koethen/features/calendar/home_widget/calendar_home_widget_payload.dart';
import 'package:campus_koethen/features/calendar/home_widget/calendar_home_widget_settings.dart';
import 'package:campus_koethen/features/mail/application/exchange_calendar_providers.dart';
import 'package:campus_koethen/features/mail/application/mail_account_controller.dart';
import 'package:campus_koethen/features/mail/domain/exchange_calendar_event.dart';
import 'package:campus_koethen/features/moodle/application/moodle_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_moodle.dart';
import '../../support/pump_app.dart';

/// What the calendar shows, switchable from the test.
class _Data extends Notifier<CalendarData> {
  _Data(this._initial);
  final CalendarData _initial;

  @override
  CalendarData build() => _initial;

  void set(CalendarData data) => state = data;
}

void main() {
  testWidgets(
    'a Moodle logout takes its deadlines off the home widget at once',
    (WidgetTester tester) async {
      final DateTime tomorrow = DateTime.now().add(const Duration(days: 1));
      // Demo entries only.
      final CalendarData signedIn = CalendarData(
        entries: <CalendarEntry>[
          CalendarEntry(
            id: 'timetable:demo-1',
            source: CalendarSource.timetable,
            title: 'Demo-Vorlesung',
            start: tomorrow,
            end: tomorrow.add(const Duration(hours: 1)),
          ),
          CalendarEntry(
            id: 'moodle:7',
            source: CalendarSource.moodle,
            title: 'Demo-Abgabe',
            start: tomorrow,
          ),
        ],
        enabledSources: CalendarSource.values.toSet(),
        moodleConnected: true,
      );
      final NotifierProvider<_Data, CalendarData> data =
          NotifierProvider<_Data, CalendarData>(() => _Data(signedIn));
      final _Gateway gateway = _Gateway();
      addTearDown(gateway.clickEvents.close);

      final ProviderContainer container = await pumpScreen(
        tester,
        const MaterialApp(home: CalendarHomeWidgetHost(child: SizedBox())),
        keyValueStore: InMemoryKeyValueStore(<String, Object>{
          PreferenceKeys.calendarHomeWidgetEnabled: 1,
          PreferenceKeys.calendarHomeWidgetShowDetails: 1,
        }),
        overrides: <Override>[
          calendarHomeWidgetGatewayProvider.overrideWithValue(gateway),
          calendarHomeWidgetDataProvider.overrideWith(
            (Ref ref, DateTime _) => ref.watch(data),
          ),
        ],
      );
      await tester.pump();
      expect(gateway.synced.last.events.map((e) => e.id), <String>[
        'moodle:7',
        'timetable:demo-1',
      ]);

      // The logout ends the session while the timetable reloads: the normal
      // sync waits for it and would leave the deadline on the home screen.
      container.read(moodleSessionGenerationProvider.notifier).advance();
      container
          .read(data.notifier)
          .set(
            CalendarData(
              entries: const <CalendarEntry>[],
              enabledSources: CalendarSource.values.toSet(),
              timetableLoading: true,
            ),
          );
      await tester.pump();
      await tester.pump();

      expect(gateway.synced.last.events.map((e) => e.id), <String>[
        'timetable:demo-1',
      ]);
    },
  );

  testWidgets(
    'a Moodle logout before the first sync still clears the home widget',
    (WidgetTester tester) async {
      // A cold start offline: nothing is synced yet, so the home screen still
      // shows what the previous session wrote — Moodle deadlines included.
      final NotifierProvider<_Data, CalendarData> data =
          NotifierProvider<_Data, CalendarData>(
            () => _Data(
              CalendarData(
                entries: const <CalendarEntry>[],
                enabledSources: CalendarSource.values.toSet(),
                timetableLoading: true,
              ),
            ),
          );
      final _Gateway gateway = _Gateway();
      addTearDown(gateway.clickEvents.close);

      final ProviderContainer container = await pumpScreen(
        tester,
        const MaterialApp(home: CalendarHomeWidgetHost(child: SizedBox())),
        keyValueStore: InMemoryKeyValueStore(<String, Object>{
          PreferenceKeys.calendarHomeWidgetEnabled: 1,
          PreferenceKeys.calendarHomeWidgetShowDetails: 1,
        }),
        overrides: <Override>[
          calendarHomeWidgetGatewayProvider.overrideWithValue(gateway),
          calendarHomeWidgetDataProvider.overrideWith(
            (Ref ref, DateTime _) => ref.watch(data),
          ),
        ],
      );
      await tester.pump();
      expect(gateway.synced, isEmpty);

      container.read(moodleSessionGenerationProvider.notifier).advance();
      await tester.pump();

      expect(gateway.synced, hasLength(1));
      expect(gateway.synced.single.enabled, isTrue);
      expect(gateway.synced.single.events, isEmpty);
    },
  );

  testWidgets(
    'enabled home widget never watches or fetches personal Exchange calendar',
    (WidgetTester tester) async {
      final _Gateway gateway = _Gateway();
      addTearDown(gateway.clickEvents.close);
      int exchangeLoads = 0;

      final ProviderContainer container = await pumpScreen(
        tester,
        const MaterialApp(home: CalendarHomeWidgetHost(child: SizedBox())),
        keyValueStore: InMemoryKeyValueStore(<String, Object>{
          PreferenceKeys.calendarHomeWidgetEnabled: 1,
          PreferenceKeys.mailExchangeCalendarEnabled: 1,
          PreferenceKeys.calendarDisabledSources: <String>[
            CalendarSource.timetable.storageValue,
            CalendarSource.publicCalendar.storageValue,
            CalendarSource.moodle.storageValue,
          ],
        }),
        overrides: <Override>[
          calendarHomeWidgetGatewayProvider.overrideWithValue(gateway),
          moodleTokenStoreProvider.overrideWithValue(
            InMemoryMoodleTokenStore(),
          ),
          mailAccountControllerProvider.overrideWith(_SignedInMailAccount.new),
          exchangeCalendarEventsProvider.overrideWith((
            Ref ref,
            ExchangeCalendarQuery query,
          ) async {
            exchangeLoads++;
            return const <ExchangeCalendarEvent>[];
          }),
        ],
      );
      await container.read(mailAccountControllerProvider.future);
      await tester.pump();

      expect(
        exchangeLoads,
        0,
        reason:
            'AGENTS.md §2.1: Exchange appointments must stay ephemeral and '
            'never be pulled in by the always-mounted home widget host',
      );
      // Sanity check: the interactive calendar list view still includes Exchange.
      container.read(calendarListDataProvider(DateTime.now()));
      await tester.pump();
      expect(exchangeLoads, 1);
    },
  );

  testWidgets(
    'turning off showDetails while loading redacts previously synced widget '
    'payload immediately',
    (WidgetTester tester) async {
      final DateTime tomorrow = DateTime.now().add(const Duration(days: 1));
      final CalendarData initial = CalendarData(
        entries: <CalendarEntry>[
          CalendarEntry(
            id: 'timetable:demo-1',
            source: CalendarSource.timetable,
            title: 'Geheime Vorlesung',
            location: 'Raum 101',
            start: tomorrow,
            end: tomorrow.add(const Duration(hours: 1)),
          ),
        ],
        enabledSources: CalendarSource.values.toSet(),
      );
      final NotifierProvider<_Data, CalendarData> data =
          NotifierProvider<_Data, CalendarData>(() => _Data(initial));
      final _Gateway gateway = _Gateway();
      addTearDown(gateway.clickEvents.close);

      final ProviderContainer container = await pumpScreen(
        tester,
        const MaterialApp(home: CalendarHomeWidgetHost(child: SizedBox())),
        keyValueStore: InMemoryKeyValueStore(<String, Object>{
          PreferenceKeys.calendarHomeWidgetEnabled: 1,
          PreferenceKeys.calendarHomeWidgetShowDetails: 1,
        }),
        overrides: <Override>[
          calendarHomeWidgetGatewayProvider.overrideWithValue(gateway),
          calendarHomeWidgetDataProvider.overrideWith(
            (Ref ref, DateTime _) => ref.watch(data),
          ),
        ],
      );
      await tester.pump();
      expect(gateway.synced.last.showDetails, isTrue);
      expect(gateway.synced.last.events.single.title, 'Geheime Vorlesung');
      expect(gateway.synced.last.events.single.location, 'Raum 101');

      // Source is now loading/failing so normal sync is gated.
      container
          .read(data.notifier)
          .set(
            CalendarData(
              entries: const <CalendarEntry>[],
              enabledSources: CalendarSource.values.toSet(),
              timetableLoading: true,
            ),
          );
      await tester.pump();

      await container
          .read(calendarHomeWidgetSettingsProvider.notifier)
          .setShowDetails(false);
      await tester.pump();

      expect(gateway.synced.last.showDetails, isFalse);
      expect(gateway.synced.last.events.single.title, isNull);
      expect(gateway.synced.last.events.single.location, isNull);
    },
  );

  testWidgets(
    'turning off showDetails on cold start offline clears persisted widget '
    'details immediately',
    (WidgetTester tester) async {
      final NotifierProvider<_Data, CalendarData> data =
          NotifierProvider<_Data, CalendarData>(
            () => _Data(
              CalendarData(
                entries: const <CalendarEntry>[],
                enabledSources: CalendarSource.values.toSet(),
                timetableLoading: true,
              ),
            ),
          );
      final _Gateway gateway = _Gateway();
      addTearDown(gateway.clickEvents.close);

      final ProviderContainer container = await pumpScreen(
        tester,
        const MaterialApp(home: CalendarHomeWidgetHost(child: SizedBox())),
        keyValueStore: InMemoryKeyValueStore(<String, Object>{
          PreferenceKeys.calendarHomeWidgetEnabled: 1,
          PreferenceKeys.calendarHomeWidgetShowDetails: 1,
        }),
        overrides: <Override>[
          calendarHomeWidgetGatewayProvider.overrideWithValue(gateway),
          calendarHomeWidgetDataProvider.overrideWith(
            (Ref ref, DateTime _) => ref.watch(data),
          ),
        ],
      );
      await tester.pump();
      expect(gateway.synced, isEmpty);

      await container
          .read(calendarHomeWidgetSettingsProvider.notifier)
          .setShowDetails(false);
      await tester.pump();

      expect(gateway.synced, hasLength(1));
      expect(gateway.synced.single.enabled, isTrue);
      expect(gateway.synced.single.showDetails, isFalse);
      expect(gateway.synced.single.events, isEmpty);
    },
  );
}

class _SignedInMailAccount extends MailAccountController {
  @override
  Future<MailAccountState> build() async =>
      const MailAccountState(emailAddress: 'student@hs-anhalt.de');
}

class _Gateway implements CalendarHomeWidgetGateway {
  final List<CalendarHomeWidgetPayload> synced = <CalendarHomeWidgetPayload>[];
  final StreamController<Uri?> clickEvents = StreamController<Uri?>();

  @override
  Stream<Uri?> get clicks => clickEvents.stream;

  @override
  Future<Uri?> initiallyLaunchedFromWidget() async => null;

  @override
  Future<void> sync(CalendarHomeWidgetPayload payload) async =>
      synced.add(payload);

  @override
  Future<bool> canRequestPin() async => false;

  @override
  Future<void> requestPin() async {}
}
