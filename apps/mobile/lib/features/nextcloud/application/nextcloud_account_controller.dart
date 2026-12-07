// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../university_account/application/university_service_connector.dart';
import '../domain/nextcloud_account.dart';
import '../domain/nextcloud_failure.dart';
import '../domain/nextcloud_gateway.dart';
import 'nextcloud_providers.dart';

abstract interface class NextcloudLoginLauncher {
  Future<bool> open(Uri uri);
}

class ExternalNextcloudLoginLauncher implements NextcloudLoginLauncher {
  const ExternalNextcloudLoginLauncher();

  @override
  Future<bool> open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);
}

final Provider<NextcloudLoginLauncher> nextcloudLoginLauncherProvider =
    Provider<NextcloudLoginLauncher>(
      (Ref ref) => const ExternalNextcloudLoginLauncher(),
    );

class NextcloudAccountController extends AsyncNotifier<NextcloudAccount?> {
  Completer<void>? _loginCancellation;
  Future<void>? _disconnection;
  NextcloudAccount? _accountBeforeLogin;
  var _generation = 0;

  bool get loginPending => _loginCancellation != null;

  @override
  Future<NextcloudAccount?> build() async =>
      (await ref.read(nextcloudCredentialStoreProvider).read())?.toAccount();

  Future<void> connect({bool replace = false}) async {
    if (_loginCancellation != null || _disconnection != null) return;
    if (!replace && state.value != null) return;
    final int generation = ++_generation;
    final Completer<void> cancellation = Completer<void>();
    _loginCancellation = cancellation;
    final NextcloudAccount? accountBeforeLogin = state.value;
    _accountBeforeLogin = accountBeforeLogin;
    state = const AsyncLoading<NextcloudAccount?>();

    try {
      await ref.read(universityServiceOperationGateProvider).run<void>(
        () async {
          final NextcloudGateway gateway = ref.read(nextcloudGatewayProvider);
          final store = ref.read(nextcloudCredentialStoreProvider);
          final NextcloudCredential? previous = replace
              ? await store.read()
              : null;
          final NextcloudLoginStart start = await gateway.startLogin();
          // A cancel while the flow was being started must not still open
          // the browser login. Nothing has been issued yet, so there is
          // nothing to revoke.
          if (generation != _generation || cancellation.isCompleted) return;
          final bool opened;
          try {
            opened = await ref
                .read(nextcloudLoginLauncherProvider)
                .open(start.loginUri);
          } catch (_) {
            throw const NextcloudFailure(
              NextcloudFailureKind.browserLaunchFailed,
            );
          }
          if (!opened) {
            throw const NextcloudFailure(
              NextcloudFailureKind.browserLaunchFailed,
            );
          }
          final NextcloudCredential credential = await gateway.completeLogin(
            start,
            canceled: cancellation.future,
          );
          if (generation != _generation || cancellation.isCompleted) {
            await _discardIssuedCredential(credential);
            return;
          }
          try {
            if (previous != null && previous.userId != credential.userId) {
              await ref.read(nextcloudFavouriteStoreProvider).clear();
            }
            await store.write(credential);
          } catch (_) {
            await _discardIssuedCredential(
              credential,
              restoreLocal: true,
              previous: previous,
            );
            rethrow;
          }
          if (generation != _generation || cancellation.isCompleted) {
            await _discardIssuedCredential(
              credential,
              restoreLocal: true,
              previous: previous,
            );
            return;
          }
          ref.read(nextcloudSessionGenerationProvider.notifier).advance();
          state = AsyncData<NextcloudAccount?>(credential.toAccount());
          if (previous != null &&
              previous.appPassword != credential.appPassword) {
            await _discardIssuedCredential(previous);
          }
        },
      );
    } on NextcloudFailure catch (error, stackTrace) {
      if (error.kind == NextcloudFailureKind.canceled ||
          generation != _generation) {
        state = AsyncData<NextcloudAccount?>(_accountBeforeLogin);
      } else {
        if (replace) {
          state = AsyncData<NextcloudAccount?>(accountBeforeLogin);
          rethrow;
        }
        state = AsyncError<NextcloudAccount?>(error, stackTrace);
      }
    } catch (error, stackTrace) {
      if (generation == _generation) {
        if (replace) {
          state = AsyncData<NextcloudAccount?>(accountBeforeLogin);
          rethrow;
        }
        state = AsyncError<NextcloudAccount?>(error, stackTrace);
      }
    } finally {
      if (identical(_loginCancellation, cancellation)) {
        _loginCancellation = null;
        _accountBeforeLogin = null;
      }
    }
  }

  void cancelPendingLogin() {
    final Completer<void>? cancellation = _loginCancellation;
    if (cancellation == null) return;
    _generation++;
    if (!cancellation.isCompleted) cancellation.complete();
    state = AsyncData<NextcloudAccount?>(_accountBeforeLogin);
  }

  Future<void> _discardIssuedCredential(
    NextcloudCredential credential, {
    bool restoreLocal = false,
    NextcloudCredential? previous,
  }) async {
    if (restoreLocal) {
      try {
        final store = ref.read(nextcloudCredentialStoreProvider);
        if (previous == null) {
          await store.clear();
        } else {
          await store.write(previous);
        }
      } catch (_) {
        // Continue with server-side revocation even if the local secure
        // backend is already unavailable.
      }
    }
    if (credential == previous) return;
    try {
      await ref.read(nextcloudGatewayProvider).revoke(credential);
    } catch (_) {
      // Compensation is best effort. The credential was never exposed as a
      // connected account and local cleanup above remains authoritative.
    }
  }

  /// Revocation is best effort, but the local credential wipe is mandatory.
  Future<void> disconnect() => _disconnection ??= _disconnect().whenComplete(
    () => _disconnection = null,
  );

  Future<void> _disconnect() async {
    cancelPendingLogin();
    // Running uploads, downloads and contact-card publishing stop now, not
    // only once the server has answered the revocation.
    ref.read(nextcloudSessionGenerationProvider.notifier).end();
    state = const AsyncLoading<NextcloudAccount?>();
    final NextcloudCredentialStore store = ref.read(
      nextcloudCredentialStoreProvider,
    );
    NextcloudCredential? credential;
    try {
      credential = await store.read();
    } catch (_) {
      // Even if the secure backend cannot read a coherent credential, attempt
      // its canonical verified wipe below instead of leaving a secret behind.
    }
    if (credential != null) {
      try {
        await ref.read(nextcloudGatewayProvider).revoke(credential);
      } catch (_) {
        // A server outage must not keep a bearer credential on the device.
      }
    }
    Object? localFailure;
    try {
      await ref.read(nextcloudFavouriteStoreProvider).clear();
    } catch (error) {
      localFailure = error;
    }
    try {
      await store.clear();
    } catch (error) {
      localFailure ??= error;
    }
    ref.read(nextcloudSessionGenerationProvider.notifier).advance();
    state = const AsyncData<NextcloudAccount?>(null);
    if (localFailure != null) throw localFailure;
  }
}

final AsyncNotifierProvider<NextcloudAccountController, NextcloudAccount?>
nextcloudAccountControllerProvider =
    AsyncNotifierProvider<NextcloudAccountController, NextcloudAccount?>(
      NextcloudAccountController.new,
      retry: (_, _) => null,
    );
