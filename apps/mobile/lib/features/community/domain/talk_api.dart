// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import '../../../core/documents/app_document.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import 'talk_capabilities.dart';
import 'talk_message.dart';
import 'talk_poll.dart';
import 'talk_room.dart';
import 'talk_tags.dart';
import 'talk_user_status.dart';

/// A file chosen with the system picker for sending into a chat.
class TalkUploadFile {
  const TalkUploadFile({
    required this.filename,
    required this.mediaType,
    required this.length,
    required this.openRead,
  });

  final String filename;
  final String mediaType;
  final int length;
  final Stream<Uint8List> Function() openRead;
}

/// Every call the app makes to Nextcloud Talk. Implemented by the one HTTP
/// client that enforces the host policy (`docs/community-groups.md` § 6).
abstract interface class TalkApi {
  Future<TalkCapabilities> capabilities(NextcloudCredential credential);

  Future<List<TalkRoom>> rooms(NextcloudCredential credential);

  Future<List<TalkRoom>> listedRooms(
    NextcloudCredential credential, {
    String searchTerm = '',
  });

  Future<TalkRoom> room(NextcloudCredential credential, String token);

  Future<TalkRoom> join(NextcloudCredential credential, String token);

  Future<void> leave(NextcloudCredential credential, String token);

  /// Uploads a square PNG as the group picture (moderators only).
  Future<TalkRoom> setAvatar(
    NextcloudCredential credential,
    String token,
    Uint8List png,
  );

  Future<TalkRoom> deleteAvatar(NextcloudCredential credential, String token);

  /// The custom picture as PNG or JPEG bytes; `null` for anything else.
  Future<Uint8List?> avatar(NextcloudCredential credential, String token);

  /// Deletes the conversation for every member (moderators only).
  Future<void> deleteRoom(NextcloudCredential credential, String token);

  Future<TalkRoom> createGroup(NextcloudCredential credential, String name);

  /// Opens the one-to-one chat with [userId]; Talk returns the existing one
  /// when there is one.
  Future<TalkRoom> createOneToOne(
    NextcloudCredential credential,
    String userId,
  );

  /// Sets the default permissions of every non-moderator (moderators only).
  Future<void> setDefaultPermissions(
    NextcloudCredential credential,
    String token,
    int permissions,
  );

  Future<void> setDescription(
    NextcloudCredential credential,
    String token,
    String description,
  );

  /// 0 participants only, 1 regular users of the instance.
  Future<void> setListable(
    NextcloudCredential credential,
    String token,
    int scope,
  );

  Future<List<TalkParticipant>> participants(
    NextcloudCredential credential,
    String token,
  );

  Future<void> addParticipant(
    NextcloudCredential credential,
    String token,
    String userId,
  );

  Future<void> promoteModerator(
    NextcloudCredential credential,
    String token,
    int attendeeId,
  );

  Future<void> setNotificationLevel(
    NextcloudCredential credential,
    String token,
    TalkNotificationLevel level,
  );

  Future<void> setFavorite(
    NextcloudCredential credential,
    String token,
    bool favorite,
  );

  Future<void> setArchived(
    NextcloudCredential credential,
    String token,
    bool archived,
  );

  /// The account's conversation tags (capability `conversation-tags`), the
  /// built-in "favorites" and "other" included, in Talk's order.
  Future<List<TalkTag>> tags(NextcloudCredential credential);

  Future<TalkTag> createTag(NextcloudCredential credential, String name);

  Future<TalkTag> renameTag(
    NextcloudCredential credential,
    String id,
    String name,
  );

  /// Talk also takes the tag off every chat.
  Future<void> deleteTag(NextcloudCredential credential, String id);

  /// [orderedIds] is the new order of every tag; answers with all tags.
  Future<List<TalkTag>> reorderTags(
    NextcloudCredential credential,
    List<String> orderedIds,
  );

  Future<TalkTag> setTagCollapsed(
    NextcloudCredential credential,
    String id,
    bool collapsed,
  );

  /// Gives the chat exactly [tagIds]; answers with the updated chat.
  Future<TalkRoom> setRoomTags(
    NextcloudCredential credential,
    String token,
    List<String> tagIds,
  );

