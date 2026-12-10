// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../domain/community_flags.dart';
import '../domain/talk_message.dart';
import '../domain/talk_poll.dart';
import '../domain/talk_room.dart';
import '../domain/talk_tags.dart';
import 'talk_parsers.dart';

/// JSON codec for the encrypted Talk cache. Decoding never throws; a broken
/// entry decodes to null and is ignored.

Map<String, Object?> encodeRoom(TalkRoom r) => <String, Object?>{
  't': r.token,
  'y': r.type.value,
  'n': r.displayName,
  'd': r.description,
  'l': r.listable,
  'ro': r.readOnly,
  'pt': r.participantType,
  'a': r.attendeeId,
  'u': r.unreadMessages,
  'um': r.unreadMention,
  'la': r.lastActivity?.millisecondsSinceEpoch,
  if (r.lastMessageId case final int id) 'lmi': id,
  'lm': r.lastMessagePreview,
  'lr': r.lastReadMessage,
  'f': r.isFavorite,
  'ar': r.isArchived,
  's': r.isSensitive,
  'nl': r.notificationLevel.value,
  'cl': r.canLeaveConversation,
  'cd': r.canDeleteConversation,
  'ca': r.isCustomAvatar,
  'av': r.avatarVersion,
  'cp': r.canPost,
  'cr': r.canReact,
  if (r.tagIds.isNotEmpty) 'tg': r.tagIds,
};

TalkRoom? decodeRoom(Object? json) {
  if (json is! Map) return null;
  final Object? token = json['t'];
  final Object? name = json['n'];
  if (token is! String || !isValidTalkToken(token) || name is! String) {
    return null;
  }
  T? as<T>(String key) => json[key] is T ? json[key] as T : null;
  final int? lastActivity = as<int>('la');
  return TalkRoom(
    token: token,
    type: TalkRoomType.fromValue(as<int>('y')),
    displayName: name,
    description: as<String>('d') ?? '',
    listable: as<int>('l') ?? 0,
    readOnly: as<bool>('ro') ?? false,
    participantType: as<int>('pt') ?? 3,
    attendeeId: as<int>('a'),
    unreadMessages: as<int>('u') ?? 0,
    unreadMention: as<bool>('um') ?? false,
    lastActivity: lastActivity == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastActivity, isUtc: true),
    lastMessageId: as<int>('lmi'),
    lastMessagePreview: as<String>('lm'),
    lastReadMessage: as<int>('lr') ?? 0,
    isFavorite: as<bool>('f') ?? false,
    isArchived: as<bool>('ar') ?? false,
    isSensitive: as<bool>('s') ?? false,
    notificationLevel: TalkNotificationLevel.fromValue(as<int>('nl')),
    canLeaveConversation: as<bool>('cl') ?? true,
    canDeleteConversation: as<bool>('cd') ?? false,
    isCustomAvatar: as<bool>('ca') ?? false,
    avatarVersion: as<String>('av'),
    canPost: as<bool>('cp') ?? true,
    canReact: as<bool>('cr') ?? true,
    tagIds: parseTagIds(json['tg']),
  );
}

Map<String, Object?> encodeTag(TalkTag t) => <String, Object?>{
  'i': t.id,
  'n': t.name,
  'k': t.kind.value,
  'o': t.sortOrder,
  'c': t.collapsed,
};

TalkTag? decodeTag(Object? json) => json is Map
    ? tryParseTag(<String, Object?>{
        'id': json['i'],
        'name': json['n'],
        'type': json['k'],
        'sortOrder': json['o'],
        'collapsed': json['c'],
      })
    : null;

Map<String, Object?> encodeMessage(TalkMessage m) => <String, Object?>{
  'i': m.id,
  'ai': m.actorId,
  'an': m.authorName,
  'ts': m.timestamp.millisecondsSinceEpoch,
  'x': m.text,
  'k': m.kind.name,
  'o': m.isOwn,
  'rp': m.isReplyable,
  'e': m.edited,
  if (m.editedAt case final DateTime at) 'ea': at.millisecondsSinceEpoch,
  if (m.editedBy case final String by) 'eb': by,
  if (m.expiresAt case final DateTime at) 'xa': at.millisecondsSinceEpoch,
  if (m.parent case final TalkParentMessage p)
    'p': <String, Object?>{
      'i': p.id,
      'an': p.authorName,
      'x': p.text,
      'd': p.deleted,
    },
  if (m.file case final TalkSharedFile f)
    'fi': <String, Object?>{
      'n': f.name,
      'p': f.path,
      'm': f.mediaType,
      's': f.sizeBytes,
      if (f.isVoiceMessage) 'v': true,
    },
  if (m.poll case final TalkPollRef p)
    'po': <String, Object?>{'i': p.id, 'q': p.question},
  'r': m.reactions,
  'rs': m.ownReactions.toList(),
  'ms': m.mentionsSelf,
};

TalkMessage? decodeMessage(Object? json) {
  if (json is! Map) return null;
  T? as<T>(Map<Object?, Object?> map, String key) =>
      map[key] is T ? map[key] as T : null;
  final int? id = as<int>(json, 'i');
  final int? ts = as<int>(json, 'ts');
  final String? text = as<String>(json, 'x');
  if (id == null || ts == null || text == null) return null;
  final Object? parent = json['p'];
  final Object? file = json['fi'];
  final Object? poll = json['po'];
  final Object? reactions = json['r'];
  final Object? own = json['rs'];
  TalkMessageKind kind = TalkMessageKind.other;
  for (final TalkMessageKind k in TalkMessageKind.values) {
    if (k.name == json['k']) kind = k;
  }
  return TalkMessage(
    id: id,
    actorId: as<String>(json, 'ai') ?? '',
    authorName: as<String>(json, 'an') ?? '',
    timestamp: DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true),
    text: text,
    kind: kind,
    isOwn: as<bool>(json, 'o') ?? false,
    isReplyable: as<bool>(json, 'rp') ?? false,
    edited: as<bool>(json, 'e') ?? false,
    editedAt: switch (as<int>(json, 'ea')) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      null => null,
    },
    editedBy: as<String>(json, 'eb'),
    expiresAt: switch (as<int>(json, 'xa')) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      null => null,
    },
    parent: parent is Map && as<int>(parent, 'i') != null
        ? TalkParentMessage(
            id: as<int>(parent, 'i')!,
            authorName: as<String>(parent, 'an') ?? '',
            text: as<String>(parent, 'x') ?? '',
            deleted: as<bool>(parent, 'd') ?? false,
          )
        : null,
    file:
        file is Map &&
            as<String>(file, 'n') != null &&
            as<String>(file, 'p') != null
        ? TalkSharedFile(
            name: as<String>(file, 'n')!,
            path: as<String>(file, 'p')!,
            mediaType: as<String>(file, 'm'),
            sizeBytes: as<int>(file, 's'),
            isVoiceMessage: as<bool>(file, 'v') ?? false,
          )
        : null,
    poll: poll is Map && as<int>(poll, 'i') != null
        ? TalkPollRef(
            id: as<int>(poll, 'i')!,
            question: as<String>(poll, 'q') ?? '',
          )
        : null,
    reactions: <String, int>{
      if (reactions is Map)
        for (final MapEntry<Object?, Object?> e in reactions.entries)
          if (e.key is String && e.value is int)
            e.key! as String: e.value! as int,
    },
    ownReactions: <String>{
      if (own is List)
        for (final Object? r in own)
          if (r is String) r,
    },
    mentionsSelf: as<bool>(json, 'ms') ?? false,
  );
}
