// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/network/uri_segments.dart';
import 'grade_portal.dart';
import 'grade_portal_profile.dart';

/// The pinned HISinOne exam-portal endpoints of Hochschule Anhalt.
///
/// This is the single source of truth for the ONE host the HISinOne gateway is
/// allowed to talk to — deliberately a SEPARATE allowlist from the legacy
/// HIS-QIS portal ([LegacyQisProfile]).
class HisInOneProfile implements GradePortalProfile {
  const HisInOneProfile();

  @override
  GradePortal get portal => GradePortal.hisInOne;

  @override
  String get scheme => 'https';

  @override
  String get host => 'sscportal.ssc.hs-anhalt.de';

  @override
  String get baseUrl => 'https://sscportal.ssc.hs-anhalt.de';

  @override
  String get portalUrl =>
      'https://sscportal.ssc.hs-anhalt.de/qisserver/rds?state=user&type=0';

  @override
  String get loginUrl =>
      'https://sscportal.ssc.hs-anhalt.de/qisserver/rds'
      '?state=user&type=1&category=auth.login';

  @override
  String get logoutUrl =>
      'https://sscportal.ssc.hs-anhalt.de/qisserver/rds'
      '?state=user&type=3&category=auth.logout';

  static const String _examOverviewPath =
      '/qisserver/pages/sul/examAssessment/personExamsReadonly.xhtml';

  /// The exam overview page (tree, collapsed on load).
  String get examOverviewUrl =>
      'https://sscportal.ssc.hs-anhalt.de$_examOverviewPath'
      '?_flowId=examsOverviewForPerson-flow';

  @override
  bool allows(Uri uri) => gradePortalAllows(uri, scheme: scheme, host: host);

  /// Restricts form POST actions taken from the exam overview HTML to the exact
  /// read-only exam overview path on the pinned portal host.
  bool allowsExamOverviewAction(Uri uri) =>
      allows(uri) && uri.path == _examOverviewPath && !uri.hasFragment;

  /// The separate host allowed only after the portal issues a document redirect.
  static const String documentDownloadHost =
      'untrust-sscportal.ssc.hs-anhalt.de';

  bool Function(Uri uri) examReportDownloadRoute() {
    bool entered = false;
    return (Uri uri) {
      if (!entered) {
        if (_isDocDownloadRequest(uri, host)) {
          entered = true;
          return true;
        }
        return gradePortalAllows(uri, scheme: scheme, host: host) &&
            uri.path == _examOverviewPath;
      }
      return _isDocDownloadRequest(uri, documentDownloadHost);
    };
  }

  bool _isDocDownloadRequest(Uri uri, String expectedHost) {
    // Host and path first: the query of a foreign address is none of this
    // route's business, and decoding one that is not UTF-8 throws.
    if (!gradePortalAllows(uri, scheme: scheme, host: expectedHost) ||
        uri.path != '/qisserver/rds' ||
        uri.hasFragment) {
      return false;
    }
    final List<String>? states = decodedQueryParametersAll(uri)?['state'];
    return states != null &&
        states.length == 1 &&
        states.single == 'docdownload';
  }
}
