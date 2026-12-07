// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'chat_look.dart';
import 'community_folders.dart';
import 'talk_message.dart';
import 'talk_room.dart';
import 'talk_tags.dart';

/// Everything Talk-related the app keeps on the device.
///
/// Implemented by an encrypted `hive_ce` box only — never SharedPreferences,
/// never a backend (`docs/community-groups.md` § 6.1). Reads fail soft and
/// return null/empty so the caller keeps what it has.
abstract interface class TalkLocalStore {
  Future<List<TalkRoom>?> readRooms();
  Future<void> writeRooms(List<TalkRoom> rooms);

  /// Talk's conversation tags as last seen, for the sections offline.
  Future<List<TalkTag>?> readTags();
  Future<void> writeTags(List<TalkTag> tags);

  /// Sections of earlier versions that lived only on this device; null once
  /// they have been moved to Talk.
  Future<LocalChatSections?> readLocalSections();
  Future<void> deleteLocalSections();

  Future<List<TalkMessage>?> readMessages(String token);
  Future<void> writeMessages(String token, List<TalkMessage> messages);

  /// How far everyone has read in the chat, as last seen — kept with the
  /// messages so their read ticks are there when the chat opens.
  Future<int?> readCommonRead(String token);
  Future<void> writeCommonRead(String token, int messageId);

  /// Notification ids already shown as a local notification, newest last.
  Future<List<int>?> readNotifiedIds();
  Future<void> writeNotifiedIds(List<int> ids);

  /// Each chat's own wallpaper and colour, keyed by token. `null` when the
  /// cache cannot be read (as opposed to empty), so nothing is cleaned up
  /// on a guess.
  Future<Map<String, ChatLookOverride>?> readChatLooks();
  Future<void> writeChatLooks(Map<String, ChatLookOverride> looks);

  /// Deletes every local Talk datum, the key of the encrypted box included.
  Future<bool> wipe();
}
