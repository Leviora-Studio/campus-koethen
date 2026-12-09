// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'talk_poll.dart';

/// A file shared into a conversation (`messageParameters.file`).
@immutable
class TalkSharedFile {
  const TalkSharedFile({
    required this.name,
    required this.path,
    this.mediaType,
    this.sizeBytes,
    this.isVoiceMessage = false,
  });

  final String name;

  /// Path in the reader's own files, relative to the DAV root.
  final String path;
  final String? mediaType;
  final int? sizeBytes;

  /// A recording Talk marks as a voice message: shown with a player.
  final bool isVoiceMessage;

  /// A photo the chat shows inline: a raster type the platform decodes,
  /// told by the declared type or else the extension. SVG never counts.
  bool get isPhoto {
    final String type = (mediaType ?? '').toLowerCase();
    if (type.startsWith('image/')) return _photoTypes.contains(type);
    final int dot = name.lastIndexOf('.');
    return dot > 0 &&
        _photoExtensions.contains(name.substring(dot + 1).toLowerCase());
  }

  /// Audio the chat shows as a player, like a voice message: anything
  /// Talk marks as one, any `audio/*` type, or else a common audio
  /// extension. Whether the device can actually play it is found out when
  /// it loads; what it cannot play stays a file.
  bool get isAudio {
    if (isVoiceMessage) return true;
    final String type = (mediaType ?? '').toLowerCase();
    if (type.isNotEmpty && type != 'application/octet-stream') {
      return type.startsWith('audio/');
    }
    final int dot = name.lastIndexOf('.');
    return dot > 0 &&
        _audioExtensions.contains(name.substring(dot + 1).toLowerCase());
  }

  static const Set<String> _audioExtensions = <String>{
    'm4a',
    'mp3',
    'aac',
    'wav',
    'ogg',
    'oga',
    'opus',
    'flac',
    'caf',
  };

  static const Set<String> _photoTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/gif',
    'image/webp',
    'image/heic',
    'image/heif',
  };
  static const Set<String> _photoExtensions = <String>{
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'heic',
    'heif',
  };

  @override
  bool operator ==(Object other) =>
      other is TalkSharedFile &&
      other.name == name &&
      other.path == path &&
      other.mediaType == mediaType &&
      other.sizeBytes == sizeBytes &&
      other.isVoiceMessage == isVoiceMessage;

  @override
  int get hashCode =>
      Object.hash(name, path, mediaType, sizeBytes, isVoiceMessage);
}

/// A reference to the message being replied to.
@immutable
class TalkParentMessage {
  const TalkParentMessage({
    required this.id,
    this.authorName = '',
    this.text = '',
    this.deleted = false,
  });

  final int id;
  final String authorName;
  final String text;
  final bool deleted;

  @override
  bool operator ==(Object other) =>
      other is TalkParentMessage &&
      other.id == id &&
      other.authorName == authorName &&
      other.text == text &&
      other.deleted == deleted;

  @override
  int get hashCode => Object.hash(id, authorName, text, deleted);
}

enum TalkMessageKind { comment, deleted, system, other }

/// One chat message, already rendered to plain text for display.
@immutable
class TalkMessage {
  const TalkMessage({
    required this.id,
    required this.actorId,
    required this.authorName,
    required this.timestamp,
    required this.text,
    this.kind = TalkMessageKind.comment,
    this.isOwn = false,
    this.isReplyable = false,
    this.edited = false,
    this.editedAt,
    this.editedBy,
    this.expiresAt,
    this.parent,
    this.file,
    this.poll,
    this.reactions = const <String, int>{},
    this.ownReactions = const <String>{},
    this.mentionsSelf = false,
  });

  final int id;
  final String actorId;
  final String authorName;
  final DateTime timestamp;

  /// Plain text with `{mention}` placeholders already replaced.
  final String text;
  final TalkMessageKind kind;
  final bool isOwn;
  final bool isReplyable;
  final bool edited;

  /// When the message was last edited, and by whom (Talk names the person
  /// who edited, which may be a moderator).
  final DateTime? editedAt;
  final String? editedBy;

  /// When Talk deletes the message by itself (message expiration).
  final DateTime? expiresAt;
  final TalkParentMessage? parent;
  final TalkSharedFile? file;

  /// A poll this message shows.
  final TalkPollRef? poll;
  final Map<String, int> reactions;
  final Set<String> ownReactions;
  final bool mentionsSelf;

