// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'talk_user_status.dart';

/// Conversation types of the Talk API (constants: `roomType`).
enum TalkRoomType {
  oneToOne(1),
  group(2),
  public(3),
  changelog(4),
  formerOneToOne(5),
  noteToSelf(6),
  unknown(0);

  const TalkRoomType(this.value);

  final int value;

  static TalkRoomType fromValue(int? value) {
    for (final TalkRoomType type in values) {
      if (type.value == value && type != unknown) return type;
    }
    return unknown;
  }

  bool get isGroupLike => this == group || this == public;
}

/// Talk notification levels (`POST …/room/{token}/notify`).
enum TalkNotificationLevel {
  standard(0),
  always(1),
  mention(2),
  never(3);

  const TalkNotificationLevel(this.value);

  final int value;

  static TalkNotificationLevel fromValue(int? value) {
    for (final TalkNotificationLevel level in values) {
      if (level.value == value) return level;
    }
    return standard;
  }
}

/// Participant types 1 (owner), 2 (moderator) and 6 (guest moderator).
const Set<int> _moderatorTypes = <int>{1, 2, 6};

/// One Talk conversation as far as the app needs it.
///
/// Only fields the app shows or decides on are kept. The token is a Talk
/// identifier and personal data in combination with the account: it lives in
/// memory and in the encrypted Talk cache only — never in a route, a log or
/// the Campus API.
@immutable
class TalkRoom {
  const TalkRoom({
    required this.token,
    required this.type,
    required this.displayName,
    this.description = '',
    this.listable = 0,
    this.readOnly = false,
    this.participantType = 3,
    this.attendeeId,
    this.unreadMessages = 0,
    this.unreadMention = false,
    this.lastActivity,
    this.lastMessageId,
    this.lastMessagePreview,
    this.lastReadMessage = 0,
    this.isFavorite = false,
    this.isArchived = false,
    this.isSensitive = false,
    this.notificationLevel = TalkNotificationLevel.standard,
    this.canLeaveConversation = true,
    this.canDeleteConversation = false,
    this.isCustomAvatar = false,
    this.avatarVersion,
    this.canPost = true,
    this.canReact = true,
    this.tagIds = const <String>[],
    this.peerStatus,
  });

  final String token;
  final TalkRoomType type;
  final String displayName;
  final String description;

  /// 0 participants only, 1 regular users, 2 everyone (incl. guests app).
  final int listable;
  final bool readOnly;
  final int participantType;
  final int? attendeeId;
  final int unreadMessages;
  final bool unreadMention;
  final DateTime? lastActivity;
  final int? lastMessageId;
  final String? lastMessagePreview;
  final int lastReadMessage;
  final bool isFavorite;
  final bool isArchived;

  /// Marked sensitive in Talk: notifications show no content.
  final bool isSensitive;
  final TalkNotificationLevel notificationLevel;
  final bool canLeaveConversation;

  /// Talk lets this account delete the group for every member.
  final bool canDeleteConversation;

  /// An uploaded picture or emoji instead of Talk's generated one.
  final bool isCustomAvatar;

  /// Changes with every new picture; keys the in-memory image.
  final String? avatarVersion;
  final bool canPost;
  final bool canReact;

  /// The account's own conversation tags on this chat (sections, § 7.2).
  final List<String> tagIds;

  /// The status of the other person in a direct chat, when Nextcloud's
  /// `user_status` app is on; `null` in groups. Kept in memory only: the
  /// Talk cache does not store it.
  final TalkUserStatus? peerStatus;

  bool get isModerator => _moderatorTypes.contains(participantType);

  /// Open to every account of the instance.
  bool get isListed => listable >= 1;

  TalkRoom copyWith({
    String? description,
    int? listable,
    int? unreadMessages,
    bool? unreadMention,
    int? lastReadMessage,
    bool? isFavorite,
    bool? isArchived,
    TalkNotificationLevel? notificationLevel,
    List<String>? tagIds,
  }) => TalkRoom(
    token: token,
    type: type,
    displayName: displayName,
    description: description ?? this.description,
    listable: listable ?? this.listable,
    readOnly: readOnly,
    participantType: participantType,
    attendeeId: attendeeId,
    unreadMessages: unreadMessages ?? this.unreadMessages,
    unreadMention: unreadMention ?? this.unreadMention,
    lastActivity: lastActivity,
    lastMessageId: lastMessageId,
    lastMessagePreview: lastMessagePreview,
    lastReadMessage: lastReadMessage ?? this.lastReadMessage,
    isFavorite: isFavorite ?? this.isFavorite,
    isArchived: isArchived ?? this.isArchived,
    isSensitive: isSensitive,
    notificationLevel: notificationLevel ?? this.notificationLevel,
    canLeaveConversation: canLeaveConversation,
    canDeleteConversation: canDeleteConversation,
    isCustomAvatar: isCustomAvatar,
    avatarVersion: avatarVersion,
    canPost: canPost,
    canReact: canReact,
    tagIds: tagIds ?? this.tagIds,
    peerStatus: peerStatus,
  );

  @override
  bool operator ==(Object other) =>
      other is TalkRoom &&
      other.token == token &&
      other.type == type &&
      other.displayName == displayName &&
      other.description == description &&
      other.listable == listable &&
      other.readOnly == readOnly &&
      other.participantType == participantType &&
      other.attendeeId == attendeeId &&
      other.unreadMessages == unreadMessages &&
      other.unreadMention == unreadMention &&
      other.lastActivity == lastActivity &&
      other.lastMessageId == lastMessageId &&
      other.lastMessagePreview == lastMessagePreview &&
      other.lastReadMessage == lastReadMessage &&
      other.isFavorite == isFavorite &&
      other.isArchived == isArchived &&
      other.isSensitive == isSensitive &&
      other.notificationLevel == notificationLevel &&
      other.canLeaveConversation == canLeaveConversation &&
      other.canDeleteConversation == canDeleteConversation &&
      other.isCustomAvatar == isCustomAvatar &&
      other.avatarVersion == avatarVersion &&
      other.canPost == canPost &&
      other.canReact == canReact &&
      _sameList(other.tagIds, tagIds) &&
      other.peerStatus == peerStatus;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    token,
    type,
    displayName,
    description,
    listable,
    readOnly,
    participantType,
    attendeeId,
    unreadMessages,
    unreadMention,
    lastActivity,
    lastMessageId,
    lastMessagePreview,
    lastReadMessage,
    isFavorite,
    isArchived,
    isSensitive,
    notificationLevel,
    canLeaveConversation,
    canDeleteConversation,
    isCustomAvatar,
    avatarVersion,
    canPost,
    canReact,
    Object.hashAll(tagIds),
    peerStatus,
  ]);

  @override
  String toString() => 'TalkRoom(«redacted»)';
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
