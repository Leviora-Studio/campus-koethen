// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/session_guard.dart';
import '../domain/clock.dart';
import '../domain/grade.dart';
import '../domain/grade_cache_store.dart';
import '../domain/grade_credential_store.dart';
import '../domain/grade_credentials.dart';
import '../domain/grade_failure.dart';
import '../domain/grade_portal.dart';
import '../domain/grade_portal_store.dart';
import '../domain/grades_gateway.dart';
import 'grades_providers.dart';

/// Public account state — deliberately carries ONLY the username and the
/// active portal, never the password, so nothing downstream can leak the
/// secret.
class GradeAccountState {
  const GradeAccountState({this.username, this.activePortal});

  final String? username;

  /// The portal this account was set up on. `null` while signed out.
  final GradePortal? activePortal;

  bool get isSignedIn => username != null;

  @override
  String toString() =>
      'GradeAccountState(signedIn: $isSignedIn, portal: ${activePortal?.name})';
}

/// The order setup tries the two separately scoped portals.
const List<GradePortal> kGradePortalTryOrder = <GradePortal>[
  GradePortal.hisInOne,
  GradePortal.hisQisLegacy,
];
const int kMaxSetupLoginAttempts = 2;

/// Owns setup, portal selection and removal of the exam-portal account.
///
/// Credentials live only in secure storage; the password is read from there
/// just before a portal call and is never held in a field or in the state.
class GradeAccountController extends AsyncNotifier<GradeAccountState> {
  GradeCredentialStore get _store => ref.read(gradeCredentialStoreProvider);
  GradePortalStore get _portalStore => ref.read(gradePortalStoreProvider);
  GradeCacheStore get _cache => ref.read(gradeCacheStoreProvider);
  Clock get _clock => ref.read(gradeClockProvider);
  SessionGuard<({String username, GradePortal portal})> get _sessions =>
      ref.read(gradeSessionGuardProvider);

  /// Advanced by every [deleteEverything], before its first await.
  ///
  /// Setup, re-authentication and a portal switch each take several awaits —
  /// a portal login alone takes seconds — and none of them is a sync the
  /// session guard could drain. They capture this value when they start and
  /// write nothing once a deletion has begun since, so a deletion the user
  /// asked for meanwhile is never undone by their late result.
  int _deletions = 0;

  /// Deletions still running. One that began before the operation did must
  /// not be undone by it either.
  int _runningDeletions = 0;

  /// Serializes local credential/portal/cache writes against [deleteEverything]
  /// so a deletion that starts mid-write always wipes AFTER the write finishes.
  Future<void> _mutationChain = Future<void>.value();

