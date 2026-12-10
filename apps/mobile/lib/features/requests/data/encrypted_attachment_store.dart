// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/cache/encrypted_box.dart';
import '../domain/attachment_store.dart';
import '../domain/request_drafts.dart';

/// The encrypted box in which an earlier version kept the files of
/// application drafts — a copy of a **student card** among them.
///
/// Nothing is stored or read here any more; this class only removes what is
/// still there. The layout it has to recognise is the one that version wrote:
/// one entry under the attachment's identifier and, for a file stored in
/// chunks, further entries named `<identifier>.chunk.<n>`.
///
/// The user's **original file is never touched**: this store only ever owned
/// its own copy.
class EncryptedAttachmentStore implements AttachmentStore {
  EncryptedAttachmentStore({EncryptedBox? box}) : _box = box ?? defaultBox();

  /// The production box.
  ///
  /// Not a cache: it holds copies of what the person once picked, the student
  /// card included. A box its valid key cannot open is kept for a retry or
  /// the deliberate wipe, never recreated empty (docs/requests.md §8).
  static EncryptedBox defaultBox() => EncryptedBox(
    boxName: 'campus_request_files_v1',
    keyStorageKey: 'campus_request_files_key_v1',
    discardUnreadable: false,
  );

  final EncryptedBox _box;
  bool _wiped = false;

  /// Deletes everything and keeps this instance closed afterwards. The next
  /// generation gets a fresh store (see `requestsDataGenerationProvider`).
  @override
  Future<bool> wipeEverything() async {
    final EncryptedBoxWipeResult wiped = await _box.wipeAndSeal();
    if (wiped.isComplete) _wiped = true;
    return wiped.isComplete;
  }

  @override
  Future<void> delete(RequestAttachment attachment) =>
      _deleteOwnedKeys(attachment.path);

  @override
  Future<void> deleteAll(Iterable<RequestAttachment> attachments) async {
    for (final RequestAttachment attachment in attachments) {
      await delete(attachment);
    }
  }

  Future<void> _deleteOwnedKeys(String id) async {
    if (_wiped) return;
    final List<String> owned = (await _box.keysChecked())
        .where((String key) => key == id || key.startsWith('$id.chunk.'))
        .toList(growable: false);
    for (final String key in owned) {
      await _box.deleteChecked(key);
    }
  }
}
