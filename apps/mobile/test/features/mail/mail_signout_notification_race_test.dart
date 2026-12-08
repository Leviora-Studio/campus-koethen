// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/mail/application/mail_account_controller.dart';
import 'package:campus_koethen/features/mail/application/mail_providers.dart';
import 'package:campus_koethen/features/mail/data/mail_cache.dart';
import 'package:campus_koethen/features/mail/data/mail_local_data_coordinator.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/notifications/application/notification_providers.dart';
import 'package:campus_koethen/features/notifications/domain/notification_category.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_mail.dart';
import '../../support/fake_notification_gateway.dart';

const MethodChannel _mailNotificationsChannel = MethodChannel(
  'campus_koethen/mail_notifications',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('signOut disables native mail notifications before wiping credentials and clears delivered alerts', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final List<String> events = <String>[];
    final FakeNotificationGateway notifications = FakeNotificationGateway();
    final InMemoryMailCredentialStore credentials =
        InMemoryMailCredentialStore();
    await credentials.write(
      const MailCredentials(
        emailAddress: 'demo@hs-anhalt.de',
        password: 'demo-password',
      ),
    );
    final MemoryMailWipeIntentStore wipeIntent = MemoryMailWipeIntentStore();
    final MailLocalDataCoordinator coordinator = MailLocalDataCoordinator(
      credentials: _RecordingMailCredentialStore(credentials, () {
        events.add('wipe-credentials');
      }),
      cache: MemoryMailCache(),
      wipeIntent: wipeIntent,
    );

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_mailNotificationsChannel, (
      MethodCall call,
    ) async {
      events.add('${call.method}:${call.arguments}');
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(_mailNotificationsChannel, null);
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        keyValueStoreProvider.overrideWithValue(InMemoryKeyValueStore()),
        mailGatewayProvider.overrideWithValue(FakeMailGateway()),
        mailLocalDataCoordinatorProvider.overrideWithValue(coordinator),
        notificationGatewayProvider.overrideWithValue(notifications),
      ],
    );
    addTearDown(container.dispose);

    await container.read(mailAccountControllerProvider.future);
    await container.read(mailAccountControllerProvider.notifier).signOut();

    expect(events.indexOf('configure:false'), greaterThanOrEqualTo(0));
    expect(
      events.indexOf('configure:false'),
      lessThan(events.indexOf('wipe-credentials')),
      reason: 'native background check must be stopped before wipe starts',
    );
    expect(events, contains('drainDelivery:null'));
    expect(notifications.removedDelivered, <NotificationCategory>[
      NotificationCategory.newMail,
    ]);
  });
}

class _RecordingMailCredentialStore extends InMemoryMailCredentialStore {
  _RecordingMailCredentialStore(this._inner, this._onClear);

  final InMemoryMailCredentialStore _inner;
  final void Function() _onClear;

  @override
  Future<MailCredentials?> read() => _inner.read();

  @override
  Future<void> write(MailCredentials credentials) => _inner.write(credentials);

  @override
  Future<void> clear() {
    _onClear();
    return _inner.clear();
  }
}
