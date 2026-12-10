// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:campus_koethen/core/background/background_refresh.dart';
import 'package:campus_koethen/core/documents/document_share_service.dart';
import 'package:campus_koethen/core/documents/temporary_copies.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/community/application/chat_appearance_controller.dart';
import 'package:campus_koethen/features/community/application/community_controllers.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/application/talk_account_controller.dart';
import 'package:campus_koethen/features/community/application/talk_status_controller.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_account_controller.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_providers.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:campus_koethen/features/notifications/application/notification_providers.dart';
import 'package:campus_koethen/features/notifications/domain/notification_category.dart';
import 'package:flutter/services.dart' show MethodCall;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_nextcloud.dart';
import '../../support/fake_notification_gateway.dart';
import '../../support/fake_talk.dart';

class _Launcher implements NextcloudLoginLauncher {
  _Launcher(this.result);
  final bool result;
  final List<Uri> opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late InMemoryNextcloudCredentialStore talkStore;
  late InMemoryNextcloudCredentialStore filesStore;
  late FakeNextcloudGateway gateway;
  late InMemoryTalkLocalStore local;
  late InMemoryTalkPhotoStore photos;
  late _Launcher launcher;
  late FakeNotificationGateway notifications;
  late int shareCleanups;
  late int tempCleanups;

  setUp(() {
    shareCleanups = 0;
    tempCleanups = 0;
    notifications = FakeNotificationGateway();
    talkStore = InMemoryNextcloudCredentialStore();
    filesStore = InMemoryNextcloudCredentialStore();
    gateway = FakeNextcloudGateway()..loginCredential = demoTalkCredential;
    local = InMemoryTalkLocalStore();
    photos = InMemoryTalkPhotoStore();
    launcher = _Launcher(true);
  });

  ProviderContainer container() {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        talkCredentialStoreProvider.overrideWithValue(talkStore),
        talkLoginGatewayProvider.overrideWithValue(gateway),
        talkLocalStoreProvider.overrideWithValue(local),
        talkPhotoStoreProvider.overrideWithValue(photos),
        nextcloudCredentialStoreProvider.overrideWithValue(filesStore),
        nextcloudLoginLauncherProvider.overrideWithValue(launcher),
        notificationGatewayProvider.overrideWithValue(notifications),
        sharedDocumentCopiesCleanerProvider.overrideWithValue(
          () async => shareCleanups++,
        ),
        temporaryPlaintextCopiesCleanerProvider.overrideWithValue(
          () async => tempCleanups++,
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('login opens the browser and stores only in the Talk store', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bool deliveryEnabled = false;
    messenger.setMockMethodCallHandler(backgroundRefreshChannel, (call) async {
      expect(call.method, 'setTalkNotificationDelivery');
      expect(call.arguments, isTrue);
      expect(talkStore.value, demoTalkCredential);
      deliveryEnabled = true;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(backgroundRefreshChannel, null),
    );

    final ProviderContainer c = container();
    expect(await c.read(talkAccountControllerProvider.future), isNull);
    await c.read(talkAccountControllerProvider.notifier).connect();
    expect(deliveryEnabled, isTrue);
    expect(launcher.opened.single.host, 'cloud.hs-anhalt.de');
    expect(talkStore.value, demoTalkCredential);
    expect(filesStore.value, isNull);
    final NextcloudAccount? account = c
        .read(talkAccountControllerProvider)
        .value;
    expect(account?.userId, 'demo-user');
    expect(c.read(talkSessionGenerationProvider), 1);
  });

  test(
    'after a storage read failure, retry reads again without login',
    () async {
      talkStore.failingReads = 1;
      final ProviderContainer c = container();
      await expectLater(
        c.read(talkAccountControllerProvider.future),
        throwsA(const TalkFailure(TalkFailureKind.secureStorageUnavailable)),
      );
      final TalkAccountController controller = c.read(
        talkAccountControllerProvider.notifier,
      );
      expect(controller.retryReadsStorage, isTrue);

      await controller.retry();

      expect(c.read(talkAccountControllerProvider).hasError, isFalse);
      expect(c.read(talkAccountControllerProvider).value, isNull);
      expect(launcher.opened, isEmpty);
    },
  );

  test('after a failed login, retry signs in again', () async {
    launcher = _Launcher(false);
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);
    final TalkAccountController controller = c.read(
      talkAccountControllerProvider.notifier,
    );
    await controller.connect();
    expect(controller.retryReadsStorage, isFalse);

    await controller.retry();

    expect(launcher.opened, hasLength(2));
  });

  test('a browser that does not open is a classified failure', () async {
    launcher = _Launcher(false);
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);
    await c.read(talkAccountControllerProvider.notifier).connect();
    final Object? error = c.read(talkAccountControllerProvider).error;
    expect(error, const TalkFailure(TalkFailureKind.browserLaunchFailed));
    expect(talkStore.value, isNull);
  });

