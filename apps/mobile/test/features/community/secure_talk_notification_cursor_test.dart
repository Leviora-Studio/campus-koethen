// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/data/secure_talk_notification_cursor.dart';
import 'package:campus_koethen/features/nextcloud/data/secure_nextcloud_credential_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FlutterSecureStorage storage;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    storage = const FlutterSecureStorage();
  });

  test(
    'nothing remembered yet reads as null, so the run is a baseline',
    () async {
      expect(await SecureTalkNotificationCursor(storage).read(), isNull);
    },
  );

  test('remembers the shown ids in the keychain, newest last', () async {
    await SecureTalkNotificationCursor(storage).write(<int>[1, 2, 3]);

    expect(await SecureTalkNotificationCursor(storage).read(), <int>[1, 2, 3]);
    expect(
      await storage.read(
        key: SecureNextcloudCredentialStore.talkNotificationsSeenKey,
      ),
      isNotNull,
    );
  });

  test('keeps at most the newest maxIds ids', () async {
    final SecureTalkNotificationCursor cursor = SecureTalkNotificationCursor(
      storage,
    );
    await cursor.write(<int>[
      for (int i = 0; i < SecureTalkNotificationCursor.maxIds + 1; i++) i,
    ]);

    final List<int> ids = (await cursor.read())!;
    expect(ids, hasLength(SecureTalkNotificationCursor.maxIds));
    expect(ids.first, 1);
  });

  test('an unreadable value reads as null instead of guessing', () async {
    await storage.write(
      key: SecureNextcloudCredentialStore.talkNotificationsSeenKey,
      value: '1,x,3',
    );

    expect(await SecureTalkNotificationCursor(storage).read(), isNull);
  });

  test('signing out of Talk deletes the remembered ids too', () async {
    await SecureTalkNotificationCursor(storage).write(<int>[7]);

    await SecureNextcloudCredentialStore.talk(storage).clear();

    expect(await SecureTalkNotificationCursor(storage).read(), isNull);
  });

  test('signing out of the file explorer leaves Talk\'s ids alone', () async {
    await SecureTalkNotificationCursor(storage).write(<int>[7]);

    await SecureNextcloudCredentialStore(storage).clear();

    expect(await SecureTalkNotificationCursor(storage).read(), <int>[7]);
  });
}
