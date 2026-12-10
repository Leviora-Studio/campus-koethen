// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/prefs/settings_controller.dart';
import '../../notifications/application/notification_providers.dart';
import '../../notifications/domain/notification_category.dart';
import '../data/mail_mime_builder.dart';
import '../data/mail_notification_runtime.dart';
import '../domain/mail_credentials.dart';
import '../domain/mail_failure.dart';
import '../domain/mail_gateway.dart';
import 'mail_providers.dart';

/// Public account state. Deliberately carries the email address and the
/// cosmetic display name — never the password — so nothing downstream can leak
/// the secret.
class MailAccountState {
  const MailAccountState({this.emailAddress, this.displayName});

  final String? emailAddress;
  final String? displayName;

  bool get isSignedIn => emailAddress != null;

  @override
  String toString() => 'MailAccountState(signedIn: $isSignedIn)';
}

/// Owns sign-in, sign-out and the stored account.
///
/// Credentials live only in secure storage; this controller reads them there
/// when it needs to talk to the gateway and never keeps the password in a field
/// or in its public state.
class MailAccountController extends AsyncNotifier<MailAccountState> {
  MailGateway get _gateway => ref.read(mailGatewayProvider);
  int _sessionGeneration = 0;
  bool _removing = false;
  int _deletions = 0;
  int _runningDeletions = 0;
  Future<void> _mutationChain = Future<void>.value();