  test('canceling keeps the previous state', () async {
    gateway.loginCredential = null;
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);
    final TalkAccountController controller = c.read(
      talkAccountControllerProvider.notifier,
    );
    final Future<void> pending = controller.connect();
    controller.cancelPendingLogin();
    await pending;
    expect(c.read(talkAccountControllerProvider).value, isNull);
    expect(talkStore.value, isNull);
  });

  test('logout revokes, wipes the local data and the credential', () async {
    talkStore.value = demoTalkCredential;
    local.rooms = <Never>[];
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);
    await c.read(talkAccountControllerProvider.notifier).disconnect();
    expect(gateway.revokeCalls, 1);
    expect(local.wipes, 1);
    expect(photos.wipes, 1);
    expect(talkStore.value, isNull);
    expect(c.read(talkAccountControllerProvider).value, isNull);
  });

  test(
    'logout closes native delivery and drains accepted hints before cleanup',
    () async {
      talkStore.value = demoTalkCredential;
      final closing = Completer<void>();
      final close = Completer<void>();
      final draining = Completer<void>();
      final drain = Completer<void>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(backgroundRefreshChannel, (
        MethodCall call,
      ) async {
        switch (call.method) {
          case 'setTalkNotificationDelivery':
            expect(call.arguments, isFalse);
            closing.complete();
            await close.future;
          case 'drainTalkNotificationDelivery':
            draining.complete();
            await drain.future;
        }
        return null;
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(backgroundRefreshChannel, null),
      );

      final ProviderContainer c = container();
      await c.read(talkAccountControllerProvider.future);
      final logout = c
          .read(talkAccountControllerProvider.notifier)
          .disconnect();
      await closing.future.timeout(const Duration(seconds: 2));
      expect(gateway.revokeCalls, 0);

      close.complete();
      await draining.future.timeout(const Duration(seconds: 2));
      expect(notifications.removedDelivered, isEmpty);

      drain.complete();
      await logout;
      expect(notifications.removedDelivered, [
        NotificationCategory.talkMessage,
      ]);
      expect(talkStore.value, isNull);
    },
  );

  test(
    'logout removes the Talk hints still in the notification centre',
    () async {
      talkStore.value = demoTalkCredential;
      final ProviderContainer c = container();
      await c.read(talkAccountControllerProvider.future);
      await c.read(talkAccountControllerProvider.notifier).disconnect();
      // Only Talk's own: a mail or grade hint belongs to another session.
      expect(notifications.removedDelivered, <NotificationCategory>[
        NotificationCategory.talkMessage,
      ]);
    },
  );

  // A chat file shared from the app is a plaintext copy outside the
  // encrypted stores. It stayed until the next share or app start.
  test('logout removes the copies of shared documents', () async {
    talkStore.value = demoTalkCredential;
    photos.failWipe = true;
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);

    await expectLater(
      c.read(talkAccountControllerProvider.notifier).disconnect(),
      throwsA(isA<TalkFailure>()),
    );
    expect(shareCleanups, 1);
    expect(tempCleanups, 1);
  });

  test('a photo wipe that cannot confirm is reported', () async {
    talkStore.value = demoTalkCredential;
    photos.failWipe = true;
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);
    await expectLater(
      c.read(talkAccountControllerProvider.notifier).disconnect(),
      throwsA(
        isA<TalkFailure>().having(
          (TalkFailure f) => f.kind,
          'kind',
          TalkFailureKind.cacheUnavailable,
        ),
      ),
    );
    expect(talkStore.value, isNull);
    expect(
      c.read(talkAccountControllerProvider).value,
      isNotNull,
      reason:
          'a failed wipe must not present the account as cleanly signed out',
    );
  });

  test(
    'logout awaits custom wallpaper deletion and reports a failure',
    () async {
      talkStore.value = demoTalkCredential;
      final _FailingWallpaperFiles wallpaperFiles = _FailingWallpaperFiles();
      final ProviderContainer c = ProviderContainer(
        overrides: [
          chatWallpaperFilesProvider.overrideWithValue(wallpaperFiles),
          talkCredentialStoreProvider.overrideWithValue(talkStore),
          talkLoginGatewayProvider.overrideWithValue(gateway),
          talkLocalStoreProvider.overrideWithValue(local),
          talkPhotoStoreProvider.overrideWithValue(photos),
          nextcloudCredentialStoreProvider.overrideWithValue(filesStore),
          nextcloudLoginLauncherProvider.overrideWithValue(launcher),
          notificationGatewayProvider.overrideWithValue(notifications),
          sharedDocumentCopiesCleanerProvider.overrideWithValue(() async {}),
          temporaryPlaintextCopiesCleanerProvider.overrideWithValue(
            () async {},
          ),
        ],
      );
      addTearDown(c.dispose);
      await c.read(talkAccountControllerProvider.future);

      await expectLater(
        c.read(talkAccountControllerProvider.notifier).disconnect(),
        throwsA(
          isA<TalkFailure>().having(
            (TalkFailure f) => f.kind,
            'kind',
            TalkFailureKind.cacheUnavailable,
          ),
        ),
      );
      expect(wallpaperFiles.keepOnlyCalls, 1);
      expect(c.read(talkAccountControllerProvider).value, isNotNull);
    },
  );

  test('logout wipes locally even when the server is unreachable', () async {
    talkStore.value = demoTalkCredential;
    gateway.revokeError = const NextcloudFailure(
      NextcloudFailureKind.networkUnavailable,
    );
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);
    await c.read(talkAccountControllerProvider.notifier).disconnect();
    expect(local.wipes, 1);
    expect(talkStore.clears, 1);
  });

  test('logout of Talk leaves the file explorer login alone', () async {
    talkStore.value = demoTalkCredential;
    filesStore.value = demoTalkCredential;
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);
    await c.read(talkAccountControllerProvider.notifier).disconnect();
    expect(filesStore.value, isNotNull);
  });

  test('a login first removes chats a failed logout left behind', () async {
    // A logout whose wipe failed: the credential is gone, the chats are not.
    local.rooms = <TalkRoom>[demoRoom('demoold1', 'Alt')];
    photos.photos['/Talk/alt.jpg'] = Uint8List(1);
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);

    await c.read(talkAccountControllerProvider.notifier).connect();

    expect(local.wipes, 1);
    expect(local.rooms, isNull);
    expect(photos.photos, isEmpty);
    expect(talkStore.value, demoTalkCredential);
    expect(c.read(talkAccountControllerProvider).value, isNotNull);
  });

  test('a login whose leftover wipe cannot confirm does not start', () async {
    local.rooms = <TalkRoom>[demoRoom('demoold1', 'Alt')];
    local.failWipe = true;
    final ProviderContainer c = container();
    await c.read(talkAccountControllerProvider.future);

    await c.read(talkAccountControllerProvider.notifier).connect();

    expect(
      c.read(talkAccountControllerProvider).error,
      const TalkFailure(TalkFailureKind.cacheUnavailable),
    );
    expect(launcher.opened, isEmpty);
    expect(talkStore.value, isNull);
  });

  test(
    'the chats and status of an account that signed out do not surface under '
    'the next one',
    () async {
      // Riverpod hands a value on through a reload and its error. On a shared
      // device the next person must not see the previous person's chats.
      final FakeTalkApi api = FakeTalkApi()
        ..caps = TalkCapabilities(
          features: demoTalkCapabilities.features,
          hasUserStatus: true,
        )
        ..own = <TalkRoom>[demoRoom('demo0001', 'Demo Konto A')]
        ..status = const TalkUserStatus(
          presence: TalkPresence.online,
          message: 'Demo Status A',
        );
      talkStore.value = demoTalkCredential;
      final ProviderContainer c = ProviderContainer(
        overrides: [
          talkCredentialStoreProvider.overrideWithValue(talkStore),
          talkLoginGatewayProvider.overrideWithValue(gateway),
          talkLocalStoreProvider.overrideWithValue(local),
          talkPhotoStoreProvider.overrideWithValue(photos),
          talkApiProvider.overrideWithValue(api),
          nextcloudCredentialStoreProvider.overrideWithValue(filesStore),
          nextcloudLoginLauncherProvider.overrideWithValue(launcher),
          notificationGatewayProvider.overrideWithValue(notifications),
        ],
      );
      addTearDown(c.dispose);
      c.listen(talkRoomsControllerProvider, (_, _) {});
      c.listen(talkOwnStatusProvider, (_, _) {});
      await c.read(talkAccountControllerProvider.future);
      await c.read(talkRoomsControllerProvider.future);
      await c.read(talkOwnStatusProvider.future);

      void expectNothingOfAccountA(String moment) {
        expect(
          c.read(talkRoomsControllerProvider).value?.rooms.map((r) => r.token),
          isNot(contains('demo0001')),
          reason: moment,
        );
        expect(
          c.read(talkOwnStatusProvider).value?.message,
          isNot('Demo Status A'),
          reason: moment,
        );
      }

      await c.read(talkAccountControllerProvider.notifier).disconnect();
      expectNothingOfAccountA('signed out');

      api
        ..own = <TalkRoom>[demoRoom('demo0002', 'Demo Konto B')]
        ..status = TalkUserStatus.none;
      await c.read(talkAccountControllerProvider.notifier).connect();
      expectNothingOfAccountA('while the next account loads');

      expect(
        (await c.read(talkRoomsControllerProvider.future)).rooms.single.token,
        'demo0002',
      );
    },
  );

  test('logout clears a custom global chat wallpaper preference and deletes custom wallpaper files', () async {
    final InMemoryKeyValueStore prefs = InMemoryKeyValueStore();
    final FakeChatWallpaperFiles wallpaperFiles = FakeChatWallpaperFiles();
    final String id = await wallpaperFiles.save(
      Uint8List.fromList(<int>[1, 2, 3]),
    );
    await prefs.setString(
      PreferenceKeys.chatsWallpaper,
      CustomWallpaper(id).storageValue,
    );
    talkStore.value = demoTalkCredential;
    final ProviderContainer c = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(prefs),
        chatWallpaperFilesProvider.overrideWithValue(wallpaperFiles),
        talkCredentialStoreProvider.overrideWithValue(talkStore),
        talkLoginGatewayProvider.overrideWithValue(gateway),
        talkLocalStoreProvider.overrideWithValue(local),
        talkPhotoStoreProvider.overrideWithValue(photos),
        nextcloudCredentialStoreProvider.overrideWithValue(filesStore),
        nextcloudLoginLauncherProvider.overrideWithValue(launcher),
        notificationGatewayProvider.overrideWithValue(notifications),
        sharedDocumentCopiesCleanerProvider.overrideWithValue(() async {}),
      ],
    );
    addTearDown(c.dispose);
    await c.read(talkAccountControllerProvider.future);
    expect(c.read(chatAppearanceProvider).look.wallpaper, CustomWallpaper(id));

    await c.read(talkAccountControllerProvider.notifier).disconnect();

    expect(prefs.getString(PreferenceKeys.chatsWallpaper), isNull);
    expect(c.read(chatAppearanceProvider).look.wallpaper, const NoWallpaper());
    expect(wallpaperFiles.saved, isEmpty);
  });

  test(
    'disconnect waits for an in-flight connect credential write and wipes it',
    () async {
      final _GatedTalkCredentialStore gatedStore = _GatedTalkCredentialStore();
      talkStore = gatedStore;
      final ProviderContainer c = container();
      await c.read(talkAccountControllerProvider.future);

      gatedStore.gateNextWrite = true;
      final Future<void> connecting = c
          .read(talkAccountControllerProvider.notifier)
          .connect();
      await gatedStore.writeStarted.future;

      var disconnectFinished = false;
      final Future<void> disconnecting = c
          .read(talkAccountControllerProvider.notifier)
          .disconnect()
          .then((_) => disconnectFinished = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        disconnectFinished,
        isFalse,
        reason:
            'disconnect must wait for the in-flight connect write to finish',
      );

      gatedStore.writeGate.complete();
      await Future.wait(<Future<void>>[connecting, disconnecting]);

      expect(
        gatedStore.value,
        isNull,
        reason: 'credential written mid-disconnect must never survive',
      );
      expect(c.read(talkAccountControllerProvider).value, isNull);
    },
  );
}

class _GatedTalkCredentialStore extends InMemoryNextcloudCredentialStore {
  final Completer<void> writeStarted = Completer<void>();
  final Completer<void> writeGate = Completer<void>();
  bool gateNextWrite = false;

  @override
  Future<void> write(NextcloudCredential credential) async {
    if (gateNextWrite) {
      gateNextWrite = false;
      if (!writeStarted.isCompleted) writeStarted.complete();
      await writeGate.future;
    }
    await super.write(credential);
  }
}

class _FailingWallpaperFiles extends FakeChatWallpaperFiles {
  int keepOnlyCalls = 0;

  @override
  Future<void> keepOnly(Set<String> ids) async {
    keepOnlyCalls++;
    throw StateError('disk error');
  }
}
