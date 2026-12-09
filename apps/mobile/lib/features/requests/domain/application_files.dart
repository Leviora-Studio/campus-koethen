// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The four file fields an application draft of an earlier version could hold.
///
/// New finance applications are filed in the browser (AGENTS.md §2); nothing
/// here picks, checks or sends a file. The slots remain because a draft still
/// stored on a device names its files by them, and those files have to stay
/// findable to be deleted with it.
///
/// [field] is the storage key and must not change.
enum ApplicationFileSlot {
  financeRequest(field: 'finance_request'),
  studentCard(field: 'student_card'),
  annexA(field: 'annex_a'),
  annexB(field: 'annex_b');

  const ApplicationFileSlot({required this.field});

  /// Stable storage key, never the enum index.
  final String field;

  static ApplicationFileSlot? fromStorage(String? value) {
    for (final ApplicationFileSlot slot in ApplicationFileSlot.values) {
      if (slot.field == value) return slot;
    }
    return null;
  }
}
