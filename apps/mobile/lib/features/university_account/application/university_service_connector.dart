// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/documents/document_share_service.dart';
import '../../grades/application/grade_account_controller.dart';
import '../../grades/application/grades_controller.dart';
import '../../grades/domain/grade_credentials.dart';
import '../../mail/application/mail_account_controller.dart';
import '../../moodle/application/moodle_account_controller.dart';
import '../../moodle/domain/moodle_failure.dart';
import '../../nextcloud/application/nextcloud_account_controller.dart';
import '../../settings/domain/direct_service.dart';
import '../domain/university_identity.dart';
import 'university_account_controller.dart';

/// One protocol-specific session boundary behind the account widget.
abstract interface class UniversityServiceAdapter {
  /// [displayName] is a purely cosmetic, mail-specific hint (the friendly
  /// sender name). Every other adapter ignores it.
  Future<void> connect(UniversityIdentity identity, {String? displayName});

  /// Refreshes the credentials for the existing account and returns its
  /// identifier after verification. [fallbackUsername] covers older sessions
  /// with no stored login name.
  Future<String> updatePassword(String password, {String? fallbackUsername});

  Future<void> disconnect();
}

/// Prevents a late `+` result from recreating credentials after a reported
/// complete deletion.
class UniversityServiceOperationGate {
  int _activeOperations = 0;
  bool _updatingPassword = false;
  bool _deleting = false;
  Completer<void>? _idle;
  Completer<void>? _deletionFinished;

  Future<T> run<T>(Future<T> Function() operation) async {
    if (_deleting || _updatingPassword) {
      throw const UniversityAccountFailure(
        UniversityAccountFailureKind.operationBlocked,
      );
    }
    _activeOperations++;
    _idle ??= Completer<void>();
    try {
      return await operation();
    } finally {
      _activeOperations--;
      if (_activeOperations == 0) {
        _idle?.complete();
        _idle = null;
      }
    }
  }

  Future<T> runPasswordUpdate<T>(Future<T> Function() operation) =>
      run(() async {
        if (_activeOperations > 1) {
          throw const UniversityAccountFailure(
            UniversityAccountFailureKind.operationBlocked,
          );
        }
        _updatingPassword = true;
        try {
          return await operation();
        } finally {
          _updatingPassword = false;
        }
      });

  /// Blocks new connector work and waits for already-started work. The caller
  /// can then run every canonical service wipe without a late connection
  /// recreating credentials afterwards.
  Future<void> beginCompleteDeletion() async {
    while (_deleting) {
      await _deletionFinished?.future;
    }
    _deleting = true;
    _deletionFinished = Completer<void>();
    if (_activeOperations > 0) await _idle?.future;
  }

  void finishCompleteDeletion() {
    _deleting = false;
    _deletionFinished?.complete();
    _deletionFinished = null;
  }
}

final Provider<UniversityServiceOperationGate>
universityServiceOperationGateProvider =
    Provider<UniversityServiceOperationGate>(
      (Ref ref) => UniversityServiceOperationGate(),
    );

class _MailUniversityServiceAdapter implements UniversityServiceAdapter {
  const _MailUniversityServiceAdapter(this._ref);
  final Ref _ref;

  @override
  Future<void> connect(UniversityIdentity identity, {String? displayName}) =>
      _ref
          .read(mailAccountControllerProvider.notifier)
          .signIn(
            email: identity.email,
            password: identity.password,
            displayName: displayName,
          );

  @override
  Future<String> updatePassword(
    String password, {
    String? fallbackUsername,
  }) async {
    final controller = _ref.read(mailAccountControllerProvider.notifier);
    final credentials = await controller.requireCredentials();
    await controller.signIn(
      email: credentials.emailAddress,
      password: password,
      displayName: credentials.displayName,
    );
    return credentials.emailAddress;
  }

  @override
  Future<void> disconnect() =>
      _ref.read(mailAccountControllerProvider.notifier).signOut();
}

class _MoodleUniversityServiceAdapter implements UniversityServiceAdapter {
  const _MoodleUniversityServiceAdapter(this._ref);
  final Ref _ref;

