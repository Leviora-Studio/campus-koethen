// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'exam_report.dart';
import 'grade_credentials.dart';

abstract interface class ExamReportGateway {
  /// Logs in with [credentials] — the SAME credentials grades already
  /// verified — re-reads the exam overview fresh, refuses if [offer] is no
  /// longer listed, then submits that one fixed button as a normal full
  /// form POST (never AJAX) and follows the resulting same-host redirect
  /// chain to the document.
  ///
  /// Throws [GradeFailure] only for a portal-structure problem; every other
  /// outcome is an [ExamReportDownloadResult].
  Future<ExamReportDownloadResult> downloadExamReport(
    GradeCredentials credentials,
    ExamReportOffer offer,
  );
}
