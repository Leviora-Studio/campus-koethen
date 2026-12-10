// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_account_controller.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_providers.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_entry.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_gateway.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_nextcloud.dart';

const NextcloudCredential _credential = NextcloudCredential(
  server: 'https://cloud.hs-anhalt.de',
  loginName: 'student',
  userId: 'dav-user',
  appPassword: 'secret',
);

void main() {
  test(
    'browser login persists credential but exposes only public account',
    () async {
      final _MemoryStore store = _MemoryStore();
      final _Gateway gateway = _Gateway();
      final ProviderContainer container = _container(store, gateway);
      addTearDown(container.dispose);
      await container.read(nextcloudAccountControllerProvider.future);

      await container
          .read(nextcloudAccountControllerProvider.notifier)
          .connect();

      expect(store.value, _credential);
      expect(
        container.read(nextcloudAccountControllerProvider).value,
        _credential.toAccount(),
      );
      expect(gateway.launched, isTrue);
    },
  );

  test(
    'browser reconnect replaces the credential and revokes the old token',
    () async {
      const previous = NextcloudCredential(
        server: 'https://cloud.hs-anhalt.de',
        loginName: 'student',
        userId: 'dav-user',
        appPassword: 'previous-test-token',
      );
      final store = _MemoryStore()..value = previous;
      final gateway = _Gateway();
      final container = _container(store, gateway);
      addTearDown(container.dispose);
      await container.read(nextcloudAccountControllerProvider.future);

      await container
          .read(nextcloudAccountControllerProvider.notifier)
          .connect(replace: true);

      expect(gateway.launched, isTrue);
      expect(store.value, _credential);
      expect(gateway.revokeCalls, 1);
    },
  );

  test(
    'cancel prevents a late login result from recreating credentials',
    () async {
      final _MemoryStore store = _MemoryStore();
      final _Gateway gateway = _Gateway(blockLogin: true);
      final ProviderContainer container = _container(store, gateway);
      addTearDown(container.dispose);
      await container.read(nextcloudAccountControllerProvider.future);

      final Future<void> connection = container
          .read(nextcloudAccountControllerProvider.notifier)
          .connect();
      await gateway.completeLoginEntered.future;
      container
          .read(nextcloudAccountControllerProvider.notifier)
          .cancelPendingLogin();
      gateway.releaseLogin.complete();
      await connection;

      expect(gateway.revokeCalls, 1);
      expect(store.value, isNull);
      expect(container.read(nextcloudAccountControllerProvider).value, isNull);
    },
  );

  // Audit 2026-10-10: a cancel while the login flow is still being started
  // must not open the browser login afterwards.
  test('cancel during startLogin never opens the browser login', () async {
    final _MemoryStore store = _MemoryStore();
    final _Gateway gateway = _Gateway(blockStart: true);
    final ProviderContainer container = _container(store, gateway);
    addTearDown(container.dispose);
    await container.read(nextcloudAccountControllerProvider.future);

    final Future<void> connection = container
        .read(nextcloudAccountControllerProvider.notifier)
        .connect();
    await gateway.startLoginEntered.future;
    container
        .read(nextcloudAccountControllerProvider.notifier)
        .cancelPendingLogin();
    gateway.releaseStart.complete();
    await connection;

    expect(gateway.launched, isFalse);
    expect(gateway.completeLoginEntered.isCompleted, isFalse);
    expect(store.value, isNull);
    final AsyncValue<NextcloudAccount?> state = container.read(
      nextcloudAccountControllerProvider,
    );
    expect(state.hasError, isFalse);
    expect(state.value, isNull);
  });

  test(
    'failed secure persistence revokes the newly issued credential',
    () async {
      final _MemoryStore store = _MemoryStore(writeFails: true);
      final _Gateway gateway = _Gateway();
      final ProviderContainer container = _container(store, gateway);
      addTearDown(container.dispose);
      await container.read(nextcloudAccountControllerProvider.future);

      await container
          .read(nextcloudAccountControllerProvider.notifier)
          .connect();

      expect(gateway.revokeCalls, 1);
      expect(store.value, isNull);
      expect(
        container.read(nextcloudAccountControllerProvider).hasError,
        isTrue,
      );
    },
  );

  test(
    'disconnect clears local credential even when remote revoke fails',
    () async {
      final _MemoryStore store = _MemoryStore()..value = _credential;
      final _Gateway gateway = _Gateway(revokeFails: true);
      final ProviderContainer container = _container(store, gateway);
      addTearDown(container.dispose);
      await container.read(nextcloudAccountControllerProvider.future);

      await container
          .read(nextcloudAccountControllerProvider.notifier)
          .disconnect();

      expect(gateway.revokeCalls, 1);
      expect(store.value, isNull);
      expect(container.read(nextcloudAccountControllerProvider).value, isNull);
    },
  );

  test('a late file response is discarded after the session changes', () async {
    final _MemoryStore store = _MemoryStore()..value = _credential;
    final _Gateway gateway = _Gateway(blockDownload: true);
    final ProviderContainer container = _container(store, gateway);
    addTearDown(container.dispose);
    await container.read(nextcloudAccountControllerProvider.future);

    final Future<AppDocument> download = container
        .read(nextcloudFileServiceProvider)
        .download(
          const NextcloudEntry(
            path: '/notes.txt',
            name: 'notes.txt',
            isDirectory: false,
          ),
        );
    await gateway.downloadEntered.future;
    container.read(nextcloudSessionGenerationProvider.notifier).advance();
    gateway.releaseDownload.complete();

    await expectLater(
      download,
      throwsA(const NextcloudFailure(NextcloudFailureKind.notConnected)),
    );
  });

  for (final String transfer in <String>['upload', 'download']) {
    test('logging out ends a running $transfer as soon as it starts', () async {
      final _MemoryStore store = _MemoryStore()..value = _credential;
      final _Gateway gateway = _Gateway(
        blockTransfers: true,
        blockRevoke: true,
      );
      final ProviderContainer container = _container(store, gateway);
      addTearDown(container.dispose);
      await container.read(nextcloudAccountControllerProvider.future);
      final NextcloudFileService files = container.read(
        nextcloudFileServiceProvider,
      );

      final Future<void> running = transfer == 'upload'
          ? files.upload(
              '/',
              NextcloudUploadFile(
                filename: 'demo.txt',
                mediaType: 'text/plain',
                length: 1,
                openRead: () => Stream<Uint8List>.value(Uint8List(1)),
              ),
            )
          : files.download(
              const NextcloudEntry(
                path: '/demo.txt',
                name: 'demo.txt',
                isDirectory: false,
              ),
            );
      await gateway.transferEntered.future;
      final Future<void> stopped = expectLater(
        running,
        throwsA(const NextcloudFailure(NextcloudFailureKind.notConnected)),
      );
      final Future<void> logout = container
          .read(nextcloudAccountControllerProvider.notifier)
          .disconnect();
      await gateway.revokeEntered.future;

      // Still revoking on the server, and the transfer has already stopped.
      await stopped;
      expect(gateway.transfersCanceled, 1);
      expect(store.value, isNotNull, reason: 'logout is still under way');

      gateway.releaseRevoke.complete();
      await logout;
      expect(store.value, isNull);
    });
  }

  test(
    'a late delete response is discarded after the session changes',
    () async {
      final _MemoryStore store = _MemoryStore()..value = _credential;
      final _Gateway gateway = _Gateway(blockDelete: true);
      final ProviderContainer container = _container(store, gateway);
      addTearDown(container.dispose);
      await container.read(nextcloudAccountControllerProvider.future);

      final Future<void> deletion = container
          .read(nextcloudFileServiceProvider)
          .delete(
            const NextcloudEntry(
              path: '/notes.txt',
              name: 'notes.txt',
              isDirectory: false,
            ),
          );
      await gateway.deleteEntered.future;
      container.read(nextcloudSessionGenerationProvider.notifier).advance();
      gateway.releaseDelete.complete();

      await expectLater(
        deletion,
        throwsA(const NextcloudFailure(NextcloudFailureKind.notConnected)),
      );
    },
  );

  test('disconnect during connect(replace: true) credential write waits and never restores previous credential', () async {
    const NextcloudCredential previous = NextcloudCredential(
      server: 'https://cloud.hs-anhalt.de',
      loginName: 'student',
      userId: 'dav-user',
      appPassword: 'previous-test-token',
    );
    final _MemoryStore store = _MemoryStore(blockWrite: true)..value = previous;
    final _Gateway gateway = _Gateway();
    final ProviderContainer container = _container(store, gateway);
    addTearDown(container.dispose);
    await container.read(nextcloudAccountControllerProvider.future);

    final Future<void> reconnect = container
        .read(nextcloudAccountControllerProvider.notifier)
        .connect(replace: true);
    await store.writeEntered.future;

    bool disconnectFinished = false;
    final Future<void> logout = container
        .read(nextcloudAccountControllerProvider.notifier)
        .disconnect()
        .whenComplete(() => disconnectFinished = true);
    await pumpEventQueue();
    expect(
      disconnectFinished,
      isFalse,
      reason: 'disconnect must wait for an in-flight credential write',
    );

    store.releaseWrite.complete();
    await Future.wait<void>(<Future<void>>[reconnect, logout]);

    expect(store.value, isNull);
    expect(container.read(nextcloudAccountControllerProvider).value, isNull);
    expect(
      gateway.revokedPasswords,
      containsAll(<String>[previous.appPassword, _credential.appPassword]),
    );
  });

  test('disconnect during connect(replace: true) canceled login never resurrects previous account state', () async {
    const NextcloudCredential previous = NextcloudCredential(
      server: 'https://cloud.hs-anhalt.de',
      loginName: 'student',
      userId: 'dav-user',
      appPassword: 'previous-test-token',
    );
    final _MemoryStore store = _MemoryStore()..value = previous;
    final _Gateway gateway = _Gateway(
      blockLogin: true,
      throwCanceledOnCancel: true,
    );
    final ProviderContainer container = _container(store, gateway);
    addTearDown(container.dispose);
    await container.read(nextcloudAccountControllerProvider.future);

    final Future<void> reconnect = container
        .read(nextcloudAccountControllerProvider.notifier)
        .connect(replace: true);
    await gateway.completeLoginEntered.future;

    final Future<void> logout = container
        .read(nextcloudAccountControllerProvider.notifier)
        .disconnect();
    await pumpEventQueue();

    gateway.releaseLogin.complete();
    await Future.wait<void>(<Future<void>>[reconnect, logout]);

    expect(store.value, isNull);
    expect(container.read(nextcloudAccountControllerProvider).value, isNull);
  });

  test('failed local credential clear during disconnect keeps connected state for retry', () async {
    final _MemoryStore store = _MemoryStore(clearFails: true)
      ..value = _credential;
    final _Gateway gateway = _Gateway();
    final ProviderContainer container = _container(store, gateway);
    addTearDown(container.dispose);
    await container.read(nextcloudAccountControllerProvider.future);

    await expectLater(
      container.read(nextcloudAccountControllerProvider.notifier).disconnect(),
      throwsA(isA<StateError>()),
    );

    expect(store.value, _credential);
    expect(
      container.read(nextcloudAccountControllerProvider).value,
      _credential.toAccount(),
    );
  });
}