  @override
  Future<void> connect(UniversityIdentity identity, {String? displayName}) =>
      _ref
          .read(moodleAccountControllerProvider.notifier)
          .connect(username: identity.username, password: identity.password);

  @override
  Future<String> updatePassword(
    String password, {
    String? fallbackUsername,
  }) async {
    final account = await _ref.read(moodleAccountControllerProvider.future);
    final username = account?.username ?? fallbackUsername;
    if (account == null || username == null || username.trim().isEmpty) {
      throw const MoodleFailure(MoodleFailureKind.invalidCredentials);
    }
    await _ref
        .read(moodleAccountControllerProvider.notifier)
        .connect(
          username: username,
          password: password,
          expectedUserId: account.userId,
        );
    return username;
  }

  @override
  Future<void> disconnect() =>
      _ref.read(moodleAccountControllerProvider.notifier).disconnect();
}

class _GradesUniversityServiceAdapter implements UniversityServiceAdapter {
  const _GradesUniversityServiceAdapter(this._ref);
  final Ref _ref;

  /// A changed password for the account already set up here is checked
  /// against its own portal only. Setup looks for a portal again and starts
  /// with an empty report, which would cost a legacy account its grades.
  ///
  /// A failed read of the account state is read once more first: a keychain
  /// hiccup stays in the provider until something reads again. An account
  /// whose state still cannot be read is set up again, as before.
  @override
  Future<void> connect(
    UniversityIdentity identity, {
    String? displayName,
  }) async {
    GradeAccountState? account;
    try {
      account = await _ref.read(gradeAccountControllerProvider.future);
    } catch (_) {
      _ref.invalidate(gradeAccountControllerProvider);
      try {
        account = await _ref.read(gradeAccountControllerProvider.future);
      } catch (_) {
        account = null;
      }
    }
    // Read after the state: a new read may have rebuilt the controller.
    final GradeAccountController controller = _ref.read(
      gradeAccountControllerProvider.notifier,
    );
    final String? current = account?.username;
    if (current != null &&
        current.toLowerCase() ==
            normalizeUsername(identity.username).toLowerCase()) {
      await controller.reauthenticate(password: identity.password);
      _reloadShownGrades();
      return;
    }
    await controller.signIn(
      username: identity.username,
      password: identity.password,
    );
  }

  /// An open grades list may still show the rejected password. Unlike setup,
  /// a new password leaves the account state as it was, so the list is loaded
  /// again here, as the password dialog on the grades screen does.
  void _reloadShownGrades() {
    if (!_ref.read(gradesControllerProvider.exists)) return;
    _ref.read(gradesControllerProvider.notifier).refresh().ignore();
  }

  @override
  Future<String> updatePassword(
    String password, {
    String? fallbackUsername,
  }) async {
    final account = await _ref.read(gradeAccountControllerProvider.future);
    final username = account.username;
    if (username == null) {
      throw const UniversityAccountFailure(
        UniversityAccountFailureKind.identityMissing,
      );
    }
    await _ref
        .read(gradeAccountControllerProvider.notifier)
        .reauthenticate(password: password);
    _reloadShownGrades();
    return username;
  }

  @override
  Future<void> disconnect() =>
      _ref.read(gradeAccountControllerProvider.notifier).deleteEverything();
}

class _NextcloudUniversityServiceAdapter implements UniversityServiceAdapter {
  const _NextcloudUniversityServiceAdapter(this._ref);
  final Ref _ref;

  @override
  Future<void> connect(UniversityIdentity identity, {String? displayName}) =>
      throw const UniversityAccountFailure(
        UniversityAccountFailureKind.operationBlocked,
      );

  @override
  Future<String> updatePassword(String password, {String? fallbackUsername}) =>
      throw const UniversityAccountFailure(
        UniversityAccountFailureKind.operationBlocked,
      );

  @override
  Future<void> disconnect() =>
      _ref.read(nextcloudAccountControllerProvider.notifier).disconnect();
}

