// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/text/truncate.dart';
import '../../../core/time/unix_time.dart';
import '../domain/community_flags.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_message.dart';
import '../domain/talk_poll.dart';
import '../domain/talk_room.dart';
import '../domain/talk_tags.dart';
import '../domain/talk_user_status.dart';

/// Typed parsers for every Talk/Nextcloud answer the app reads.
///
/// External answers are validated before use (AGENTS.md §4). A malformed
/// single entry of a list is dropped; a malformed envelope is an
/// [TalkFailureKind.invalidResponse]. Nothing of the body ever reaches the
/// thrown error.

const TalkFailure _invalid = TalkFailure(TalkFailureKind.invalidResponse);

Map<String, Object?> _map(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in value.entries)
        if (e.key is String) e.key! as String: e.value,
    };
  }
  throw _invalid;
}

Map<String, Object?>? _mapOrNull(Object? value) {
  try {
    return value == null ? null : _map(value);
  } on TalkFailure {
    return null;
  }
}

String? _string(Object? value, {int max = 100000}) =>
    value is String && value.length <= max ? value : null;

int? _int(Object? value) => value is int ? value : null;

bool _bool(Object? value, {bool fallback = false}) =>
    value is bool ? value : fallback;

/// The `ocs.data` of an OCS answer whose `meta` reports success.
///
/// OCS v1 reports success as 100; OCS v2 mirrors the HTTP status, so a sent
/// message or a created conversation arrives as 201.
Object? ocsData(Object? body) {
  final Map<String, Object?> ocs = _map(_map(body)['ocs']);
  final Map<String, Object?> meta = _map(ocs['meta']);
  final Object? status = meta['statuscode'];
  if (status is! int || (status != 100 && (status < 200 || status > 299))) {
    throw _invalid;
  }
  return ocs['data'];
}

TalkCapabilities parseCapabilities(Object? data) {
  final Map<String, Object?> capabilities = _map(_map(data)['capabilities']);
  final Map<String, Object?>? spreed = _mapOrNull(capabilities['spreed']);
  final bool notifications = capabilities['notifications'] is Map;
  if (spreed == null) {
    // Without Talk the status is of no use in the app either.
    return TalkCapabilities(
      features: const <String>{},
      notificationsAvailable: notifications,
    );
  }
  final Object? rawFeatures = spreed['features'];
  final Set<String> features = <String>{
    if (rawFeatures is List)
      for (final Object? f in rawFeatures)
        if (f is String && f.length <= 100) f,
  };
  final Map<String, Object?> config =
      _mapOrNull(spreed['config']) ?? const <String, Object?>{};
  final Map<String, Object?> chat =
      _mapOrNull(config['chat']) ?? const <String, Object?>{};
  final Map<String, Object?> conversations =
      _mapOrNull(config['conversations']) ?? const <String, Object?>{};
  final Map<String, Object?> attachments =
      _mapOrNull(config['attachments']) ?? const <String, Object?>{};
  final int? descriptionLength = _int(conversations['description-length']);
  final int? maxLength = _int(chat['max-length']);
  final String folder = _string(attachments['folder'], max: 512) ?? '/Talk';
  final ({bool hasUserStatus, bool userStatusEmoji, bool userStatusBusy})
  status = _userStatusCapability(capabilities);
  return TalkCapabilities(
    features: Set<String>.unmodifiable(features),
    descriptionLength: descriptionLength != null && descriptionLength > 0
        ? descriptionLength
        : 2000,
    chatMaxLength: maxLength != null && maxLength > 0 ? maxLength : 32000,
    canCreate: _bool(conversations['can-create'], fallback: true),
    attachmentsAllowed: _bool(attachments['allowed'], fallback: true),
    attachmentsFolder: isValidTalkAttachmentsFolder(folder) ? folder : '/Talk',
    notificationsAvailable: notifications,
    hasUserStatus: status.hasUserStatus,
    userStatusEmoji: status.userStatusEmoji,
    userStatusBusy: status.userStatusBusy,
  );
}

