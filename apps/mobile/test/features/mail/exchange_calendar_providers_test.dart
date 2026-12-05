// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/app/app_sync_host.dart';
import 'package:campus_koethen/core/cache/cache_providers.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/core/time/clock.dart';
import 'package:campus_koethen/features/calendar/application/calendar_providers.dart';
import 'package:campus_koethen/features/mail/application/exchange_calendar_providers.dart';
import 'package:campus_koethen/features/mail/application/mail_account_controller.dart';
import 'package:campus_koethen/features/mail/application/mail_providers.dart';
import 'package:campus_koethen/features/mail/application/mail_suggestions.dart';
import 'package:campus_koethen/features/mail/application/mail_sync_controller.dart';
import 'package:campus_koethen/features/mail/domain/exchange_calendar_event.dart';
import 'package:campus_koethen/features/mail/domain/exchange_calendar_gateway.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_failure.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_mail.dart';

const MailCredentials _credentials = MailCredentials(
  emailAddress: 'demo@hs-anhalt.de',
  password: 'not-a-real-password',
);

class _RecordingGateway implements ExchangeCalendarGateway {
  final List<({DateTime from, DateTime to})> calls =
      <({DateTime from, DateTime to})>[];
  final Completer<List<ExchangeCalendarEvent>>? pending;

  final Object? error;

  _RecordingGateway({this.pending, this.error});

  @override
  Future<List<ExchangeCalendarEvent>> fetchEvents(
    MailCredentials credentials, {
    required DateTime from,
    required DateTime to,
  }) async {
    calls.add((from: from, to: to));
    if (error != null) throw error!;
    return pending?.future ?? const <ExchangeCalendarEvent>[];
  }
}

Future<ProviderContainer> _container(_RecordingGateway gateway) async {
  final InMemoryMailCredentialStore store = InMemoryMailCredentialStore();
  await store.write(_credentials);
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      mailCredentialStoreProvider.overrideWithValue(store),
      exchangeCalendarGatewayProvider.overrideWithValue(gateway),
    ],
  );
  addTearDown(container.dispose);
  await container.read(mailAccountControllerProvider.future);
  return container;
}

