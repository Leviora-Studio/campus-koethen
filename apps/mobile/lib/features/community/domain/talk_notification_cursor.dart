// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The ids of Talk hints already shown as a local notification, newest last.
///
/// Written only by the background check. It lives in the keychain/keystore
/// next to the Talk app password, not in the Talk cache: the headless
/// background engine is a second isolate, and a `hive_ce` box must not be
/// open in two isolates at once (`docs/community-groups.md` § 8).
abstract interface class TalkNotificationCursor {
  /// `null` when nothing was remembered yet or the value cannot be read; the
  /// next run then only records a baseline.
  Future<List<int>?> read();
  Future<void> write(List<int> ids);

  /// Forgets every id, as signing out does.
  Future<void> clear();
}
