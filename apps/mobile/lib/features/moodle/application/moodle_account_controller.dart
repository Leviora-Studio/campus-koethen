// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/session_guard.dart';
import '../domain/moodle_account.dart';
import '../domain/moodle_failure.dart';
import 'moodle_providers.dart';

/// The publicly observable Moodle connection state.
///
/// Null means "not connected". This never carries a token or password — the
/// token lives only in secure storage behind the repository.
class MoodleAccountController extends AsyncNotifier<MoodleAccount?> {
  int _disconnections = 0;
  Future<void>? _disconnection;

  @override
  Future<MoodleAccount?> build() =>
      ref.read(moodleRepositoryProvider).currentAccount();

  bool get isConnected => state.value != null;

  /// Verifies credentials and, only on success, stores the token. The password
  /// is never persisted. Throws a [MoodleFailure] on failure.
  Future<void> connect({
    required String username,
    required String password,
    int? expectedUserId,
  }) async {
    final int disconnections = _disconnections;
    final bool wasConnected = state.value != null;
    final MoodleAccount account;
    try {
      account = await ref
          .read(moodleRepositoryProvider)
          .connect(
            username: username,
            password: password,
            expectedUserId: expectedUserId,
          );
    } catch (error, stackTrace) {
      if (wasConnected &&
          disconnections == _disconnections &&
          error is MoodleFailure &&
          (error.kind == MoodleFailureKind.secureStorageUnavailable ||
              error.kind == MoodleFailureKind.cacheUnavailable)) {
        // Credential rejection happens before mutation and keeps the old
        // account. These failures happen at the local replacement boundary,
        // which must no longer be shown as a healthy old connection.
        state = AsyncError<MoodleAccount?>(error, stackTrace);
      }
      rethrow;
    }
    if (disconnections != _disconnections) {
      throw const SessionInvalidated();
    }
    // A new account must not inherit anything the previous one left in
    // memory, even if disconnect() was never called in between.
    ref.read(moodleSessionGenerationProvider.notifier).advance();
    state = AsyncData<MoodleAccount?>(account);
  }

  /// Wipes token, user id, encrypted cache, cache key and sync timestamps.
  ///
  /// Advances the session generation FIRST, so the in-memory course bundles go
  /// at the same moment as the stored ones. They used to outlive the wipe.
  ///
  /// The account is shown as disconnected from the same moment: the overview
  /// rebuilt for it would otherwise read the cache before the wipe reached
  /// it, and its courses and deadlines went back into the home widget and the
  /// reminders. A wipe that fails shows the account as connected again, so
  /// disconnecting can be retried.
  Future<void> disconnect() => _disconnection ??= _disconnect().whenComplete(
    () => _disconnection = null,
  );

  Future<void> _disconnect() async {
    final int disconnection = ++_disconnections;
    final AsyncValue<MoodleAccount?> previousState = state;
    ref.read(moodleSessionGenerationProvider.notifier).advance();
    state = const AsyncData<MoodleAccount?>(null);
    try {
      await ref.read(moodleRepositoryProvider).disconnect();
    } catch (_) {
      if (ref.mounted &&
          disconnection == _disconnections &&
          state.value == null) {
        state = previousState;
      }
      rethrow;
    }
  }
}

final AsyncNotifierProvider<MoodleAccountController, MoodleAccount?>
moodleAccountControllerProvider =
    AsyncNotifierProvider<MoodleAccountController, MoodleAccount?>(
      MoodleAccountController.new,
      retry: (_, _) => null,
    );