/// The `user_status` capability, off when it is missing or malformed.
({bool hasUserStatus, bool userStatusEmoji, bool userStatusBusy})
_userStatusCapability(Map<String, Object?> capabilities) {
  final Map<String, Object?>? raw = _mapOrNull(capabilities['user_status']);
  final bool on = raw != null && _bool(raw['enabled']);
  return (
    hasUserStatus: on,
    userStatusEmoji: on && _bool(raw['supports_emoji']),
    userStatusBusy: on && _bool(raw['supports_busy']),
  );
}

/// The own status as Nextcloud answers it; an unknown state is refused.
TalkUserStatus parseUserStatus(Object? data) {
  final Map<String, Object?> raw = _map(data);
  final TalkPresence presence =
      TalkPresence.fromValue(raw['status']) ?? (throw _invalid);
  return TalkUserStatus(
    presence: presence,
    icon: _statusIcon(raw['icon']),
    message: _statusMessage(raw['message']),
    clearAt: _statusClearAt(raw['clearAt']),
    predefinedId: _bool(raw['messageIsPredefined'])
        ? _predefinedId(raw['messageId'])
        : null,
  );
}

/// The other person's status on a direct chat of the room list; `null` for
/// groups, for a missing or an unknown state.
TalkUserStatus? _peerStatus(Map<String, Object?> room, TalkRoomType type) {
  if (type != TalkRoomType.oneToOne) return null;
  final TalkPresence? presence = TalkPresence.fromValue(room['status']);
  if (presence == null) return null;
  return TalkUserStatus(
    presence: presence,
    icon: _statusIcon(room['statusIcon']),
    message: _statusMessage(room['statusMessage']),
    clearAt: _statusClearAt(room['statusClearAt']),
  );
}

String? _statusIcon(Object? raw) {
  final String? icon = _string(raw, max: kMaxStatusIconLength);
  return icon == null || icon.isEmpty || !isValidStatusIcon(icon) ? null : icon;
}

String? _statusMessage(Object? raw) {
  final String? text = _string(raw, max: 4 * kMaxStatusMessageLength)?.trim();
  if (text == null || text.isEmpty) return null;
  return text.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ');
}

DateTime? _statusClearAt(Object? raw) {
  final int? seconds = _int(raw);
  return seconds == null || seconds <= 0
      ? null
      : dateTimeFromUnixSeconds(seconds, isUtc: true);
}

String? _predefinedId(Object? raw) {
  final String? id = _string(raw, max: 64);
  return id != null && isValidPredefinedStatusId(id) ? id : null;
}

/// Ids of ready-made messages: short, lower-case words with dashes.
bool isValidPredefinedStatusId(String id) =>
    RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(id);

/// The ready-made messages to offer; hidden and malformed ones are dropped.
List<TalkPredefinedStatus> parsePredefinedStatuses(Object? data) {
  if (data is! List) throw _invalid;
  return List<TalkPredefinedStatus>.unmodifiable(<TalkPredefinedStatus>[
    for (final Object? entry in data.take(100)) ?_tryPredefined(entry),
  ]);
}

TalkPredefinedStatus? _tryPredefined(Object? entry) {
  final Map<String, Object?>? raw = _mapOrNull(entry);
  if (raw == null || raw['visible'] == false) return null;
  final String? id = _predefinedId(raw['id']);
  final String? icon = _statusIcon(raw['icon']);
  final String? message = _statusMessage(raw['message']);
  if (id == null || icon == null || message == null) return null;
  return TalkPredefinedStatus(
    id: id,
    icon: icon,
    message: message,
    clear: _clearAfter(_mapOrNull(raw['clearAt'])),
  );
}

TalkStatusClear _clearAfter(Map<String, Object?>? raw) {
  if (raw == null) return TalkStatusClear.never;
  return switch ((raw['type'], raw['time'])) {
    ('period', 1800) => TalkStatusClear.thirtyMinutes,
    ('period', 3600) => TalkStatusClear.oneHour,
    ('period', 14400) => TalkStatusClear.fourHours,
    ('end-of', 'day') => TalkStatusClear.today,
    ('end-of', 'week') => TalkStatusClear.thisWeek,
    _ => TalkStatusClear.never,
  };
}