final universityServiceAdapterProvider =
    Provider.family<UniversityServiceAdapter, DirectService>((
      Ref ref,
      service,
    ) {
      return switch (service) {
        DirectService.mail => _MailUniversityServiceAdapter(ref),
        DirectService.moodle => _MoodleUniversityServiceAdapter(ref),
        DirectService.grades => _GradesUniversityServiceAdapter(ref),
        DirectService.nextcloud => _NextcloudUniversityServiceAdapter(ref),
      };
    });

/// The non-secret service state that must survive a central identity update.
///
/// This is captured before the first mutation. It deliberately contains no
/// credential, token or personal content; the mail display name is the sole
/// cosmetic value needed to rebuild that service's local credentials.
class UniversityServiceConnectionSnapshot {
  const UniversityServiceConnectionSnapshot({
    this.connected = const <DirectService>{},
    this.mailDisplayName,
  });

  final Set<DirectService> connected;
  final String? mailDisplayName;

  String? displayNameFor(DirectService service) =>
      service == DirectService.mail ? mailDisplayName : null;
}

final Provider<UniversityServiceConnectionSnapshot>
universityServiceConnectionSnapshotProvider =
    Provider<UniversityServiceConnectionSnapshot>((Ref ref) {
      final MailAccountState? mail = ref
          .watch(mailAccountControllerProvider)
          .value;
      final moodle = ref.watch(moodleAccountControllerProvider).value;
      final GradeAccountState? grades = ref
          .watch(gradeAccountControllerProvider)
          .value;
      return UniversityServiceConnectionSnapshot(
        connected: <DirectService>{
          if (mail?.isSignedIn ?? false) DirectService.mail,
          if (moodle != null) DirectService.moodle,
          if (grades?.isSignedIn ?? false) DirectService.grades,
        },
        mailDisplayName: mail?.displayName,
      );
    });

/// Outcome of an explicit central-account update.
///
/// A failed reconnect is reported per service instead of turning an otherwise
/// successful account update into an ambiguous all-or-nothing error.
class UniversityServiceConnectionResult {
  const UniversityServiceConnectionResult({
    required this.identityChanged,
    this.reconnectedServices = const <DirectService>{},
    this.failedReconnections = const <DirectService>{},
    this.awaitingConsent = const <DirectService>{},
  });

  final bool identityChanged;
  final Set<DirectService> reconnectedServices;
  final Set<DirectService> failedReconnections;

  /// Services that were linked to the previous account. After an account
  /// change they stay disconnected until the user connects each one again.
  final Set<DirectService> awaitingConsent;
}

class UniversityPasswordUpdateResult {
  const UniversityPasswordUpdateResult({
    required this.updated,
    required this.failed,
    required this.savedPasswordUpdateFailed,
  });

  final Set<DirectService> updated;
  final Set<DirectService> failed;
  final bool savedPasswordUpdateFailed;

  bool get isComplete => failed.isEmpty && !savedPasswordUpdateFailed;
}

/// Connects one service at a time. A shared identity never becomes a shared
/// cookie, token or server-side session.
class UniversityServiceConnector {
  const UniversityServiceConnector(this._ref);

  final Ref _ref;

  /// Updates the signed-in university services. Each uses its own existing
  /// account, and a password rejected by one service does not prevent the
  /// others from verifying it.
  Future<UniversityPasswordUpdateResult> updatePassword(String password) => _ref
      .read(universityServiceOperationGateProvider)
      .runPasswordUpdate(() async {
        if (password.isEmpty) {
          throw const UniversityAccountFailure(
            UniversityAccountFailureKind.invalidIdentity,
          );
        }
        final UniversityAccountController account = _ref.read(
          universityAccountControllerProvider.notifier,
        );
        final UniversityIdentity? previous = await account.readIdentity();
        final connected = _ref
            .read(universityServiceConnectionSnapshotProvider)
            .connected
            .where((service) => service.usesUniversityIdentity);
        if (connected.isEmpty) {
          throw const UniversityAccountFailure(
            UniversityAccountFailureKind.identityMissing,
          );
        }
        final updated = <DirectService>{};
        final failed = <DirectService>{};
        var verifiedSavedIdentity = false;
        for (final service in connected) {
          try {
            final identifier = await _ref
                .read(universityServiceAdapterProvider(service))
                .updatePassword(password, fallbackUsername: previous?.username);
            updated.add(service);
            final savedIdentifier = service == DirectService.mail
                ? previous?.email
                : previous?.username;
            if (savedIdentifier?.toLowerCase() == identifier.toLowerCase()) {
              verifiedSavedIdentity = true;
            }
          } catch (_) {
            failed.add(service);
          }
        }

        var savedPasswordUpdateFailed = false;
        if (previous != null && verifiedSavedIdentity) {
          try {
            await account.retainVerified(
              UniversityIdentity(
                email: previous.email,
                username: previous.username,
                password: password,
              ),
            );
          } catch (_) {
            savedPasswordUpdateFailed = true;
          }
        }
        return UniversityPasswordUpdateResult(
          updated: Set.unmodifiable(updated),
          failed: Set.unmodifiable(failed),
          savedPasswordUpdateFailed: savedPasswordUpdateFailed,
        );
      });

