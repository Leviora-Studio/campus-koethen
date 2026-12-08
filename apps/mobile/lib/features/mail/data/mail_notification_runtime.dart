// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/locale/locale_mode.dart';
import '../../../core/prefs/key_value_store.dart';
import '../../../core/prefs/preference_keys.dart';
import '../../../core/security/app_secure_storage.dart';
import '../../../l10n/l10n.dart';
import '../../notifications/data/local_notification_gateway.dart';
import '../../notifications/domain/notification_category.dart';
import '../../notifications/domain/notification_gateway.dart';
import '../../notifications/domain/planned_notification.dart';
import '../domain/hsa_mail_profile.dart';
import '../domain/mail_credentials.dart';
import '../domain/mail_notification_check.dart';
import 'enough_mail_gateway.dart';
import 'mail_local_data_coordinator.dart';
import 'mail_login_rejection_marker.dart';
import 'secure_mail_credential_store.dart';

const MethodChannel mailNotificationsChannel = MethodChannel(
  'campus_koethen/mail_notifications',
);

NotificationChannelSpec newMailChannel(AppLocalizations l10n) =>
    NotificationChannelSpec(
      category: NotificationCategory.newMail,
      name: l10n.notificationChannelNewMailName,
      description: l10n.notificationsCategoryNewMailSubtitle,
    );

/// Foreground and OS-triggered checks share a single native runner.
Future<void> configureMailNotifications(bool enabled) =>
    _invoke('configure', enabled);

Future<void> drainMailNotificationDelivery() => _invoke('drainDelivery');

Future<void> requestMailNotificationCheck() => _invoke('check');

Future<void> _invoke(String method, [Object? argument]) async {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return;
  }
  try {
    await mailNotificationsChannel.invokeMethod<void>(method, argument);
  } on MissingPluginException {
    // The native runner is absent in widget tests.
  } on PlatformException {
    // Native scheduling failures do not affect foreground mail.
  } on FlutterError {
    // Pure Dart unit tests without an initialized ServicesBinding.
  }
}

/// Runs on a headless Flutter engine. It never opens the inbox Hive cache or
/// starts the campus app. Only the UID checkpoint is stored by this worker.
Future<void> runMailNotificationCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  bool success = false;
  try {
    final String? generation = await mailNotificationsChannel
        .invokeMethod<String>('begin');
    if (generation != null) await _check(generation);
    success = true;
  } catch (_) {
    // IMAP paths, credentials and platform exception text stay private.
  } finally {
    await mailNotificationsChannel.invokeMethod<void>('finish', success);
  }
}

Future<void> _check(String generation) async {
  final SharedPreferencesStore preferences = await SharedPreferencesStore.open(
    reload: true,
  );
  if (preferences.getInt(PreferenceKeys.notificationsOptedIn) != 1 ||
      (preferences
              .getStringList(PreferenceKeys.notificationCategoriesDisabled)
              ?.contains(NotificationCategory.newMail.storageValue) ??
          false)) {
    return;
  }

  final storage = appSecureStorage();
  final SecureMailWipeIntentStore wipeIntent = SecureMailWipeIntentStore(
    storage,
  );
  final SecureMailCredentialStore accounts = SecureMailCredentialStore(storage);
  if (await wipeIntent.isPending()) return;
  final MailCredentials? credentials = await accounts.read();
  if (credentials == null) return;

  final LocalNotificationGateway notifications = LocalNotificationGateway();
  if (!(await notifications.permissionStatus()).allowsDelivery) return;
  if ((await notifications.mutedCategories()).contains(
    NotificationCategory.newMail,
  )) {
    return;
  }
  final AppLocalizations strings = await AppLocalizations.delegate.load(
    LocaleMode.fromStorage(preferences.getString(PreferenceKeys.localeMode))
        .locale,
  );
  await notifications.ensureChannels(<NotificationChannelSpec>[
    newMailChannel(strings),
  ]);

  final EnoughMailGateway mail = EnoughMailGateway(const HsaMailProfile());
  const String cursorKey = SecureMailCredentialStore.notificationCursorKey;
  // A password the server rejected is not sent again by this check: every
  // run would be one more failed login at the central account.
  await MailLoginRejectionMarker(storage).guard(
    credentials,
    () => checkMailNotifications(
      readCursor: () async {
        final String? raw = await storage.read(key: cursorKey);
        final List<String>? parts = raw?.split(':');
        if (parts == null || parts.length != 3 || parts.first != generation) {
          return null;
        }
        final int? validity = int.tryParse(parts[1]);
        final int? uid = int.tryParse(parts[2]);
        if (validity == null ||
            validity < 1 ||
            validity > 0xffffffff ||
            uid == null ||
            uid < 0 ||
            uid > 0xffffffff) {
          return null;
        }
        return (uidValidity: validity, lastUid: uid);
      },
      readInbox: (MailNotificationCursor? cursor) =>
          mail.fetchInboxChanges(credentials, cursor),
      isCurrent: () async =>
          !await wipeIntent.isPending() &&
          await storage.read(key: SecureMailCredentialStore.emailKey) ==
              credentials.emailAddress &&
          (await mailNotificationsChannel.invokeMethod<bool>(
                'isCurrent',
                generation,
              ) ??
              false),
      saveCursor: (MailNotificationCursor cursor) => storage.write(
        key: cursorKey,
        value: '$generation:${cursor.uidValidity}:${cursor.lastUid}',
      ),
      notify: (MailNotificationCursor cursor) {
        // Reserve the negative range for mail. Offset the UID by mailbox epoch
        // so switching accounts or resetting UIDVALIDITY does not reuse its IDs.
        final int offset = notificationSystemId(
          '$generation:${cursor.uidValidity}',
        );
        final int id = -1 - ((offset + cursor.lastUid) & 0x7fffffff);
        return notifications.showNewMail(
          id: id,
          title: strings.notificationNewMailTitle,
        );
      },
    ),
  );
}