/// Whether [folder] is the Talk folder or lies below it. The server's
/// suggestion (a user setting) may point anywhere in the account, but uploads
/// are only allowed under `/Talk` (AGENTS.md §2) — anything else is refused.
bool isValidTalkAttachmentsFolder(String folder) {
  if (folder != '/Talk' && !folder.startsWith('/Talk/')) return false;
  return folder
      .substring(1)
      .split('/')
      .every(
        (String s) =>
            s.isNotEmpty &&
            s != '.' &&
            s != '..' &&
            !s.contains('\\') &&
            !RegExp(r'[\x00-\x1f\x7f]').hasMatch(s),
      );
}

List<TalkRoom> parseRooms(Object? data, {required String selfUserId}) {
  if (data is! List) throw _invalid;
  return <TalkRoom>[
    for (final Object? raw in data.take(2000))
      ?_tryRoom(raw, selfUserId: selfUserId),
  ];
}

TalkRoom parseRoom(Object? data, {required String selfUserId}) =>
    _tryRoom(data, selfUserId: selfUserId) ?? (throw _invalid);

TalkRoom? _tryRoom(Object? raw, {required String selfUserId}) {
  final Map<String, Object?>? room = _mapOrNull(raw);
  if (room == null) return null;
  final String? token = _string(room['token'], max: 64);
  final TalkRoomType type = TalkRoomType.fromValue(_int(room['type']));
  final String? displayName =
      _string(room['displayName'], max: 1000) ??
      _string(room['name'], max: 1000);
  if (token == null || !isValidTalkToken(token) || displayName == null) {
    return null;
  }
  final int? permissions = _int(room['permissions']);
  final int? lastActivity = _int(room['lastActivity']);
  final bool readOnly = _int(room['readOnly']) == 1;
  final Map<String, Object?>? lastMessage = _mapOrNull(room['lastMessage']);
  return TalkRoom(
    token: token,
    type: type,
    displayName: displayName,
    description: _string(room['description'], max: 20000) ?? '',
    listable: _int(room['listable']) ?? 0,
    readOnly: readOnly,
    participantType: _int(room['participantType']) ?? 3,
    attendeeId: _int(room['attendeeId']),
    unreadMessages: (_int(room['unreadMessages']) ?? 0).clamp(0, 1 << 30),
    unreadMention:
        _bool(room['unreadMention']) || _bool(room['unreadMentionDirect']),
    lastActivity: lastActivity != null && lastActivity > 0
        ? dateTimeFromUnixSeconds(lastActivity, isUtc: true)
        : null,
    lastMessageId: lastMessage == null ? null : _int(lastMessage['id']),
    lastMessagePreview: lastMessage == null ? null : _previewOf(lastMessage),
    lastReadMessage: _int(room['lastReadMessage']) ?? 0,
    isFavorite: _bool(room['isFavorite']),
    isArchived: _bool(room['isArchived']),
    isSensitive: _bool(room['isSensitive']),
    notificationLevel: TalkNotificationLevel.fromValue(
      _int(room['notificationLevel']),
    ),
    canLeaveConversation: _bool(room['canLeaveConversation'], fallback: true),
    canDeleteConversation: _bool(room['canDeleteConversation']),
    isCustomAvatar: _bool(room['isCustomAvatar']),
    avatarVersion: _string(room['avatarVersion'], max: 128),
    canPost:
        !readOnly &&
        (permissions == null || permissions == 0 || permissions & 128 != 0),
    canReact: permissions == null || permissions == 0 || permissions & 256 != 0,
    tagIds: parseTagIds(room['tagIds']),
    peerStatus: _peerStatus(room, type),
  );
}

/// Talk's tag ids of a chat: digits only, at most Talk's own limit.
List<String> parseTagIds(Object? raw) {
  if (raw is! List) return const <String>[];
  final List<String> ids = <String>[];
  for (final Object? value in raw) {
    final String? id = value is int && value >= 0
        ? '$value'
        : (value is String ? value : null);
    if (id == null || !isValidTalkTagId(id) || ids.contains(id)) continue;
    ids.add(id);
    if (ids.length == kMaxTalkTagsPerConversation) break;
  }
  return List<String>.unmodifiable(ids);
}