  bool get isComment => kind == TalkMessageKind.comment;

  @override
  bool operator ==(Object other) =>
      other is TalkMessage &&
      other.id == id &&
      other.actorId == actorId &&
      other.authorName == authorName &&
      other.timestamp == timestamp &&
      other.text == text &&
      other.kind == kind &&
      other.isOwn == isOwn &&
      other.isReplyable == isReplyable &&
      other.edited == edited &&
      other.editedAt == editedAt &&
      other.editedBy == editedBy &&
      other.expiresAt == expiresAt &&
      other.parent == parent &&
      other.file == file &&
      other.poll == poll &&
      _mapEquals(other.reactions, reactions) &&
      other.ownReactions.length == ownReactions.length &&
      other.ownReactions.containsAll(ownReactions) &&
      other.mentionsSelf == mentionsSelf;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    id,
    actorId,
    authorName,
    timestamp,
    text,
    kind,
    isOwn,
    isReplyable,
    edited,
    editedAt,
    editedBy,
    expiresAt,
    parent,
    file,
    poll,
    Object.hashAllUnordered(
      reactions.entries.map(
        (MapEntry<String, int> e) => Object.hash(e.key, e.value),
      ),
    ),
    Object.hashAllUnordered(ownReactions),
    mentionsSelf,
  ]);

  @override
  String toString() => 'TalkMessage($id)';
}

/// One page of chat history or one long-poll answer.
@immutable
class TalkChatPage {
  const TalkChatPage({
    required this.messages,
    this.updates = const <TalkMessage>[],
    this.lastGiven,
    this.lastCommonRead,
    this.entryCount,
    this.clearedBefore,
  });

  static const TalkChatPage empty = TalkChatPage(messages: <TalkMessage>[]);

  final List<TalkMessage> messages;

  /// Earlier messages that were edited, deleted or reacted to since.
  final List<TalkMessage> updates;

  /// `X-Chat-Last-Given`: the offset of the next page.
  final int? lastGiven;

  /// `X-Chat-Last-Common-Read`: the newest message everyone with a public
  /// read status has read (capability `chat-read-status`).
  final int? lastCommonRead;

  /// How many entries Talk sent, where known.
  final int? entryCount;

  /// How many entries Talk sent, the system messages that only update
  /// another message included. A history page with fewer than asked for
  /// reaches back to the chat's first message.
  int get received => entryCount ?? messages.length + updates.length;

  /// Talk's "history cleared" message: everything older is gone in Talk
  /// and must go on the device too.
  final int? clearedBefore;
}

/// Someone who reacted to a message (`GET /reaction/{token}/{messageId}`).
@immutable
class TalkReactor {
  const TalkReactor({
    required this.actorId,
    required this.displayName,
    this.isSelf = false,
    this.isGuest = false,
  });

  final String actorId;
  final String displayName;
  final bool isSelf;
  final bool isGuest;

  @override
  bool operator ==(Object other) =>
      other is TalkReactor &&
      other.actorId == actorId &&
      other.displayName == displayName &&
      other.isSelf == isSelf &&
      other.isGuest == isGuest;

  @override
  int get hashCode => Object.hash(actorId, displayName, isSelf, isGuest);
}

/// Someone that can be mentioned or added to a group.
@immutable
class TalkUserSuggestion {
  const TalkUserSuggestion({required this.id, required this.label});

  final String id;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is TalkUserSuggestion && other.id == id && other.label == label;

  @override
  int get hashCode => Object.hash(id, label);
}

/// A participant of a conversation, enough to promote a moderator.
@immutable
class TalkParticipant {
  const TalkParticipant({
    required this.attendeeId,
    required this.actorType,
    required this.actorId,
    required this.displayName,
    required this.participantType,
  });

  final int attendeeId;
  final String actorType;
  final String actorId;
  final String displayName;
  final int participantType;

  bool get isModerator => participantType == 1 || participantType == 2;
}

/// One entry of the Nextcloud notifications API, reduced to what a local
/// notification may show.
@immutable
class TalkNotification {
  const TalkNotification({
    required this.id,
    required this.roomToken,
    required this.subject,
    required this.message,
    required this.objectType,
  });

  final int id;
  final String roomToken;
  final String subject;
  final String message;
  final String objectType;
}

bool _mapEquals(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length &&
    a.entries.every((MapEntry<String, int> e) => b[e.key] == e.value);
