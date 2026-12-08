// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/locale/locale_mode.dart';
import '../../../core/prefs/key_value_store.dart';
import '../../../core/prefs/preference_keys.dart';
import '../../../core/security/app_secure_storage.dart';
import '../../../l10n/l10n.dart';
import '../../nextcloud/data/secure_nextcloud_credential_store.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import '../../notifications/data/local_notification_gateway.dart';
import '../../notifications/domain/notification_category.dart';
import '../../notifications/domain/notification_gateway.dart';
import '../application/talk_notification_check.dart';
import 'secure_talk_notification_cursor.dart';
import 'talk_http_client.dart';
import 'talk_notification_session.dart';

NotificationChannelSpec talkChannel(AppLocalizations l10n) =>
    NotificationChannelSpec(
      category: NotificationCategory.talkMessage,
      name: l10n.notificationChannelTalkName,
      description: l10n.notificationChannelTalkDescription,
    );

/// The task `talk.notifications` of the generic background refresh.
///
/// Runs on a headless engine: reads the opt-in from SharedPreferences, the
/// Talk app password from the keychain/keystore (readable after first
/// unlock), asks only `cloud.hs-anhalt.de` and shows local notifications.
/// Nothing is sent anywhere else. It opens no Hive box: the app may have the
/// Talk cache open in its own isolate at the same time.
Future<void> runTalkNotificationTask() async {
  final SharedPreferencesStore preferences = await SharedPreferencesStore.open(
    reload: true,
  );
  final bool enabled =
      preferences.getInt(PreferenceKeys.notificationsOptedIn) == 1 &&
      (preferences
              .getStringList(PreferenceKeys.notificationCategoriesEnabledOptIn)
              ?.contains(NotificationCategory.talkMessage.storageValue) ??
          false);
  if (!enabled) return;
  if (!await beginTalkNotificationDelivery()) return;

  final SecureNextcloudCredentialStore credentials =
      SecureNextcloudCredentialStore.talk(appSecureStorage());
  final NextcloudCredential? credential = await credentials.read();
  if (credential == null) return;

  final LocalNotificationGateway notifications = LocalNotificationGateway();
  if (!(await notifications.permissionStatus()).allowsDelivery) return;
  if ((await notifications.mutedCategories()).contains(
    NotificationCategory.talkMessage,
  )) {
    return;
  }
  final AppLocalizations strings = await AppLocalizations.delegate.load(
    LocaleMode.fromStorage(preferences.getString(PreferenceKeys.localeMode))
        .locale,
  );
  await notifications.ensureChannels(<NotificationChannelSpec>[
    talkChannel(strings),
  ]);

  final TalkHttpClient talk = TalkHttpClient();
  await checkTalkNotifications(
    fetch: () => talk.notifications(credential),
    fetchRooms: () => talk.rooms(credential),
    seen: SecureTalkNotificationCursor(appSecureStorage()),
    // The app may sign out of Talk while this engine runs; only the account
    // this run started with counts.
    isCurrent: () async =>
        await credentials.read() == credential &&
        await isTalkNotificationDeliveryCurrent(),
    genericTitle: strings.notificationTalkGenericTitle,
    genericBody: strings.notificationTalkGenericBody,
    notify: (TalkNotificationContent content) => notifications.showTalkMessage(
      id: content.notificationId,
      title: content.title,
      body: content.body,
      token: content.token,
    ),
    withdraw: notifications.removeTalkMessage,
  );
}