/// One conversation tag; null for a malformed entry or an unknown type.
TalkTag? tryParseTag(Object? raw) {
  final Map<String, Object?>? tag = _mapOrNull(raw);
  if (tag == null) return null;
  final Object? rawId = tag['id'];
  final String? id = rawId is int ? '$rawId' : _string(rawId, max: 20);
  final String? name = _string(tag['name'], max: kMaxTalkTagNameLength);
  final TalkTagKind? kind = TalkTagKind.fromValue(tag['type']);
  if (id == null || !isValidTalkTagId(id) || name == null || kind == null) {
    return null;
  }
  return TalkTag(
    id: id,
    name: name,
    kind: kind,
    sortOrder: _int(tag['sortOrder']) ?? 0,
    collapsed: _bool(tag['collapsed']),
  );
}

TalkTag parseTag(Object? raw) => tryParseTag(raw) ?? (throw _invalid);

/// Every tag of the account, in Talk's order; malformed entries dropped.
List<TalkTag> parseTags(Object? raw) {
  if (raw is! List) throw _invalid;
  final List<TalkTag> tags = <TalkTag>[
    for (final Object? entry in raw.take(kMaxCustomTalkTags + 2))
      ?tryParseTag(entry),
  ]..sort((TalkTag a, TalkTag b) => a.sortOrder.compareTo(b.sortOrder));
  return List<TalkTag>.unmodifiable(tags);
}

String? _previewOf(Map<String, Object?> message) {
  final String? text = _string(message['message']);
  if (text == null) return null;
  final String rendered = renderRichText(
    text,
    _mapOrNull(message['messageParameters']),
  ).trim();
  if (rendered.isEmpty) return null;
  return rendered.length > 200 ? '${truncateText(rendered, 200)}…' : rendered;
}

/// Replaces `{placeholder}` with the `name` of its rich object parameter.
///
/// `{actor}` is the person a sentence of Talk's own is about, not someone
/// mentioned, so it gets no `@`. Talk sets such a sentence in a chat message
/// in Markdown italics — "*{actor} shared a file which is no longer
/// available*" for a shared file deleted since — and the app shows plain
/// text, so those asterisks are dropped. Asterisks a person typed stay.
String renderRichText(String text, Map<String, Object?>? parameters) {
  if (parameters == null || parameters.isEmpty) return text;
  final String template =
      parameters.containsKey('actor') &&
          text.length > 2 &&
          text.startsWith('*{actor}') &&
          text.endsWith('*') &&
          !text.endsWith('**')
      ? text.substring(1, text.length - 1)
      : text;
  return template.replaceAllMapped(RegExp(r'\{([A-Za-z0-9_\-]+)\}'), (Match m) {
    final String key = m.group(1)!;
    final Map<String, Object?>? parameter = _mapOrNull(parameters[key]);
    final String? name = _string(parameter?['name'], max: 1000);
    if (name == null) return m.group(0)!;
    if (key == 'actor') return name;
    final String? type = _string(parameter?['type'], max: 50);
    return switch (type) {
      'user' || 'guest' || 'user-group' || 'group' || 'call' => '@$name',
      _ => name,
    };
  });
}

/// System messages that only change another message. Their `parent` is the
/// updated message.
const Set<String> _updatingSystemMessages = <String>{
  'message_edited',
  'message_deleted',
  'reaction',
  'reaction_deleted',
  'reaction_revoked',
};

/// Messages of one chat answer: new ones and updates of earlier ones.
class ParsedChat {
  const ParsedChat({
    required this.messages,
    required this.updates,
    this.received = 0,
    this.clearedBefore,
  });

  final List<TalkMessage> messages;
  final List<TalkMessage> updates;

  /// Entries in the answer, malformed ones included.
  final int received;

  /// The id of the newest "history cleared" message in the answer.
  final int? clearedBefore;
}