ProviderContainer _container(_MemoryStore store, _Gateway gateway) =>
    ProviderContainer(
      overrides: [
        nextcloudCredentialStoreProvider.overrideWithValue(store),
        nextcloudFavouriteStoreProvider.overrideWithValue(
          InMemoryNextcloudFavouriteStore(),
        ),
        nextcloudGatewayProvider.overrideWithValue(gateway),
        nextcloudLoginLauncherProvider.overrideWithValue(
          _Launcher(() => gateway.launched = true),
        ),
      ],
    );

class _MemoryStore implements NextcloudCredentialStore {
  _MemoryStore({
    this.writeFails = false,
    this.clearFails = false,
    this.blockWrite = false,
  });

  final bool writeFails;
  final bool clearFails;
  final bool blockWrite;
  final Completer<void> writeEntered = Completer<void>();
  final Completer<void> releaseWrite = Completer<void>();
  NextcloudCredential? value;

  @override
  Future<void> clear() async {
    if (clearFails) throw StateError('secure store clear failed');
    value = null;
  }

  @override
  Future<NextcloudCredential?> read() async => value;

  @override
  Future<void> write(NextcloudCredential credential) async {
    if (writeFails) throw StateError('secure store unavailable');
    if (blockWrite && !writeEntered.isCompleted) {
      writeEntered.complete();
      await releaseWrite.future;
    }
    value = credential;
  }
}

