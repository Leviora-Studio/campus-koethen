// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/documents/document_share_service.dart';
import '../../../core/documents/temporary_copies.dart';
import '../../../core/prefs/key_value_store.dart';
import '../../../core/prefs/preference_keys.dart';
import '../../../core/prefs/settings_controller.dart';
import '../../nextcloud/application/nextcloud_account_controller.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import '../../nextcloud/domain/nextcloud_gateway.dart';
import '../../notifications/application/notification_providers.dart';
import '../../notifications/domain/notification_category.dart';
import '../../university_account/application/university_service_connector.dart';
import '../data/talk_notification_session.dart';
import '../domain/chat_look.dart';
import '../domain/talk_failure.dart';
import 'chat_appearance_controller.dart';
import 'community_controllers.dart';
import 'community_providers.dart';
import 'talk_status_controller.dart';

/// Login and logout of the community groups (`docs/community-groups.md`
/// § 6.2): Login Flow v2 in the system browser, the issued app password only
/// in the keychain/keystore, logout revokes it and wipes every local datum.
class TalkAccountController extends AsyncNotifier<NextcloudAccount?> {
  Completer<void>? _cancellation;
  Future<void>? _connecting;
  Future<void>? _disconnection;
  NextcloudAccount? _before;
  int _generation = 0;

  bool _readFailed = false;

  bool get loginPending => _cancellation != null;

  /// Whether the current error came from reading the key store rather than
  /// from a login. Then "retry" must read again: starting a login would ask
  /// for the university sign-in although nothing is wrong with the account,
  /// and its credential could not be stored either.
  bool get retryReadsStorage => _readFailed;

  @override
  Future<NextcloudAccount?> build() async {
    _readFailed = false;
    try {
      return (await ref.read(talkCredentialStoreProvider).read())?.toAccount();
    } catch (_) {
      _readFailed = true;
      throw const TalkFailure(TalkFailureKind.secureStorageUnavailable);
    }
  }

  /// The action behind "Erneut versuchen": reads the key store again after a
  /// read failure, otherwise repeats the login.
  Future<void> retry() async {
    if (!_readFailed) return connect();
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {
      // The error is in the state; the screen shows it again.
    }
  }

  Future<void> connect() {
    if (_cancellation != null ||
        _disconnection != null ||
        state.value != null) {
      return Future<void>.value();
    }
    late final Future<void> run;
    run = _connect().whenComplete(() {
      if (identical(_connecting, run)) _connecting = null;
    });
    _connecting = run;
    return run;
  }

  Future<void> _connect() async {
    _readFailed = false;
    final int generation = ++_generation;
    final Completer<void> cancellation = Completer<void>();
    _cancellation = cancellation;
    _before = state.value;
    state = const AsyncLoading<NextcloudAccount?>();
    bool stale() => generation != _generation || cancellation.isCompleted;
    try {
      await ref.read(universityServiceOperationGateProvider).run<void>(
        () async {
          await _wipeLeftovers();
          if (stale()) return;
          final NextcloudGateway gateway = ref.read(talkLoginGatewayProvider);
          final NextcloudLoginStart start = await gateway.startLogin();
          if (stale()) return;
          bool opened;
          try {
            opened = await ref
                .read(nextcloudLoginLauncherProvider)
                .open(start.loginUri);
          } catch (_) {
            opened = false;
          }
          if (!opened) {
            throw const TalkFailure(TalkFailureKind.browserLaunchFailed);
          }
          final NextcloudCredential credential = await gateway.completeLogin(
            start,
            canceled: cancellation.future,
          );
          if (stale()) {
            await _revokeQuietly(credential);
            return;
          }
          try {
            await ref.read(talkCredentialStoreProvider).write(credential);
          } catch (_) {
            await _revokeQuietly(credential);
            throw const TalkFailure(TalkFailureKind.secureStorageUnavailable);
          }
          if (stale()) {
            await _clearQuietly();
            await _revokeQuietly(credential);
            return;
          }
          await setTalkNotificationDelivery(true);
          if (stale()) {
            await setTalkNotificationDelivery(false);
            await _clearQuietly();
            await _revokeQuietly(credential);
            return;
          }
          _advanceSession();
          state = AsyncData<NextcloudAccount?>(credential.toAccount());
        },
      );
    } catch (error, stackTrace) {
      final TalkFailure failure = talkFailureOf(error);
      if (failure.kind == TalkFailureKind.canceled ||
          generation != _generation) {
        state = AsyncData<NextcloudAccount?>(_before);
      } else {
        state = AsyncError<NextcloudAccount?>(failure, stackTrace);
      }
    } finally {
      if (identical(_cancellation, cancellation)) {
        _cancellation = null;
        _before = null;
      }
    }
  }

  void cancelPendingLogin() {
    final Completer<void>? cancellation = _cancellation;
    if (cancellation == null) return;
    _generation++;
    if (!cancellation.isCompleted) cancellation.complete();
    state = AsyncData<NextcloudAccount?>(_before);
  }

  /// Revocation is best effort; the local wipe is mandatory and also runs
  /// when the server cannot be reached.
  Future<void> disconnect({bool cleanTemporaryCopies = true}) =>
      _disconnection ??= _disconnect(cleanTemporaryCopies: cleanTemporaryCopies)
          .whenComplete(() => _disconnection = null);

