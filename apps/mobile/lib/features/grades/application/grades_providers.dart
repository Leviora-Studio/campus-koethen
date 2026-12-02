// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/prefs/preference_keys.dart';
import '../../../core/prefs/settings_controller.dart';
import '../../../core/security/session_guard.dart';
import '../data/encrypted_grade_cache.dart';
import '../data/his_in_one_grades_gateway.dart';
import '../data/legacy_qis_gateway.dart';
import '../data/secure_grade_credential_store.dart';
import '../data/secure_grade_portal_store.dart';
import '../domain/clock.dart';
import '../domain/exam_report_gateway.dart';
import '../domain/grade_cache_store.dart';
import '../domain/grade_credential_store.dart';
import '../domain/grade_portal.dart';
import '../domain/grade_portal_store.dart';
import '../domain/grades_gateway.dart';
import '../domain/his_in_one_profile.dart';
import '../domain/legacy_qis_profile.dart';
import 'grade_account_controller.dart';

/// One personal-data store whose lifetime is tied to the grades account.
///
/// The callback must first invalidate and drain its own in-flight writers and
/// only then perform a verified wipe. Runtime wiring registers the HISinOne
/// student-service cache; the empty default keeps the grades feature reusable
/// and makes the dependency explicit in tests.
typedef GradeLinkedPersonalDataWiper = Future<void> Function();

final Provider<List<GradeLinkedPersonalDataWiper>>
gradeLinkedPersonalDataWipersProvider =
    Provider<List<GradeLinkedPersonalDataWiper>>(
      (Ref ref) => const <GradeLinkedPersonalDataWiper>[],
    );

/// The pinned legacy HIS-QIS endpoints (host allowlist).
final Provider<LegacyQisProfile> legacyQisProfileProvider =
    Provider<LegacyQisProfile>((Ref ref) => const LegacyQisProfile());

/// The pinned HISinOne endpoints (own, separate host allowlist).
final Provider<HisInOneProfile> hisInOneProfileProvider =
    Provider<HisInOneProfile>((Ref ref) => const HisInOneProfile());

/// QIS credentials in the device keychain/keystore. Overridden in tests.
final Provider<GradeCredentialStore> gradeCredentialStoreProvider =
    Provider<GradeCredentialStore>((Ref ref) => SecureGradeCredentialStore());

/// The active portal choice, in the same secure storage as the credentials.
/// Overridden in tests.
final Provider<GradePortalStore> gradePortalStoreProvider =
    Provider<GradePortalStore>((Ref ref) => SecureGradePortalStore());

/// The legacy HIS-QIS gateway.
final Provider<GradesGateway> legacyQisGatewayProvider =
    Provider<GradesGateway>(
      (Ref ref) => LegacyQisGradesGateway(ref.watch(legacyQisProfileProvider)),
    );

/// The HISinOne gateway.
final Provider<GradesGateway> hisInOneGatewayProvider = Provider<GradesGateway>(
  (Ref ref) => HisInOneGradesGateway(ref.watch(hisInOneProfileProvider)),
);

/// The exam-overview page's own "Bescheinigungen" print buttons — HISinOne
/// only, exactly like `studentServiceGatewayProvider` is HISinOne only. The
/// UI gates on `GradeAccountState.activePortal == GradePortal.hisInOne`
/// before ever using this, the same way it gates student-service.
final Provider<ExamReportGateway> examReportGatewayProvider =
    Provider<ExamReportGateway>(
      (Ref ref) => HisInOneGradesGateway(ref.watch(hisInOneProfileProvider)),
    );

/// The developer option that switches the legacy HIS-QIS portal back on for
/// one installation (ten quick taps in the grades area), so it can be
/// validated on a real device without enabling it for every user.
class GradesLegacyQisDeveloperUnlock extends Notifier<bool> {
  @override
  bool build() =>
      ref
          .watch(keyValueStoreProvider)
          .getInt(PreferenceKeys.gradesLegacyQisDeveloperUnlock) ==
      1;

  Future<void> unlock() async {
    state = true;
    await ref
        .read(keyValueStoreProvider)
        .setInt(PreferenceKeys.gradesLegacyQisDeveloperUnlock, 1);
  }
}

final NotifierProvider<GradesLegacyQisDeveloperUnlock, bool>
gradesLegacyQisDeveloperUnlockProvider =
    NotifierProvider<GradesLegacyQisDeveloperUnlock, bool>(
      GradesLegacyQisDeveloperUnlock.new,
    );

/// Whether [GradePortal] is switched off on this installation: switched off
/// by default ([GradePortalAvailability.isTemporarilyUnavailable]) and not
/// unlocked by the developer option.
final gradePortalUnavailableProvider = Provider.family<bool, GradePortal>(
  (Ref ref, GradePortal portal) =>
      portal.isTemporarilyUnavailable &&
      !(portal == GradePortal.hisQisLegacy &&
          ref.watch(gradesLegacyQisDeveloperUnlockProvider)),
);

/// The gateway for the account's ACTIVE portal (HISinOne, the standard
/// portal, while no choice is known or while the active portal is switched
/// off — a switched-off account is stopped by [GradesScreen] before a sync
/// can start). A single Riverpod override on this provider (as tests do)
/// replaces the whole resolution, so existing gateway fakes keep working.
final Provider<GradesGateway> gradesGatewayProvider = Provider<GradesGateway>((
  Ref ref,
) {
  final GradePortal portal =
      ref.watch(gradeAccountControllerProvider).value?.activePortal ??
      GradePortal.hisInOne;
  return portal == GradePortal.hisQisLegacy &&
          !ref.watch(gradePortalUnavailableProvider(portal))
      ? ref.watch(legacyQisGatewayProvider)
      : ref.watch(hisInOneGatewayProvider);
});

/// The encrypted local grade cache. Overridden in tests.
final Provider<GradeCacheStore> gradeCacheStoreProvider =
    Provider<GradeCacheStore>((Ref ref) => EncryptedGradeCache());

/// Injectable clock so the 24-hour policy is testable.
final Provider<Clock> gradeClockProvider = Provider<Clock>(
  (Ref ref) => const SystemClock(),
);

/// Coordinates portal work with account removal/replacement.
final Provider<SessionGuard<({String username, GradePortal portal})>>
gradeSessionGuardProvider =
    Provider<SessionGuard<({String username, GradePortal portal})>>(
      (Ref ref) => SessionGuard<({String username, GradePortal portal})>(),
    );