/// `GET /reaction/{token}/{messageId}`: emoji to the people who reacted.
/// `null` when the answer is no map; entries that are not a reactor with an
/// actor id, and emojis without anyone, are dropped.
Map<String, List<TalkReactor>>? parseReactionDetails(
  Object? data, {
  required String selfUserId,
}) {
  if (data is List && data.isEmpty) return const <String, List<TalkReactor>>{};
  if (data is! Map<String, Object?>) return null;
  final Map<String, List<TalkReactor>> result = <String, List<TalkReactor>>{};
  for (final MapEntry<String, Object?> entry in data.entries) {
    final Object? list = entry.value;
    if (entry.key.isEmpty || entry.key.length > 32 || list is! List) continue;
    final List<TalkReactor> reactors = <TalkReactor>[
      for (final Object? raw in list)
        if (raw is Map<String, Object?> &&
            raw['actorId'] is String &&
            (raw['actorId']! as String).isNotEmpty)
          TalkReactor(
            actorId: raw['actorId']! as String,
            displayName: raw['actorDisplayName'] is String
                ? raw['actorDisplayName']! as String
                : '',
            isGuest: raw['actorType'] == 'guests',
            isSelf: raw['actorType'] == 'users' && raw['actorId'] == selfUserId,
          ),
    ];
    if (reactors.isNotEmpty) result[entry.key] = List.unmodifiable(reactors);
  }
  return Map<String, List<TalkReactor>>.unmodifiable(result);
}

ParsedChat parseChat(Object? data, {required String selfUserId}) {
  if (data is! List) throw _invalid;
  final List<TalkMessage> messages = <TalkMessage>[];
  final List<TalkMessage> updates = <TalkMessage>[];
  int? clearedBefore;
  for (final Object? raw in data.take(500)) {
    final Map<String, Object?>? map = _mapOrNull(raw);
    if (map == null) continue;
    final String system = _string(map['systemMessage'], max: 100) ?? '';
    if (system == 'history_cleared') {
      final int? id = _int(map['id']);
      if (id != null && id > (clearedBefore ?? 0)) clearedBefore = id;
    }
    if (_updatingSystemMessages.contains(system)) {
      final TalkMessage? parent = tryParseMessage(
        map['parent'],
        selfUserId: selfUserId,
      );
      if (parent != null) updates.add(parent);
      continue;
    }
    final TalkMessage? message = tryParseMessage(map, selfUserId: selfUserId);
    if (message != null) messages.add(message);
  }
  return ParsedChat(
    messages: messages,
    updates: updates,
    received: data.length,
    clearedBefore: clearedBefore,
  );
}