  /// History before [beforeMessageId] (newest first), or, with
  /// [lookIntoFuture], a long poll for messages after it.
  Future<TalkChatPage> messages(
    NextcloudCredential credential,
    String token, {
    int? lastKnownMessageId,
    bool lookIntoFuture = false,
    int limit = 100,
    Future<void>? canceled,
  });

  /// [silent] sends without notifying anyone (capability `silent-send`).
  Future<TalkMessage> send(
    NextcloudCredential credential,
    String token,
    String message, {
    int? replyTo,
    required String referenceId,
    bool silent = false,
  });

  /// The account's reminder for a message, `null` when there is none
  /// (capability `remind-me-later`).
  Future<DateTime?> reminder(
    NextcloudCredential credential,
    String token,
    int messageId,
  );

  /// Talk notifies the account about the message at [at].
  Future<void> setReminder(
    NextcloudCredential credential,
    String token,
    int messageId,
    DateTime at,
  );

  Future<void> deleteReminder(
    NextcloudCredential credential,
    String token,
    int messageId,
  );

  /// Who reacted with which emoji, in Talk's order.
  Future<Map<String, List<TalkReactor>>> reactionDetails(
    NextcloudCredential credential,
    String token,
    int messageId,
  );

  Future<TalkMessage> edit(
    NextcloudCredential credential,
    String token,
    int messageId,
    String message,
  );

  Future<void> delete(
    NextcloudCredential credential,
    String token,
    int messageId,
  );

  Future<void> setReadMarker(
    NextcloudCredential credential,
    String token,
    int messageId,
  );

  Future<List<TalkUserSuggestion>> mentionSuggestions(
    NextcloudCredential credential,
    String token,
    String search,
  );

  Future<List<TalkUserSuggestion>> searchUsers(
    NextcloudCredential credential,
    String search,
  );

  Future<void> react(
    NextcloudCredential credential,
    String token,
    int messageId,
    String reaction, {
    required bool add,
  });

  /// [voiceMessage] marks a recording so Talk shows it with a player
  /// (`talkMetaData.messageType = voice-message`).
  Future<void> shareFile(
    NextcloudCredential credential,
    String token,
    TalkUploadFile file, {
    required String folder,
    bool voiceMessage = false,
  });

  Future<AppDocument> downloadFile(
    NextcloudCredential credential,
    TalkSharedFile file,
  );

  Future<List<TalkNotification>> notifications(NextcloudCredential credential);

  /// Starts a poll in a group (Talk refuses polls in direct chats).
  Future<TalkPoll> createPoll(
    NextcloudCredential credential,
    String token, {
    required String question,
    required List<String> options,
    required bool hiddenResults,
    required bool multipleChoice,
  });

  Future<TalkPoll> poll(NextcloudCredential credential, String token, int id);

  /// Votes for [optionIds]; a new vote replaces the earlier one.
  Future<TalkPoll> votePoll(
    NextcloudCredential credential,
    String token,
    int id,
    List<int> optionIds,
  );

  /// Ends a poll; only its author or a moderator may.
  Future<TalkPoll> closePoll(
    NextcloudCredential credential,
    String token,
    int id,
  );

  /// The account's own status (capability `user_status`);
  /// [TalkUserStatus.none] when none was ever set.
  Future<TalkUserStatus> ownStatus(NextcloudCredential credential);

  /// Sets online, away, busy, do not disturb or invisible.
  Future<TalkUserStatus> setPresence(
    NextcloudCredential credential,
    TalkPresence presence,
  );

  /// A message of one's own, with an optional emoji.
  Future<TalkUserStatus> setStatusMessage(
    NextcloudCredential credential, {
    required String message,
    String icon = '',
    DateTime? clearAt,
  });

  /// One of Nextcloud's ready-made messages.
  Future<TalkUserStatus> setPredefinedStatus(
    NextcloudCredential credential,
    String id, {
    DateTime? clearAt,
  });

  Future<void> clearStatusMessage(NextcloudCredential credential);

  /// The ready-made messages in the account's language.
  Future<List<TalkPredefinedStatus>> predefinedStatuses(
    NextcloudCredential credential,
  );
}