  Future<T> _serializedMutation<T>(Future<T> Function() action) {
    final Future<T> result = _mutationChain.then((_) => action());
    _mutationChain = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _ensureNoDeletionSince(int deletions) {
    if (deletions != _deletions || _runningDeletions > 0) {
      throw const SessionInvalidated();
    }
  }

  GradesGateway _gatewayFor(GradePortal portal) =>
      portal == GradePortal.hisInOne
      ? ref.read(hisInOneGatewayProvider)
      : ref.read(legacyQisGatewayProvider);

  @override
  Future<GradeAccountState> build() async {
    final GradeCredentials? stored = await _store.read();
    if (stored == null) {
      await _sessions.invalidateAndWait();
      return const GradeAccountState();
    }
    final GradePortal portal =
        await _portalStore.read() ?? GradePortal.hisQisLegacy;
    _sessions.activate((username: stored.username, portal: portal));
    return GradeAccountState(username: stored.username, activePortal: portal);
  }

  /// Reads the stored credentials for a portal call, or throws if signed out.
  Future<GradeCredentials> requireCredentials() async {
    final GradeCredentials? stored = await _store.read();
    if (stored == null) {
      throw const GradeFailure(GradeFailureKind.invalidCredentials);
    }
    return stored;
  }

  /// Sets up the account. Students do not know which portal their programme
  /// uses, so setup tries the enabled portals of [kGradePortalTryOrder] and
  /// keeps the FIRST that both logs in AND returns a non-empty Notenspiegel.
  /// A portal that logs in but returns an empty report is remembered and the
  /// next portal is tried; if every portal is empty, the first one that logged
  /// in stays active (the "no grades yet" state covers that case).
  ///
  /// One login attempt per enabled portal, never more. A failure specific to
  /// ONE portal lets the next portal be tried; a failure of the DEVICE side
  /// aborts immediately.
  ///
  /// Verifies before persisting: wrong credentials are never written. Returns
  /// the fetched report. Throws [GradeFailure] on any problem.
  Future<GradeReport> signIn({
    required String username,
    required String password,
  }) async {
    final String user = normalizeUsername(username);
    if (!isValidUsername(user) || !isValidPassword(password)) {
      throw const GradeFailure(GradeFailureKind.invalidCredentials);
    }
    final GradeCredentials credentials = GradeCredentials(
      username: user,
      password: password,
    );
    final int deletions = _deletions;

    GradePortal? emptyButLoggedInPortal;
    GradeReport? emptyButLoggedInReport;
    GradeFailure? lastPortalFailure;

    for (final GradePortal portal in kGradePortalTryOrder) {
      try {
        final GradeReport report = await _gatewayFor(portal)
            .fetchGrades(credentials);
        if (!report.isEmpty) {
          return await _persist(portal, credentials, report, deletions);
        }
        emptyButLoggedInPortal ??= portal;
        emptyButLoggedInReport ??= report;
      } on GradeFailure catch (e) {
        if (!_isPortalSpecific(e.kind)) {
          rethrow; // a device-side failure aborts setup immediately
        }
        lastPortalFailure = e;
      }
    }

    if (emptyButLoggedInPortal != null) {
      return _persist(
        emptyButLoggedInPortal,
        credentials,
        emptyButLoggedInReport!,
        deletions,
      );
    }
    throw lastPortalFailure ??
        const GradeFailure(GradeFailureKind.invalidCredentials);
  }

  /// Whether a failure says something about ONE portal (so the next one is
  /// still worth a try) rather than about the device/connection.
  static bool _isPortalSpecific(GradeFailureKind kind) => switch (kind) {
    GradeFailureKind.invalidCredentials ||
    GradeFailureKind.portalStructureChanged ||
    GradeFailureKind.portalUnavailable ||
    GradeFailureKind.sessionExpired ||
    GradeFailureKind.temporarilyUnavailable => true,
    GradeFailureKind.networkUnavailable ||
    GradeFailureKind.timeout ||
    GradeFailureKind.tlsOrHostRejected ||
    GradeFailureKind.secureStorageUnavailable ||
    GradeFailureKind.cacheUnavailable ||
    GradeFailureKind.unknown => false,
  };

  Future<GradeReport> _persist(
    GradePortal portal,
    GradeCredentials credentials,
    GradeReport report,
    int deletions,
  ) async {
    _ensureNoDeletionSince(deletions);
    final bool wasSignedIn = state.value?.isSignedIn ?? false;
    try {
      await _sessions.invalidateAndWait();
      _ensureNoDeletionSince(deletions);
      // Clear grades' own report before publishing or persisting the new
      // account. Otherwise a failed write could leave account B paired with
      // account A's last successful report on disk.
      await _cache.clear();
      _ensureNoDeletionSince(deletions);
      await _serializedMutation<void>(() async {
        _ensureNoDeletionSince(deletions);
        await _store.write(credentials);
        try {
          await _portalStore.write(portal);
        } catch (_) {
          // Without a stored choice the next start would silently move these
          // credentials to HISinOne, although setup reported a failure. Roll
          // the just-written credentials back (the store's clear is verified)
          // so a failed setup leaves no account behind.
          await _store.clear();
          rethrow;
        }
        final DateTime now = _clock.now();
        await _cache.writeReport(report);
        await _cache.writeLastSuccessfulSync(now);
        await _cache.writeLastAttemptedSync(now);
        // A deletion queued behind this critical section clears all of it next.
        _ensureNoDeletionSince(deletions);

        _sessions.activate((username: credentials.username, portal: portal));

        // The grades controller watches this state, so publishing it rebuilds the
        // overview onto the fresh cache — no manual invalidation needed.
        state = AsyncData(
          GradeAccountState(
            username: credentials.username,
            activePortal: portal,
          ),
        );
      });
      return report;
    } on SessionInvalidated {
      rethrow;
    } catch (error, stackTrace) {
      if (wasSignedIn && deletions == _deletions && _runningDeletions == 0) {
        // Once local replacement begins, any failure can leave the former
        // credential/cache pair incomplete. Never present that old account as
        // a successful connection under the new central identity.
        state = AsyncError<GradeAccountState>(error, stackTrace);
      }
      rethrow;
    }
  }

  /// Replaces the stored password after a portal-side password change.
  ///
  /// The banner that reports `invalidCredentials` used to offer only "delete
  /// credentials and local grades", which reads as "lose your grades" — so
  /// the safe recovery from a routine password change looked like the
  /// destructive option. This is the non-destructive one: it verifies against
  /// the portal the account is already on, rewrites only the credentials, and
  /// leaves the cached report, its key and every timestamp untouched.
  ///
  /// The report fetched for that verification is deliberately discarded: the
  /// caller follows up with `gradesControllerProvider.notifier.refresh()`,
  /// whose empty-report guard and "new grade" diff against the persisted
  /// cache are the only path that may replace the cached report. Writing it
  /// here bypassed both — an empty answer could wipe the grades, and a grade
  /// entered while the password was outdated was never announced.
  ///
  /// The portal is NOT re-detected. A password change does not move an
  /// account between portals, and re-running detection here would spend a
  /// second login attempt on the wrong host.
  ///
  /// Throws [GradeFailure] and writes nothing when the portal rejects the new
  /// password.
  Future<void> reauthenticate({required String password}) async {
    final GradeAccountState current = state.value ?? const GradeAccountState();
    final String? username = current.username;
    final GradePortal? portal = current.activePortal;
    if (username == null || portal == null) {
      throw const GradeFailure(GradeFailureKind.invalidCredentials);
    }
    if (!isValidPassword(password)) {
      throw const GradeFailure(GradeFailureKind.invalidCredentials);
    }
    final GradeCredentials credentials = GradeCredentials(
      username: username,
      password: password,
    );
    final int deletions = _deletions;
    // Verified before it is persisted, exactly as in setup: a password that
    // the portal rejects is never written to secure storage.
    await _gatewayFor(portal).fetchGrades(credentials);
    _ensureNoDeletionSince(deletions);

    // A sync still running with the outdated password must neither publish
    // its failure over the fresh credentials nor keep the follow-up refresh
    // from starting, so it is drained first.
    await _sessions.invalidateAndWait();
    _ensureNoDeletionSince(deletions);
    await _serializedMutation<void>(() async {
      _ensureNoDeletionSince(deletions);
      try {
        await _store.write(credentials);
      } catch (error, stackTrace) {
        // A failed secure-storage write can leave no usable credentials
        // behind. Never keep presenting the account as connected over that.
        if (deletions == _deletions && _runningDeletions == 0) {
          state = AsyncError<GradeAccountState>(error, stackTrace);
        }
        rethrow;
      }
      // A deletion queued behind this critical section clears it next; the
      // signed-out session it leaves must stay that way.
      _ensureNoDeletionSince(deletions);
      _sessions.activate((username: username, portal: portal));
    });
  }

  /// Switches to the other exam portal. Persists the new choice, discards the
  /// local cache (a report from the other portal must never be shown as if it
  /// were current) and leaves it to the caller to trigger a fresh sync (e.g.
  /// `gradesControllerProvider.notifier.refresh()`).
  Future<void> switchPortal(GradePortal target) async {
    final GradeAccountState current = state.value ?? const GradeAccountState();
    if (!current.isSignedIn) return;
    final String username = current.username!;
    final GradePortal? previous = current.activePortal;
    final int deletions = _deletions;

    await _sessions.invalidateAndWait();
    _ensureNoDeletionSince(deletions);

    // The cache is cleared FIRST and its failure is fatal to the switch. The
    // old order wrote the new portal, swallowed a failed clear, and — if the
    // follow-up sync then failed too, which offline it will — showed the
    // previous portal's grades under the new portal's name. That is exactly
    // the confusion `docs/grades.md` rules out.
    try {
      await _cache.clear();
      _ensureNoDeletionSince(deletions);
    } on SessionInvalidated {
      rethrow;
    } catch (_) {
      // Restoring would undo a deletion that ran during the wipe.
      _ensureNoDeletionSince(deletions);
      if (previous != null) {
        _sessions.activate((username: username, portal: previous));
      }
      state = AsyncData(
        GradeAccountState(username: username, activePortal: previous),
      );
      rethrow;
    }
    await _serializedMutation<void>(() async {
      _ensureNoDeletionSince(deletions);
      try {
        await _portalStore.write(target);
      } catch (error, stackTrace) {
        // A failed secure-storage write leaves the stored choice unknown.
        // Neither portal may be presented as current; the account screen's
        // retry re-reads the authoritative value from secure storage.
        if (deletions == _deletions && _runningDeletions == 0) {
          state = AsyncError<GradeAccountState>(error, stackTrace);
        }
        rethrow;
      }
      _ensureNoDeletionSince(deletions);
      _sessions.activate((username: username, portal: target));
      state = AsyncData(
        GradeAccountState(username: username, activePortal: target),
      );
    });
  }

  /// "Delete credentials and local grades": wipes secure storage, the
  /// portal choice, the encrypted cache, its key and all sync timestamps, then
  /// resets the state.
  ///
  /// Throws a typed secure-storage or cache failure when anything is left
  /// behind. It used to swallow clears, so a failed wipe still reported
  /// "signed out" while encrypted grades or their key remained on the device.
  /// The state is only reset once every step has actually succeeded.
  Future<void> deleteEverything() async {
    _deletions++;
    _runningDeletions++;
    try {
      await _serializedMutation<void>(_deleteEverything);
    } finally {
      _runningDeletions--;
    }
  }

  Future<void> _deleteEverything() async {
    // Stop accepting work first and wait for every already-started sync. The
    // verified wipe then necessarily happens after its final possible write.
    await _sessions.invalidateAndWait();

    // Every store is attempted even if an earlier one fails: a partial wipe
    // that removed more is strictly better than stopping at the first error.
    // What is not allowed is reporting success afterwards.
    GradeFailure? failure;
    try {
      await _store.clear();
    } catch (error) {
      failure ??= error is GradeFailure
          ? error
          : const GradeFailure(GradeFailureKind.secureStorageUnavailable);
    }
    try {
      await _portalStore.clear();
    } catch (error) {
      failure ??= error is GradeFailure
          ? error
          : const GradeFailure(GradeFailureKind.secureStorageUnavailable);
    }
    try {
      await _cache.clear();
    } catch (error) {
      failure ??= error is GradeFailure
          ? error
          : const GradeFailure(GradeFailureKind.cacheUnavailable);
    }
    if (failure != null) {
      throw failure;
    }
    state = const AsyncData(GradeAccountState());
  }
}

final AsyncNotifierProvider<GradeAccountController, GradeAccountState>
gradeAccountControllerProvider =
    AsyncNotifierProvider<GradeAccountController, GradeAccountState>(
      GradeAccountController.new,
      // No Riverpod auto-retry: a failed build() must surface immediately,
      // not after several silent, exponentially-delayed background retries —
      // the same convention every other controller in this app follows.
      retry: (_, _) => null,
    );