TalkMessage? tryParseMessage(Object? raw, {required String selfUserId}) {
  final Map<String, Object?>? map = _mapOrNull(raw);
  if (map == null) return null;
  final int? id = _int(map['id']);
  final int? timestamp = _int(map['timestamp']);
  final String? text = _string(map['message']);
  final String actorType = _string(map['actorType'], max: 50) ?? '';
  final String actorId = _string(map['actorId'], max: 512) ?? '';
  if (id == null || id <= 0 || timestamp == null || text == null) return null;
  final DateTime? sentAt = dateTimeFromUnixSeconds(timestamp, isUtc: true);
  if (sentAt == null) return null;
  final Map<String, Object?>? parameters = _mapOrNull(map['messageParameters']);
  final String messageType = _string(map['messageType'], max: 50) ?? '';
  final String system = _string(map['systemMessage'], max: 100) ?? '';
  final TalkMessageKind kind = switch (messageType) {
    'comment' when system.isEmpty => TalkMessageKind.comment,
    'voice-message' when system.isEmpty => TalkMessageKind.comment,
    'comment_deleted' => TalkMessageKind.deleted,
    'system' => TalkMessageKind.system,
    _ when system.isNotEmpty => TalkMessageKind.system,
    'comment' => TalkMessageKind.comment,
    _ => TalkMessageKind.other,
  };
  TalkSharedFile? file;
  TalkPollRef? poll;
  bool mentionsSelf = false;
  if (parameters != null) {
    for (final MapEntry<String, Object?> entry in parameters.entries) {
      final Map<String, Object?>? parameter = _mapOrNull(entry.value);
      if (parameter == null) continue;
      final String? type = _string(parameter['type'], max: 50);
      if (type == 'user' && parameter['id'] == selfUserId) mentionsSelf = true;
      if (entry.key == 'object' && type == 'talk-poll') {
        final Object? rawId = parameter['id'];
        final int? pollId = rawId is int
            ? rawId
            : (rawId is String ? int.tryParse(rawId) : null);
        final String? question = _string(parameter['name'], max: 32000);
        if (pollId != null && pollId > 0 && question != null) {
          poll = TalkPollRef(id: pollId, question: question);
        }
      }
      if (entry.key == 'file' && type == 'file') {
        final String? name = _string(parameter['name'], max: 1000);
        final String? path = _string(parameter['path'], max: 4096);
        if (name != null && path != null) {
          final Object? size = parameter['size'];
          file = TalkSharedFile(
            name: name,
            path: path.startsWith('/') ? path : '/$path',
            mediaType: _string(parameter['mimetype'], max: 200),
            sizeBytes: size is int
                ? size
                : (size is String ? int.tryParse(size) : null),
            isVoiceMessage: messageType == 'voice-message',
          );
        }
      }
    }
  }
  final Map<String, int> reactions = <String, int>{};
  final Map<String, Object?>? rawReactions = _mapOrNull(map['reactions']);
  if (rawReactions != null) {
    for (final MapEntry<String, Object?> entry in rawReactions.entries) {
      final int? count = _int(entry.value);
      if (count != null && count > 0 && entry.key.length <= 32) {
        reactions[entry.key] = count;
      }
    }
  }
  final Object? rawOwn = map['reactionsSelf'];
  final Map<String, Object?>? parentMap = _mapOrNull(map['parent']);
  TalkParentMessage? parent;
  if (parentMap != null) {
    final int? parentId = _int(parentMap['id']);
    if (parentId != null) {
      parent = TalkParentMessage(
        id: parentId,
        deleted: _bool(parentMap['deleted']),
        authorName: _string(parentMap['actorDisplayName'], max: 1000) ?? '',
        text: renderRichText(
          _string(parentMap['message']) ?? '',
          _mapOrNull(parentMap['messageParameters']),
        ),
      );
    }
  }
  final DateTime? editedAt = _seconds(map['lastEditTimestamp']);
  return TalkMessage(
    id: id,
    actorId: actorId,
    authorName: _string(map['actorDisplayName'], max: 1000) ?? '',
    timestamp: sentAt,
    text: renderRichText(text, parameters),
    kind: kind,
    isOwn: actorType == 'users' && actorId == selfUserId,
    isReplyable: _bool(map['isReplyable']),
    edited: editedAt != null,
    editedAt: editedAt,
    editedBy: editedAt == null
        ? null
        : _string(map['lastEditActorDisplayName'], max: 1000),
    expiresAt: _seconds(map['expirationTimestamp']),
    parent: parent,
    file: file,
    poll: poll,
    reactions: Map<String, int>.unmodifiable(reactions),
    ownReactions: <String>{
      if (rawOwn is List)
        for (final Object? r in rawOwn)
          if (r is String && r.length <= 32) r,
    },
    mentionsSelf: mentionsSelf,
  );
}

List<TalkUserSuggestion> parseSuggestions(Object? data) {
  if (data is! List) throw _invalid;
  return <TalkUserSuggestion>[
    for (final Object? raw in data.take(50))
      if (_mapOrNull(raw) case final Map<String, Object?> m
          when (m['source'] == 'users' || m['source'] == null) &&
              _string(m['id'], max: 512) != null &&
              _string(m['label'], max: 1000) != null)
        TalkUserSuggestion(
          id: m['id']! as String,
          label: m['label']! as String,
        ),
  ];
}

