// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The foreground asks the native runner for a new-mail check with every
/// mail refresh. Once the server rejected the stored password, each such
/// check would be one more failed login at the central university account.
library;

import 'package:campus_koethen/app/app_sync_host.dart';
import 'package:campus_koethen/core/cache/cache_providers.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/mail/application/mail_providers.dart';
import 'package:campus_koethen/features/mail/application/mail_sync_controller.dart';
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

void main() {
  late List<String> checks;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    checks = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_runner, (MethodCall call) async {
          if (call.method == 'check') checks.add(call.method);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_runner, null);
  });

  testWidgets('a rejected password asks for no background check', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = await _pumpHost(
      tester,
      FakeMailGateway(
        fetchInboxError: const MailFailure(MailFailureKind.invalidCredentials),
      ),
    );
    expect(container.read(mailCredentialsRejectionProvider), isNotNull);
    expect(checks, isEmpty);

    await tester.pump(const Duration(minutes: 10));
    await tester.pumpAndSettle();
    expect(checks, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a mailbox that let the app in is checked after its sync', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = await _pumpHost(
      tester,
      FakeMailGateway(),
    );
    expect(container.read(mailCredentialsRejectionProvider), isNull);
    expect(checks, isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<ProviderContainer> _pumpHost(
  WidgetTester tester,
  FakeMailGateway gateway,
) async {
  final InMemoryMailCredentialStore credentials = InMemoryMailCredentialStore();
  await credentials.write(_credentials);
  final ProviderContainer container = ProviderContainer.test(
    overrides: <Override>[
      keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
      apiClientProvider.overrideWithValue(
        fakeApiClient(
          FakeHttpAdapter((_) => FakeHttpResponse(envelope(<Object>[]))),
        ),
      ),
      contentCacheProvider.overrideWithValue(
        SafeContentCache(MemoryContentCache()),
      ),
      mailCredentialStoreProvider.overrideWithValue(credentials),
      mailGatewayProvider.overrideWithValue(gateway),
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
