// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// At a cold start the inbox sync, the live connection and the Exchange
/// calendar each log in to the central university account. They used to do
/// so at the same moment, so a changed password cost three failed attempts
/// at once, and failed attempts can lock the account.
library;

import 'dart:async';

import 'package:campus_koethen/app/app_sync_host.dart';
import 'package:campus_koethen/core/cache/cache_providers.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/mail/application/exchange_calendar_providers.dart';
import 'package:campus_koethen/features/mail/application/mail_providers.dart';
import 'package:campus_koethen/features/mail/application/mail_sync_controller.dart';
import 'package:campus_koethen/features/mail/domain/exchange_calendar_event.dart';
import 'package:campus_koethen/features/mail/domain/exchange_calendar_gateway.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_failure.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_http_adapter.dart';
import '../support/fake_mail.dart';

const MailCredentials _credentials = MailCredentials(
  emailAddress: 'demo.student@example.test',
  password: 'demo-password',
);

const MethodChannel _runner = MethodChannel(
  'campus_koethen/mail_notifications',
);

class _CountingExchange implements ExchangeCalendarGateway {
  int calls = 0;

  @override
  Future<List<ExchangeCalendarEvent>> fetchEvents(
    MailCredentials credentials, {
    required DateTime from,
    required DateTime to,
  }) async {
    calls++;
    return const <ExchangeCalendarEvent>[];
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_runner, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_runner, null);
  });

  testWidgets('the live connection and Exchange wait for the inbox sync', (
    WidgetTester tester,
  ) async {
    final Completer<void> inbox = Completer<void>();
    final FakeMailGateway mail = FakeMailGateway(fetchHeadersGate: inbox);
    final _CountingExchange exchange = _CountingExchange();

    await _pumpHost(tester, mail, exchange);
    expect(mail.watchInboxCalls, 0);
    expect(exchange.calls, 0);

    inbox.complete();
    await tester.pumpAndSettle();
    expect(mail.watchInboxCalls, 1);
    expect(exchange.calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a rejected password costs one failed login, not three', (
    WidgetTester tester,
  ) async {
    final FakeMailGateway mail = FakeMailGateway(
      fetchInboxError: const MailFailure(MailFailureKind.invalidCredentials),
    );
    final _CountingExchange exchange = _CountingExchange();

    final ProviderContainer container = await _pumpHost(tester, mail, exchange);
    expect(container.read(mailCredentialsRejectionProvider), isNotNull);
    expect(mail.watchInboxCalls, 0);
    expect(exchange.calls, 0);

    // Neither tries on its own later, nor after the app comes back.
    await tester.pump(const Duration(minutes: 11));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(mail.watchInboxCalls, 0);
    expect(exchange.calls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an offline start connects once a later sync gets through', (
    WidgetTester tester,
  ) async {
    final FakeMailGateway mail = FakeMailGateway(
      fetchInboxError: const MailFailure(MailFailureKind.network),
    );
    final _CountingExchange exchange = _CountingExchange();

    final ProviderContainer container = await _pumpHost(tester, mail, exchange);
    expect(mail.watchInboxCalls, 0);
    expect(exchange.calls, 0);

    mail.fetchInboxError = null;
    // A pull to refresh, the next scheduled sync being ten minutes away.
    await container
        .read(mailSyncControllerProvider.notifier)
        .syncNow(userInitiated: true);
    await tester.pumpAndSettle();
    expect(mail.watchInboxCalls, 1);
    expect(exchange.calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<ProviderContainer> _pumpHost(
  WidgetTester tester,
  FakeMailGateway mail,
  ExchangeCalendarGateway exchange,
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
      mailCredentialStoreProvider.overrideWithValue(credentials),
      mailGatewayProvider.overrideWithValue(mail),
      exchangeCalendarGatewayProvider.overrideWithValue(exchange),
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