List<TalkParticipant> parseParticipants(Object? data) {
  if (data is! List) throw _invalid;
  final List<TalkParticipant> result = <TalkParticipant>[];
  for (final Object? raw in data.take(5000)) {
    final Map<String, Object?>? map = _mapOrNull(raw);
    if (map == null) continue;
    final int? attendeeId = _int(map['attendeeId']);
    final String? actorType = _string(map['actorType'], max: 50);
    final String? actorId = _string(map['actorId'], max: 512);
    if (attendeeId == null || actorType == null || actorId == null) continue;
    result.add(
      TalkParticipant(
        attendeeId: attendeeId,
        actorType: actorType,
        actorId: actorId,
        displayName: _string(map['displayName'], max: 1000) ?? actorId,
        participantType: _int(map['participantType']) ?? 3,
      ),
    );
  }
  return result;
}

/// Talk notifications only (`app == 'spreed'`).
List<TalkNotification> parseNotifications(Object? data) {
  if (data is! List) throw _invalid;
  final List<TalkNotification> result = <TalkNotification>[];
  for (final Object? raw in data.take(200)) {
    final Map<String, Object?>? map = _mapOrNull(raw);
    if (map == null || map['app'] != 'spreed') continue;
    final int? id = _int(map['notification_id']);
    final String objectType = _string(map['object_type'], max: 50) ?? '';
    final String objectId = _string(map['object_id'], max: 200) ?? '';
    final String token = objectId.split('/').first;
    if (id == null || !isValidTalkToken(token)) continue;
    result.add(
      TalkNotification(
        id: id,
        roomToken: token,
        subject: _string(map['subject'], max: 500) ?? '',
        message: _string(map['message'], max: 2000) ?? '',
        objectType: objectType,
      ),
    );
  }
  return result;
}

/// A poll answer (`ocs.data`) of the poll API; `null` when malformed.
TalkPoll? tryParsePoll(Object? raw, {required String selfUserId}) {
  final Map<String, Object?>? map = _mapOrNull(raw);
  if (map == null) return null;
  final int? id = _int(map['id']);
  final String? question = _string(map['question'], max: 32000);
  final Object? rawOptions = map['options'];
  final int? status = _int(map['status']);
  if (id == null || question == null || rawOptions is! List || status == null) {
    return null;
  }
  final List<String> options = <String>[];
  for (final Object? option in rawOptions) {
    if (option is! String || option.length > 32000) return null;
    options.add(option);
  }
  if (options.isEmpty || options.length > 100) return null;
  Map<int, int>? votes;
  final Object? rawVotes = map['votes'];
  if (rawVotes is Map) {
    votes = <int, int>{};
    for (final MapEntry<Object?, Object?> e in rawVotes.entries) {
      final Object? key = e.key;
      final int? count = _int(e.value);
      if (key is! String || !key.startsWith('option-') || count == null) {
        continue;
      }
      final int? option = int.tryParse(key.substring('option-'.length));
      if (option != null && option >= 0 && option < options.length) {
        votes[option] = count;
      }
    }
  }
  final Object? rawSelf = map['votedSelf'];
  return TalkPoll(
    id: id,
    question: question,
    options: List<String>.unmodifiable(options),
    status: switch (status) {
      0 => TalkPollStatus.open,
      2 => TalkPollStatus.draft,
      _ => TalkPollStatus.closed,
    },
    hiddenResults: _int(map['resultMode']) == 1,
    maxVotes: _int(map['maxVotes']) ?? 1,
    votedSelf: <int>{
      if (rawSelf is List)
        for (final Object? v in rawSelf)
          if (v is int && v >= 0 && v < options.length) v,
    },
    authorType: _string(map['actorType'], max: 50) ?? '',
    authorId: _string(map['actorId'], max: 512) ?? '',
    authorName: _string(map['actorDisplayName'], max: 1000) ?? '',
    votes: votes == null ? null : Map<int, int>.unmodifiable(votes),
    numVoters: _int(map['numVoters']),
    isOwn:
        _string(map['actorType'], max: 50) == 'users' &&
        map['actorId'] == selfUserId,
  );
}

/// A Unix time in seconds, as Talk sends it; `0` and anything else mean
/// none.
DateTime? _seconds(Object? raw) {
  final int? seconds = _int(raw);
  if (seconds == null || seconds <= 0) return null;
  return dateTimeFromUnixSeconds(seconds, isUtc: true);
}
