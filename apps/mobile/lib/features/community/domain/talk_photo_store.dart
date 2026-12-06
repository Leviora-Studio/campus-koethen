// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'talk_message.dart';

/// The photos of the chats, kept on the device so a chat shows them at
/// once after the app was closed, instead of fetching each one again.
///
/// Implemented by an encrypted `hive_ce` box only, like every other Talk
/// content (`docs/community-groups.md` § 6.1). Reads and writes fail soft:
/// a store that cannot answer only means the photo is fetched from Talk.
abstract interface class TalkPhotoStore {
  /// The stored bytes of [file]; `null` if none are kept.
  Future<Uint8List?> read(TalkSharedFile file);

  /// Keeps [bytes] for [file], making room by dropping the photos shown
  /// least recently. Photos too large for the store are not kept.
  Future<void> write(TalkSharedFile file, Uint8List bytes);

  /// Removes every kept photo and the key, and verifies both are gone.
  /// Afterwards this instance keeps nothing more.
  Future<bool> wipe();
}