  Future<void> _disconnect({required bool cleanTemporaryCopies}) async {
    final AsyncValue<NextcloudAccount?> previousState = _cancellation != null
        ? AsyncData<NextcloudAccount?>(_before)
        : state;
    cancelPendingLogin();
    state = const AsyncLoading<NextcloudAccount?>();
    // Wait for any already-running login step (such as a credential write or
    // notification gate flip) before running the verified wipes below.
    final Future<void>? pendingConnect = _connecting;
    if (pendingConnect != null) {
      try {
        await pendingConnect;
      } catch (_) {}
    }
    state = const AsyncLoading<NextcloudAccount?>();
    await setTalkNotificationDelivery(false);
    final Future<void> notificationCleanup = _removeTalkNotifications();
    NextcloudCredential? credential;
    try {
      credential = await ref.read(talkCredentialStoreProvider).read();
    } catch (_) {
      // Still attempt the verified wipes below.
    }
    if (credential != null) await _revokeQuietly(credential);
    Object? failure;
    try {
      if (!await ref.read(talkLocalStoreProvider).wipe()) {
        failure = const TalkFailure(TalkFailureKind.cacheUnavailable);
      }
    } catch (_) {
      failure = const TalkFailure(TalkFailureKind.cacheUnavailable);
    }
    try {
      if (!await ref.read(talkPhotoStoreProvider).wipe()) {
        failure ??= const TalkFailure(TalkFailureKind.cacheUnavailable);
      }
    } catch (_) {
      failure ??= const TalkFailure(TalkFailureKind.cacheUnavailable);
    }
    try {
      await ref.read(talkCredentialStoreProvider).clear();
    } catch (_) {
      failure ??= const TalkFailure(TalkFailureKind.secureStorageUnavailable);
    }
    try {
      final KeyValueStore prefs = ref.read(keyValueStoreProvider);
      if (ChatWallpaper.fromStorage(
        prefs.getString(PreferenceKeys.chatsWallpaper),
      ) is CustomWallpaper) {
        await prefs.remove(PreferenceKeys.chatsWallpaper);
        ref.invalidate(chatAppearanceProvider);
      }
    } catch (_) {}
    _advanceSession();
    // Unencrypted custom chat wallpapers leave files outside the encrypted Talk
    // cache. Await removal and surface I/O failures instead of silently leaving
    // user photos on disk after sign-out.
    try {
      await ref.read(chatWallpaperFilesProvider).keepOnly(const <String>{});
    } on MissingPluginException {
      // Headless test environment without path_provider platform channel.
    } catch (_) {
      failure ??= const TalkFailure(TalkFailureKind.cacheUnavailable);
    }
    await notificationCleanup;
    // Chat files, camera photos and recordings leave plaintext copies in temp
    // directories. Best effort, never fails.
    unawaited(ref.read(sharedDocumentCopiesCleanerProvider)());
    if (cleanTemporaryCopies) {
      unawaited(ref.read(temporaryPlaintextCopiesCleanerProvider)());
    }
    if (failure != null) {
      if (ref.mounted) {
        state = credential != null
            ? AsyncData<NextcloudAccount?>(credential.toAccount())
            : previousState;
      }
      throw failure;
    }
    state = const AsyncData<NextcloudAccount?>(null);
  }

  Future<void> _removeTalkNotifications() async {
    // Once the gate is closed, wait for deliveries already submitted to iOS
    // before removing the category. The credential wipe runs independently.
    try {
      final gateway = ref.read(notificationGatewayProvider);
      await drainTalkNotificationDelivery();
      await gateway.removeDelivered(NotificationCategory.talkMessage);
    } catch (_) {}
  }

  /// Without an account no local Talk datum belongs to anyone: what is there
  /// was left by a logout whose wipe failed, or by a credential that was
  /// discarded as unreadable. It is removed before a login, so the next
  /// account — possibly another person's — never sees it, not even offline.
  /// A wipe that cannot confirm stops the login: retrying is safe, signing in
  /// over the old chats is not.
  Future<void> _wipeLeftovers() async {
    bool complete;
    try {
      complete = await ref.read(talkLocalStoreProvider).wipe();
      complete = await ref.read(talkPhotoStoreProvider).wipe() && complete;
    } catch (_) {
      complete = false;
    }
    if (!complete) throw const TalkFailure(TalkFailureKind.cacheUnavailable);
  }

  Future<void> _revokeQuietly(NextcloudCredential credential) async {
    try {
      await ref.read(talkLoginGatewayProvider).revoke(credential);
    } catch (_) {
      // A server outage must not keep a bearer credential on the device.
    }
  }

  Future<void> _clearQuietly() async {
    try {
      await ref.read(talkCredentialStoreProvider).clear();
    } catch (_) {}
  }

  /// Riverpod hands a provider's last value on through the reload a session
  /// change starts, and through that reload's error. The chats, sections and
  /// status of the session that ends are emptied first, so nothing of them
  /// can show up under the next account, possibly another person's.
  void _advanceSession() {
    if (ref.read(talkRoomsControllerProvider.exists)) {
      ref.read(talkRoomsControllerProvider.notifier).forgetSession();
    }
    if (ref.read(chatFoldersControllerProvider.exists)) {
      ref.read(chatFoldersControllerProvider.notifier).forgetSession();
    }
    if (ref.read(talkOwnStatusProvider.exists)) {
      ref.read(talkOwnStatusProvider.notifier).forgetSession();
    }
    ref.read(talkSessionGenerationProvider.notifier).advance();
  }
}

final AsyncNotifierProvider<TalkAccountController, NextcloudAccount?>
talkAccountControllerProvider =
    AsyncNotifierProvider<TalkAccountController, NextcloudAccount?>(
      TalkAccountController.new,
      retry: (_, _) => null,
    );