  /// Validates the supplied identity against [service]. When [retainIdentity]
  /// is true, it is retained centrally only after the service accepted it.
  /// A rejected login is never written.
  ///
  /// [displayName] is a purely cosmetic, mail-specific hint; every other
  /// service ignores it.
  Future<void> connectWithIdentity(
    DirectService service,
    UniversityIdentity identity, {
    String? displayName,
    bool retainIdentity = false,
  }) => _ref.read(universityServiceOperationGateProvider).run<void>(() async {
    final UniversityIdentity value = identity.normalized;
    _requireServiceIdentity(service, value);
    final UniversityServiceAdapter adapter = _ref.read(
      universityServiceAdapterProvider(service),
    );
    await adapter.connect(value, displayName: displayName);
    if (!retainIdentity) return;

    try {
      await _ref
          .read(universityAccountControllerProvider.notifier)
          .retainVerified(value);
    } catch (error, stackTrace) {
      // The service has already persisted its own credentials/session. If the
      // optional central write fails, keeping that half-connected state would
      // make the UI claim setup failed while personal data survived. Roll it
      // back through the same canonical wipe as an explicit minus action.
      try {
        await adapter.disconnect();
      } catch (_) {
        throw const UniversityAccountFailure(
          UniversityAccountFailureKind.connectionRollbackIncomplete,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  });

  /// Validates one selected service and retains the verified identity in the
  /// same gated operation.
  Future<void> connectAndRetain(
    DirectService service,
    UniversityIdentity identity, {
    String? displayName,
  }) => connectWithIdentity(
    service,
    identity,
    displayName: displayName,
    retainIdentity: true,
  );

  /// Replaces the centrally retained identity without ever presenting data
  /// from the previous account under the new one.
  ///
  /// The selected service validates first, so rejected credentials leave the
  /// old account untouched. A changed password for the same account (same
  /// identifier, compared trimmed and case-insensitively) wipes nothing: the
  /// new secret is retained and every linked service is reconnected in place.
  /// Only a real account change (any other identifier, including a username
  /// instead of the mail address) wipes every other protocol boundary before
  /// the new identity becomes visible. After an account change only the
  /// validating service is linked; previously linked services are returned as
  /// [UniversityServiceConnectionResult.awaitingConsent] and connect again
  /// only through the user's explicit `+`.
  Future<UniversityServiceConnectionResult> replaceIdentityAndReconnect(
    DirectService validationService,
    UniversityIdentity identity, {
    String? displayName,
    bool allowCompletingMissingIdentifier = false,
  }) => _ref
      .read(universityServiceOperationGateProvider)
      .run<UniversityServiceConnectionResult>(() async {
        final UniversityIdentity input = identity.normalized;
        _requireServiceIdentity(validationService, input);

        final UniversityIdentity previous = await _ref
            .read(universityAccountControllerProvider.notifier)
            .requireIdentity();
        final bool completing =
            allowCompletingMissingIdentifier &&
            !_hasServiceIdentity(validationService, previous) &&
            input.password == previous.password;
        final bool sameAccount = _isSameAccount(previous, input) || completing;
        final UniversityIdentity replacement = sameAccount
            ? UniversityIdentity(
                email: input.hasEmail ? input.email : previous.email,
                username: input.hasUsername
                    ? input.username
                    : previous.username,
                password: input.password,
              )
            : input;
        final UniversityServiceConnectionSnapshot snapshot = _ref.read(
          universityServiceConnectionSnapshotProvider,
        );
        final UniversityServiceAdapter validationAdapter = _ref.read(
          universityServiceAdapterProvider(validationService),
        );
        // The stored display name belongs to the previous account; a
        // different account must never send mail under it.
        final String? validationDisplayName =
            displayName ??
            (sameAccount ? snapshot.displayNameFor(validationService) : null);

        // Re-entering the same secret is a service validation, not an account
        // switch. Do not disturb unrelated connections or their caches.
        if (replacement == previous.normalized) {
          await validationAdapter.connect(
            replacement,
            displayName: validationDisplayName,
          );
          return const UniversityServiceConnectionResult(
            identityChanged: false,
          );
        }

        // Existing service controllers validate remotely before replacing any
        // local credential. Thus a rejected replacement reaches no mutation.
        await validationAdapter.connect(
          replacement,
          displayName: validationDisplayName,
        );

        if (sameAccount) {
          return _replacePasswordAndReconnect(
            previous,
            replacement,
            snapshot,
            validationService: validationService,
            reconnectLinkedServices: replacement.password != previous.password,
          );
        }

        var cleanupFailed = false;
        for (final DirectService service
            in DirectService.universityIdentityServices) {
          if (service == validationService) continue;
          try {
            await _ref
                .read(universityServiceAdapterProvider(service))
                .disconnect();
          } catch (_) {
            cleanupFailed = true;
          }
        }
        if (cleanupFailed) {
          final bool restored = await _restoreSnapshot(
            previous,
            snapshot,
            validationService: validationService,
          );
          throw UniversityAccountFailure(
            restored
                ? UniversityAccountFailureKind.accountChangeCleanupIncomplete
                : UniversityAccountFailureKind.accountChangeRollbackIncomplete,
          );
        }

        try {
          await _ref
              .read(universityAccountControllerProvider.notifier)
              .retainVerified(replacement);
        } catch (error, stackTrace) {
          final bool restored = await _restoreSnapshot(
            previous,
            snapshot,
            validationService: validationService,
            restoreCentralIdentity: true,
          );
          if (!restored) {
            throw const UniversityAccountFailure(
              UniversityAccountFailureKind.accountChangeRollbackIncomplete,
            );
          }
          Error.throwWithStackTrace(error, stackTrace);
        }

        return UniversityServiceConnectionResult(
          identityChanged: true,
          awaitingConsent: <DirectService>{
            for (final DirectService service in snapshot.connected)
              if (service != validationService) service,
          },
        );
      });

  Future<bool> _restoreSnapshot(
    UniversityIdentity previous,
    UniversityServiceConnectionSnapshot snapshot, {
    required DirectService validationService,
    bool restoreCentralIdentity = false,
  }) async {
    var restored = true;
    if (restoreCentralIdentity) {
      try {
        // Secure storage deliberately deletes a partially written pair when a
        // write fails. Restore the old pair explicitly; retaining only the old
        // public state would leave the next app start without an identity.
        await _ref
            .read(universityAccountControllerProvider.notifier)
            .retainVerified(previous);
      } catch (_) {
        restored = false;
      }
    }
    // The validating adapter is the only boundary that may already hold the
    // replacement when a later mutation fails.
    try {
      await _ref
          .read(universityServiceAdapterProvider(validationService))
          .disconnect();
    } catch (_) {
      restored = false;
    }
    for (final DirectService service in snapshot.connected) {
      try {
        await _reconnectLinked(
          service,
          previous,
          displayName: snapshot.displayNameFor(service),
        );
      } catch (_) {
        restored = false;
      }
    }
    return restored;
  }

  /// A new password for the unchanged account (C-09): no personal data of
  /// another account can surface, so nothing is wiped. The verified secret
  /// replaces the central one and every linked service is reconnected in
  /// place; a failure stays with that service and keeps its local data.
  Future<UniversityServiceConnectionResult> _replacePasswordAndReconnect(
    UniversityIdentity previous,
    UniversityIdentity replacement,
    UniversityServiceConnectionSnapshot snapshot, {
    required DirectService validationService,
    bool reconnectLinkedServices = true,
  }) async {
    final UniversityAccountController account = _ref.read(
      universityAccountControllerProvider.notifier,
    );
    try {
      await account.retainVerified(replacement);
    } catch (error, stackTrace) {
      // Secure storage drops a partially written pair; put the previous one
      // back so the next start still has an identity.
      try {
        await account.retainVerified(previous);
      } catch (_) {
        throw const UniversityAccountFailure(
          UniversityAccountFailureKind.accountChangeRollbackIncomplete,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }

    final Set<DirectService> reconnected = <DirectService>{};
    final Set<DirectService> failed = <DirectService>{};
    if (reconnectLinkedServices) {
      for (final DirectService service in snapshot.connected) {
        if (service == validationService) continue;
        try {
          await _reconnectLinked(
            service,
            replacement,
            displayName: snapshot.displayNameFor(service),
          );
          reconnected.add(service);
        } catch (_) {
          failed.add(service);
        }
      }
    }
    return UniversityServiceConnectionResult(
      identityChanged: true,
      reconnectedServices: reconnected,
      failedReconnections: failed,
    );
  }

  static bool _isSameAccount(UniversityIdentity a, UniversityIdentity b) {
    bool matches(String left, String right) =>
        left.isNotEmpty &&
        right.isNotEmpty &&
        left.toLowerCase() == right.toLowerCase();
    bool conflicts(String left, String right) =>
        left.isNotEmpty && right.isNotEmpty && !matches(left, right);
    // Require at least one matching identifier; never treat two unrelated
    // partial profiles as the same account merely because their passwords match.
    return !conflicts(a.email, b.email) &&
        !conflicts(a.username, b.username) &&
        (matches(a.email, b.email) || matches(a.username, b.username));
  }

  Future<void> _reconnectLinked(
    DirectService service,
    UniversityIdentity identity, {
    String? displayName,
  }) => _ref
      .read(universityServiceAdapterProvider(service))
      .connect(identity, displayName: displayName);

  static bool _hasServiceIdentity(
    DirectService service,
    UniversityIdentity identity,
  ) => switch (service) {
    DirectService.mail => identity.hasEmail,
    DirectService.grades || DirectService.moodle => identity.hasUsername,
    DirectService.nextcloud => false,
  };

  static void _requireServiceIdentity(
    DirectService service,
    UniversityIdentity identity,
  ) {
    if (!identity.isValid || !_hasServiceIdentity(service, identity)) {
      throw const UniversityAccountFailure(
        UniversityAccountFailureKind.invalidIdentity,
      );
    }
  }

  /// Explicit `+`: reads the secret only for this call and creates only this
  /// service's credentials/session.
  Future<void> connect(DirectService service, {String? displayName}) =>
      _ref.read(universityServiceOperationGateProvider).run<void>(() async {
        final UniversityIdentity identity = await _ref
            .read(universityAccountControllerProvider.notifier)
            .requireIdentity();
        _requireServiceIdentity(service, identity);
        await _ref
            .read(universityServiceAdapterProvider(service))
            .connect(identity, displayName: displayName);
      });

  /// Explicit `−`: uses the service's canonical verified wipe and deliberately
  /// leaves the central identity untouched. The copies of shared documents
  /// go as well, even when the wipe fails: one may be this service's.
  Future<void> disconnect(DirectService service) =>
      _ref.read(universityServiceOperationGateProvider).run<void>(() async {
        try {
          await _ref
              .read(universityServiceAdapterProvider(service))
              .disconnect();
        } finally {
          unawaited(_ref.read(sharedDocumentCopiesCleanerProvider)());
        }
      });
}

final Provider<UniversityServiceConnector> universityServiceConnectorProvider =
    Provider<UniversityServiceConnector>(
      (Ref ref) => UniversityServiceConnector(ref),
    );
