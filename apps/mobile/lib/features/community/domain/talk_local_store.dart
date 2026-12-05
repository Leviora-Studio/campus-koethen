// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'community_folders.dart';
import 'talk_message.dart';
import 'talk_room.dart';

/// Everything Talk-related the app keeps on the device.
///
/// Implemented by an encrypted `hive_ce` box only — never SharedPreferences,
/// never a backend (`docs/community-groups.md` § 6.1). Reads fail soft and
/// return null/empty so the caller keeps what it has.
abstract interface class TalkLocalStore {
  Future<List<TalkRoom>?> readRooms();
  Future<void> writeRooms(List<TalkRoom> rooms);

  Future<ChatFolders> readFolders();
  Future<void> writeFolders(ChatFolders folders);

  Future<List<TalkMessage>?> readMessages(String token);
  Future<void> writeMessages(String token, List<TalkMessage> messages);

  /// Notification ids already shown as a local notification, newest last.
  Future<List<int>?> readNotifiedIds();
  Future<void> writeNotifiedIds(List<int> ids);

  /// Deletes every local Talk datum, the key of the encrypted box included.
  Future<bool> wipe();
}