  Future<T> _serializedMutation<T>(Future<T> Function() action) {
    final Future<T> result = _mutationChain.then((_) => action());
    _mutationChain = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _ensureNoDeletionSince(int deletions) {
    if (deletions != _deletions || _runningDeletions > 0) {
      throw const MailFailure(MailFailureKind.invalidCredentials);
    }
  }

  int get sessionGeneration => _sessionGeneration;

  bool isSessionCurrent(int generation) =>
      generation == _sessionGeneration &&
      !_removing &&
      (state.value?.isSignedIn ?? false);

  @override
  Future<MailAccountState> build() async {
    final MailCredentials? stored = await ref
        .read(mailLocalDataCoordinatorProvider)
        .readCredentials();
    return MailAccountState(
      emailAddress: stored?.emailAddress,
      displayName: stored?.displayName,
    );
  }

  /// Reads the stored credentials for a gateway call, or throws if signed out.
  Future<MailCredentials> requireCredentials() async {
    final MailCredentials? stored = await ref
        .read(mailLocalDataCoordinatorProvider)
        .readCredentials();
    if (stored == null) {
      throw const MailFailure(MailFailureKind.invalidCredentials);
    }
    return stored;
  }

  /// Verifies IMAP + SMTP, then — only on success — stores the credentials.
  ///
  /// [displayName] is optional and purely cosmetic (the friendly part of the
  /// `From` header); it plays no role in authentication.
  Future<void> signIn({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final String address = normalizeEmailAddress(email);
    if (!isValidEmailAddress(address)) {
      throw const MailFailure(MailFailureKind.invalidEmail);
    }
    final String? name = sanitizeDisplayName(displayName);
    final MailCredentials credentials = MailCredentials(
      emailAddress: address,
      password: password,
      displayName: name,
    );

    final int deletions = _deletions;

    // Verify before persisting: a wrong password must never be written.
    await _verify(credentials);
    _ensureNoDeletionSince(deletions);
    await _serializedMutation<void>(() async {
      _ensureNoDeletionSince(deletions);
      final bool wasSignedIn = state.value?.isSignedIn ?? false;
      try {
        final coordinator = ref.read(mailLocalDataCoordinatorProvider);
        final MailCredentials? previous = await coordinator.readCredentials();
        // Case-insensitive, like the university account connector: another
        // spelling of the same address is a password change, not a new account.
        if (previous?.emailAddress.toLowerCase() != address.toLowerCase()) {
          // Record the wipe and invalidate every in-memory holder before the new
          // account can become visible. This also clears artifacts left by an
          // interrupted/legacy account even when no credential is present.
          // The Exchange opt-in ends with the mailbox it was given for; one
          // given while no mailbox was connected (onboarding asks before mail
          // is set up) is for this one. Sign-out withdraws it before its wipe,
          // so no opt-in outlives a mailbox that is gone.
          if (previous != null) {
            await _withdrawExchangeCalendarConsent();
            await _stopMailNotifications();
          }
          await coordinator.wipe(onIntentRecorded: _invalidateMailSession);
        } else {
          // A password refresh for the same mailbox may keep its encrypted
          // cache, but outstanding requests still belong to the old
          // authenticated session and must not write after the replacement.
          _invalidateMailSession();
        }
        _ensureNoDeletionSince(deletions);
        await coordinator.writeCredentials(credentials);
        // A signOut queued behind this critical section wipes it next; never
        // publish a signed-in account over a pending sign-out.
        _ensureNoDeletionSince(deletions);
      } catch (error, stackTrace) {
        if (wasSignedIn && deletions == _deletions && _runningDeletions == 0) {
          // Mutation has begun after successful remote verification. The old
          // public account must no longer look usable when its local wipe or the
          // replacement write could only be completed partially.
          state = AsyncError<MailAccountState>(error, stackTrace);
        }
        rethrow;
      }
      _removing = false;

      // The inbox watches this controller, so publishing the new account state is
      // enough to make it rebuild for the new mailbox — no manual invalidation,
      // which would be a circular dependency (the inbox depends on us).
      state = AsyncData(
        MailAccountState(
          emailAddress: address,
          displayName: credentials.displayName,
        ),
      );
    });
  }

  Future<void> updateSettings({
    required String displayName,
    String? password,
  }) async {
    final int deletions = _deletions;
    final int generation = sessionGeneration;
    final MailCredentials current = await requireCredentials();
    final String? name = sanitizeDisplayName(displayName);
    final bool passwordChanged =
        password != null && password != current.password;
    final MailCredentials credentials = MailCredentials(
      emailAddress: current.emailAddress,
      password: password ?? current.password,
      displayName: name,
    );
    if (passwordChanged) await _verify(credentials);
    await _serializedMutation<void>(() async {
      _ensureNoDeletionSince(deletions);
      if (!isSessionCurrent(generation)) {
        throw const MailFailure(MailFailureKind.invalidCredentials);
      }
      await ref
          .read(mailLocalDataCoordinatorProvider)
          .writeCredentials(credentials);
      _ensureNoDeletionSince(deletions);
      if (!isSessionCurrent(generation)) return;
      if (passwordChanged) {
        _sessionGeneration++;
        ref.read(mailSessionGenerationProvider.notifier).advance();
      }
      state = AsyncData(
        MailAccountState(
          emailAddress: credentials.emailAddress,
          displayName: credentials.displayName,
        ),
      );
    });
  }

  Future<void> _verify(MailCredentials credentials) async {
    try {
      await _gateway
          .verifyConnection(credentials)
          .timeout(ref.read(mailSignInTimeoutProvider));
    } on TimeoutException {
      throw const MailFailure(MailFailureKind.timeout);
    }
  }

  /// Closes any connection state and removes both fields from secure storage.
  /// Also wipes the offline mail cache so nothing survives for the next account.
  Future<void> signOut() async {
    _deletions++;
    _runningDeletions++;
    try {
      await _serializedMutation<void>(_signOut);
    } finally {
      _runningDeletions--;
    }
  }

  Future<void> _signOut() async {
    await _withdrawExchangeCalendarConsent();
    await configureMailNotifications(false);
    final Future<void> notificationCleanup = _removeMailNotifications();
    await ref
        .read(mailLocalDataCoordinatorProvider)
        .wipe(onIntentRecorded: _invalidateMailSession);
    await notificationCleanup;
    state = const AsyncData(MailAccountState());
  }

  Future<void> _stopMailNotifications() async {
    await configureMailNotifications(false);
    await _removeMailNotifications();
  }

  Future<void> _removeMailNotifications() async {
    try {
      await drainMailNotificationDelivery();
      await ref
          .read(notificationGatewayProvider)
          .removeDelivered(NotificationCategory.newMail);
    } catch (_) {
      // Platform notification cleanup never blocks credential removal.
    }
  }

  /// The opt-in to read Exchange appointments was given for one mailbox. It
  /// ends with that mailbox — on sign-out (also "sign out everywhere") and on
  /// a switch to another address — before any data is removed, so even an
  /// interrupted wipe leaves it off. The next account is asked again; an
  /// opt-in given before any mailbox was connected stays for the first one.
  Future<void> _withdrawExchangeCalendarConsent() async {
    if (!ref.read(settingsProvider).mailExchangeCalendarEnabled) return;
    await ref
        .read(settingsProvider.notifier)
        .setMailExchangeCalendarEnabled(false);
  }

  void _invalidateMailSession() {
    _removing = true;
    _sessionGeneration++;
    ref.read(mailSessionGenerationProvider.notifier).advance();
  }
}

final AsyncNotifierProvider<MailAccountController, MailAccountState>
mailAccountControllerProvider =
    AsyncNotifierProvider<MailAccountController, MailAccountState>(
      MailAccountController.new,
    );