class _Launcher implements NextcloudLoginLauncher {
  const _Launcher(this.onLaunch);
  final void Function() onLaunch;

  @override
  Future<bool> open(Uri uri) async {
    onLaunch();
    return true;
  }
}

class _Gateway implements NextcloudGateway {
  _Gateway({
    this.blockStart = false,
    this.blockLogin = false,
    this.throwCanceledOnCancel = false,
    this.blockDownload = false,
    this.blockDelete = false,
    this.blockRevoke = false,
    this.blockTransfers = false,
    this.revokeFails = false,
  });

  final bool blockStart;
  final bool blockLogin;
  final bool throwCanceledOnCancel;
  final bool blockDownload;
  final bool blockDelete;
  final bool blockRevoke;

  /// Uploads and downloads run until their `canceled` future completes, as a
  /// transfer of a large file would.
  final bool blockTransfers;
  final bool revokeFails;
  final Completer<void> revokeEntered = Completer<void>();
  final Completer<void> releaseRevoke = Completer<void>();
  final Completer<void> transferEntered = Completer<void>();
  var transfersCanceled = 0;
  final Completer<void> startLoginEntered = Completer<void>();
  final Completer<void> releaseStart = Completer<void>();
  final Completer<void> completeLoginEntered = Completer<void>();
  final Completer<void> releaseLogin = Completer<void>();
  final Completer<void> downloadEntered = Completer<void>();
  final Completer<void> releaseDownload = Completer<void>();
  final Completer<void> deleteEntered = Completer<void>();
  final Completer<void> releaseDelete = Completer<void>();
  var launched = false;
  var revokeCalls = 0;
  final List<String> revokedPasswords = <String>[];

