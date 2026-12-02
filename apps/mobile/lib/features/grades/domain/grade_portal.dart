// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The exam portal an account talks to. Hochschule Anhalt runs both in
/// parallel; a student's account lives on exactly one of them, decided once
/// during setup and persisted from then on.
enum GradePortal {
  /// The legacy HIS-QIS portal (`service.ssc.hs-anhalt.de`, flat HTML table).
  hisQisLegacy,

  /// The newer HISinOne/JSF-MyFaces portal (`sscportal.ssc.hs-anhalt.de`,
  /// hierarchical exam tree).
  hisInOne,
}

extension GradePortalAvailability on GradePortal {
  /// HIS-QIS has no stable machine-readable API. Its HTML parser is therefore
  /// deliberately switched off until the legacy portal can be supported
  /// reliably again. Existing credentials remain available solely for the
  /// canonical local wipe; no request may be sent to the legacy host.
  bool get isTemporarilyUnavailable => this == GradePortal.hisQisLegacy;
}
