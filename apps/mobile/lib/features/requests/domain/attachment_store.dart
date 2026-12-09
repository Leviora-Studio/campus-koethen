// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'request_drafts.dart';

/// Port: where the files of application drafts from an earlier version lie.
///
/// Such a draft can hold a **copy of a student card**, stored encrypted. The
/// app no longer files applications itself (AGENTS.md §2), so this port can
/// neither store a file nor hand one back: all that is left to do with these
/// copies is to remove them.
abstract interface class AttachmentStore {
  /// Removes one entry. Never touches the user's original file.
  Future<void> delete(RequestAttachment attachment);

  /// Removes several entries — the files of a draft that is being deleted.
  Future<void> deleteAll(Iterable<RequestAttachment> attachments);

  /// Removes the whole store, its key included, and confirms it is gone.
  ///
  /// Also the sweep for orphaned bytes (SET-3): an app killed between storing
  /// a file and saving its draft left bytes nothing references, and no other
  /// path could remove them.
  Future<bool> wipeEverything();
}