  @override
  Future<NextcloudLoginStart> startLogin() async {
    if (!startLoginEntered.isCompleted) startLoginEntered.complete();
    if (blockStart) await releaseStart.future;
    return NextcloudLoginStart(
      loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/test'),
      pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
      pollToken: 'token',
    );
  }

  @override
  Future<NextcloudCredential> completeLogin(
    NextcloudLoginStart start, {
    required Future<void> canceled,
  }) async {
    if (!completeLoginEntered.isCompleted) completeLoginEntered.complete();
    bool wasCanceled = false;
    canceled.whenComplete(() => wasCanceled = true);
    if (blockLogin) await releaseLogin.future;
    if (throwCanceledOnCancel && wasCanceled) {
      throw const NextcloudFailure(NextcloudFailureKind.canceled);
    }
    return _credential;
  }

  @override
  Future<void> revoke(NextcloudCredential credential) async {
    revokeCalls++;
    revokedPasswords.add(credential.appPassword);
    if (!revokeEntered.isCompleted) revokeEntered.complete();
    if (blockRevoke) await releaseRevoke.future;
    if (revokeFails) throw StateError('remote unavailable');
  }

  Future<void> _transfer(Future<void>? canceled) async {
    if (!transferEntered.isCompleted) transferEntered.complete();
    if (!blockTransfers) return;
    await (canceled ?? Completer<void>().future);
    transfersCanceled++;
    throw const NextcloudFailure(NextcloudFailureKind.canceled);
  }

  @override
  Future<List<NextcloudEntry>> listFolder(
    NextcloudCredential credential,
    String path,
  ) async => const <NextcloudEntry>[];

  @override
  Future<AppDocument> downloadFile(
    NextcloudCredential credential,
    NextcloudEntry entry, {
    NextcloudDownloadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    if (!downloadEntered.isCompleted) downloadEntered.complete();
    if (blockDownload) await releaseDownload.future;
    await _transfer(canceled);
    return AppDocument(
      filename: entry.name,
      mediaType: 'text/plain',
      bytes: Uint8List(0),
    );
  }

  @override
  Future<void> uploadFile(
    NextcloudCredential credential, {
    required String directoryPath,
    required NextcloudUploadFile file,
    NextcloudUploadProgress? onProgress,
    Future<void>? canceled,
  }) => _transfer(canceled);

  @override
  Future<void> deleteEntry(
    NextcloudCredential credential,
    NextcloudEntry entry,
  ) async {
    if (!deleteEntered.isCompleted) deleteEntered.complete();
    if (blockDelete) await releaseDelete.future;
  }
}