void main() {
  testWidgets(
    'refreshes Exchange at app start and every ten foreground minutes',
    (WidgetTester tester) async {
      final _RecordingGateway gateway = _RecordingGateway();
      final ProviderContainer container = await _pumpAppSyncHost(
        tester,
        gateway,
      );

      expect(gateway.calls, hasLength(1));
      await tester.pump(const Duration(minutes: 9, seconds: 59));
      expect(gateway.calls, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(gateway.calls, hasLength(2));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 20));
      expect(gateway.calls, hasLength(2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(gateway.calls, hasLength(3));

      await container
          .read(settingsProvider.notifier)
          .setMailExchangeCalendarEnabled(false);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 10));
      expect(gateway.calls, hasLength(3));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('does not start a second request for a loading window', (
    WidgetTester tester,
  ) async {
    final Completer<List<ExchangeCalendarEvent>> pending =
        Completer<List<ExchangeCalendarEvent>>();
    final _RecordingGateway gateway = _RecordingGateway(pending: pending);
    await _pumpAppSyncHost(tester, gateway);

    expect(gateway.calls, hasLength(1));
    await tester.pump(const Duration(minutes: 10));
    expect(gateway.calls, hasLength(1));
    pending.complete(const <ExchangeCalendarEvent>[]);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 10));
    await tester.pumpAndSettle();
    expect(gateway.calls, hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('refreshes observed windows but leaves the export on demand', () async {
    final _RecordingGateway gateway = _RecordingGateway();
    final ProviderContainer container = await _container(gateway);
    final DateTime today = DateTime(2026, 10, 5);
    final currentView = exchangeCalendarEventsProvider(
      ExchangeCalendarQuery(from: today, to: today),
    );
    final export = exchangeCalendarEventsProvider(
      ExchangeCalendarQuery(
        from: today.subtract(const Duration(days: 28)),
        to: today,
        refreshAutomatically: false,
      ),
    );
    addTearDown(container.listen(currentView, (_, _) {}).close);
    addTearDown(container.listen(export, (_, _) {}).close);
    final ExchangeCalendarRefresh refresh = container.read(
      exchangeCalendarRefreshProvider.notifier,
    );
    refresh.refresh(today);
    await container.read(currentView.future);
    await container.read(export.future);
    expect(gateway.calls, hasLength(2));

    refresh.refresh(today.add(const Duration(minutes: 10)));
    await container.read(currentView.future);
    expect(gateway.calls, hasLength(3));
    expect(gateway.calls.last.from, today);
  });

  test(
    'reads the requested inclusive day range with an exclusive EWS end',
    () async {
      final _RecordingGateway gateway = _RecordingGateway();
      final ProviderContainer container = await _container(gateway);

      await container.read(
        exchangeCalendarEventsProvider(
          ExchangeCalendarQuery(
            from: DateTime(2026, 10, 1),
            to: DateTime(2026, 10, 31),
          ),
        ).future,
      );

      expect(gateway.calls, <({DateTime from, DateTime to})>[
        (from: DateTime(2026, 10, 1), to: DateTime(2026, 11, 1)),
      ]);
    },
  );

  test('loads long export windows one request at a time', () async {
    final Completer<List<ExchangeCalendarEvent>> pending =
        Completer<List<ExchangeCalendarEvent>>();
    final _RecordingGateway gateway = _RecordingGateway(pending: pending);
    final ProviderContainer container = await _container(gateway);

    final Future<List<ExchangeCalendarEvent>> read = container.read(
      exchangeCalendarEventsProvider(
        ExchangeCalendarQuery(
          from: DateTime(2026, 1, 1),
          to: DateTime(2026, 12, 31),
        ),
      ).future,
    );
    await Future<void>.delayed(Duration.zero);

    expect(
      gateway.calls,
      hasLength(1),
      reason: 'a rejected password must cost at most one failed login',
    );
    pending.complete(const <ExchangeCalendarEvent>[]);
    await read;
    expect(gateway.calls, hasLength(4));
  });

  test('stops after the first 401 and locks EWS for the session', () async {
    final _RecordingGateway gateway = _RecordingGateway(
      error: const ExchangeCalendarFailure(
        ExchangeCalendarFailureKind.invalidCredentials,
      ),
    );
    final ProviderContainer container = await _container(gateway);
    final ExchangeCalendarQuery year = ExchangeCalendarQuery(
      from: DateTime(2026, 1, 1),
      to: DateTime(2026, 12, 31),
    );

    await expectLater(
      container.read(exchangeCalendarEventsProvider(year).future),
      throwsA(isA<ExchangeCalendarFailure>()),
    );
    expect(gateway.calls, hasLength(1));
    expect(container.read(mailDirectoryAuthLockProvider), isTrue);

    container.invalidate(exchangeCalendarEventsProvider(year));
    await expectLater(
      container.read(exchangeCalendarEventsProvider(year).future),
      throwsA(isA<ExchangeCalendarFailure>()),
    );
    expect(gateway.calls, hasLength(1), reason: 'no further failed login');
  });

  test('never logs in once the mail password was rejected', () async {
    final _RecordingGateway gateway = _RecordingGateway();
    final ProviderContainer container = await _container(gateway);
    container
        .read(mailCredentialsRejectionProvider.notifier)
        .reject(const MailFailure(MailFailureKind.invalidCredentials));

    await expectLater(
      container.read(
        exchangeCalendarEventsProvider(
          ExchangeCalendarQuery(
            from: DateTime(2026, 10, 1),
            to: DateTime(2026, 10, 31),
          ),
        ).future,
      ),
      throwsA(
        isA<ExchangeCalendarFailure>().having(
          (ExchangeCalendarFailure e) => e.kind,
          'kind',
          ExchangeCalendarFailureKind.invalidCredentials,
        ),
      ),
    );
    expect(gateway.calls, isEmpty);
  });

  test('a late EWS result cannot survive mail sign-out', () async {
    final Completer<List<ExchangeCalendarEvent>> pending =
        Completer<List<ExchangeCalendarEvent>>();
    final _RecordingGateway gateway = _RecordingGateway(pending: pending);
    final ProviderContainer container = await _container(gateway);
    final Future<List<ExchangeCalendarEvent>> read = container.read(
      exchangeCalendarEventsProvider(
        ExchangeCalendarQuery(
          from: DateTime(2026, 10, 1),
          to: DateTime(2026, 10, 31),
        ),
      ).future,
    );
    await Future<void>.delayed(Duration.zero);

    await container.read(mailAccountControllerProvider.notifier).signOut();
    pending.complete(const <ExchangeCalendarEvent>[]);

    await expectLater(read, throwsA(isA<ExchangeCalendarFailure>()));
  });
}

Future<ProviderContainer> _pumpAppSyncHost(
  WidgetTester tester,
  _RecordingGateway gateway,
) async {
  final InMemoryMailCredentialStore credentials = InMemoryMailCredentialStore();
  await credentials.write(_credentials);
  final ProviderContainer container = ProviderContainer.test(
    overrides: <Override>[
      keyValueStoreProvider.overrideWithValue(
        InMemoryKeyValueStore(<String, Object>{
          PreferenceKeys.mailExchangeCalendarEnabled: 1,
        }),
      ),
      apiClientProvider.overrideWithValue(
        fakeApiClient(
          FakeHttpAdapter((_) => FakeHttpResponse(envelope(<Object>[]))),
        ),
      ),
      contentCacheProvider.overrideWithValue(
        SafeContentCache(MemoryContentCache()),
      ),
      calendarClockProvider.overrideWithValue(
        _TestClock(tester.binding.clock.now),
      ),
      mailCredentialStoreProvider.overrideWithValue(credentials),
      mailGatewayProvider.overrideWithValue(FakeMailGateway()),
      exchangeCalendarGatewayProvider.overrideWithValue(gateway),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const AppSyncHost(child: SizedBox.shrink()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

class _TestClock implements Clock {
  const _TestClock(this._now);

  final DateTime Function() _now;

  @override
  DateTime now() => _now();
}
