// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/features/community/data/chat_wallpaper_files.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';
import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:campus_koethen/features/community/domain/talk_api.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:campus_koethen/features/community/domain/talk_local_store.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_notification_cursor.dart';
import 'package:campus_koethen/features/community/domain/talk_photo_store.dart';
import 'package:campus_koethen/features/community/domain/talk_poll.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_tags.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:flutter/painting.dart';

/// Synthetic demo credential. Never a real account.
const NextcloudCredential demoTalkCredential = NextcloudCredential(
  server: 'https://cloud.hs-anhalt.de',
  loginName: 'demo-login',
  userId: 'demo-user',
  appPassword: 'demo-app-password',
);

const TalkCapabilities demoTalkCapabilities = TalkCapabilities(
  features: <String>{
    'listable-rooms',
    'room-description',
    'reactions',
    'edit-messages',
    'delete-messages',
    'chat-replies',
    'chat-v2',
    'archived-conversations-v2',
    'chat-read-marker',
    'favorites',
    'notification-levels',
    'voice-message-sharing',
    'talk-polls',
    'conversation-tags',
  },
  descriptionLength: 2000,
  canCreate: true,
);

TalkRoom demoRoom(
  String token,
  String name, {
  String description = '',
  int listable = 1,
  TalkRoomType type = TalkRoomType.group,
  int participantType = 3,
  int unread = 0,
  bool canDelete = false,
  TalkUserStatus? peerStatus,
}) => TalkRoom(
  token: token,
  type: type,
  displayName: name,
  description: description,
  listable: listable,
  participantType: participantType,
  attendeeId: 1,
  unreadMessages: unread,
  canDeleteConversation: canDelete,
  peerStatus: peerStatus,
);

class InMemoryTalkLocalStore implements TalkLocalStore {
  List<TalkRoom>? rooms;
  List<TalkTag>? tags;

  /// Sections of an earlier version, waiting to be moved to Talk.
  LocalChatSections? localSections;
  final Map<String, List<TalkMessage>> messages = <String, List<TalkMessage>>{};
  final Map<String, int> commonRead = <String, int>{};
  int wipes = 0;
  Map<String, ChatLookOverride>? looks;

  /// The wipe cannot confirm, as with an unavailable keystore. Nothing is
  /// deleted then.
  bool failWipe = false;

  /// The looks cannot be read, as with a broken cache.
  bool failLooks = false;

  @override
  Future<Map<String, ChatLookOverride>?> readChatLooks() async =>
      failLooks ? null : <String, ChatLookOverride>{...?looks};
  @override
  Future<void> writeChatLooks(Map<String, ChatLookOverride> value) async =>
      looks = <String, ChatLookOverride>{...value};

  @override
  Future<List<TalkRoom>?> readRooms() async => rooms;
  @override
  Future<void> writeRooms(List<TalkRoom> value) async => rooms = value;
  @override
  Future<List<TalkTag>?> readTags() async => tags;
  @override
  Future<void> writeTags(List<TalkTag> value) async => tags = value;
  @override
  Future<LocalChatSections?> readLocalSections() async => localSections;
  @override
  Future<void> deleteLocalSections() async => localSections = null;
  @override
  Future<List<TalkMessage>?> readMessages(String token) async =>
      messages[token];
  @override
  Future<void> writeMessages(
    String token,
    List<TalkMessage> value, {
    bool? historyComplete,
  }) async {
    messages[token] = value;
    if (historyComplete != null) complete[token] = historyComplete;
  }

  @override
  Future<void> deleteMessages(String token) async {
    messages.remove(token);
    complete.remove(token);
    commonRead.remove(token);
  }

  /// Chats whose kept messages reach back to their first one.
  final Map<String, bool> complete = <String, bool>{};
  @override
  Future<bool> readHistoryComplete(String token) async =>
      complete[token] ?? false;
  @override
  Future<int?> readCommonRead(String token) async => commonRead[token];
  @override
  Future<void> writeCommonRead(String token, int messageId) async =>
      commonRead[token] = messageId;
  @override
  Future<bool> wipe() async {
    wipes++;
    if (failWipe) return false;
    rooms = null;
    tags = null;
    localSections = null;
    messages.clear();
    complete.clear();
    commonRead.clear();
    looks = null;
    return true;
  }
}

/// The ids of Talk hints already shown, in memory.
class InMemoryTalkNotificationCursor implements TalkNotificationCursor {
  List<int>? notified;
  int clears = 0;

  @override
  Future<List<int>?> read() async => notified;
  @override
  Future<void> write(List<int> ids) async => notified = ids;
  @override
  Future<void> clear() async {
    clears++;
    notified = null;
  }
}

/// Kept chat photos in memory, by path.
class InMemoryTalkPhotoStore implements TalkPhotoStore {
  final Map<String, Uint8List> photos = <String, Uint8List>{};
  int wipes = 0;

  /// The wipe cannot confirm, as with an unavailable keystore.
  bool failWipe = false;

  @override
  Future<Uint8List?> read(TalkSharedFile file) async => photos[file.path];
  @override
  Future<void> write(TalkSharedFile file, Uint8List bytes) async =>
      photos[file.path] = bytes;
  @override
  Future<bool> wipe() async {
    wipes++;
    photos.clear();
    return !failWipe;
  }
}

/// Own wallpapers in memory; [saved] holds what would be files.
class FakeChatWallpaperFiles implements ChatWallpaperFiles {
  final Map<String, Uint8List> saved = <String, Uint8List>{};
  int _next = 0;

  @override
  Future<String> save(Uint8List bytes) async {
    final String id = (_next++).toRadixString(16).padLeft(32, '0');
    saved[id] = bytes;
    return id;
  }

  @override
  ImageProvider image(String id) => MemoryImage(saved[id] ?? _pixel);

  @override
  Future<void> keepOnly(Set<String> ids) async =>
      saved.removeWhere((String id, _) => !ids.contains(id));

  static final Uint8List _pixel = Uint8List.fromList(<int>[
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    0,
    0,
    0,
    13,
    73,
    72,
    68,
    82,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    1,
    8,
    6,
    0,
    0,
    0,
    31,
    21,
    196,
    137,
    0,
    0,
    0,
    13,
    73,
    68,
    65,
    84,
    120,
    156,
    99,
    248,
    255,
    255,
    63,
    0,
    5,
    254,
    2,
    254,
    167,
    53,
    129,
    132,
    0,
    0,
    0,
    0,
    73,
    69,
    78,
    68,
    174,
    66,
    96,
    130,
  ]);
}

/// A picture picker that returns [next] once; `null` is a cancel.
class FakeChatWallpaperPicker implements ChatWallpaperPicker {
  Uint8List? next;

  @override
  Future<Uint8List?> pick() async {
    final Uint8List? bytes = next;
    next = null;
    return bytes;
  }
}

/// A scripted Talk server. Records calls by name.
class FakeTalkApi implements TalkApi {
  TalkCapabilities caps = demoTalkCapabilities;
  List<TalkRoom> own = <TalkRoom>[];
  List<TalkRoom> listed = <TalkRoom>[];
  List<TalkMessage> chat = <TalkMessage>[];
  List<TalkNotification> pending = <TalkNotification>[];
  List<TalkUserSuggestion> users = <TalkUserSuggestion>[];
  List<TalkParticipant> people = <TalkParticipant>[];
  int? lastCommonRead;
  final Map<int, DateTime> reminders = <int, DateTime>{};
  Map<String, List<TalkReactor>> reactors = <String, List<TalkReactor>>{};
  Object? error;

  /// Calls whose name starts with this fail with [error] or a network error;
  /// with it set, [error] hits only those calls.
  String? failOn;

  /// Calls whose name starts with [gatedCall] wait for [callGate] before
  /// they answer, as a slow network would.
  String? gatedCall;
  Completer<void>? callGate;
  final List<String> calls = <String>[];
  final Map<String, String> descriptions = <String, String>{};
  int _nextId = 1000;

  Future<T> _do<T>(String call, FutureOr<T> Function() body) async {
    calls.add(call);
    final Completer<void>? gate = callGate;
    if (gate != null && gatedCall != null && call.startsWith(gatedCall!)) {
      await gate.future;
    }
    if (failOn != null && call.startsWith(failOn!)) {
      throw error ?? const TalkFailure(TalkFailureKind.networkUnavailable);
    }
    if (failOn == null && error != null) throw error!;
    return body();
  }

  @override
  Future<TalkCapabilities> capabilities(NextcloudCredential c) =>
      _do('capabilities', () => caps);
  @override
  Future<List<TalkRoom>> rooms(NextcloudCredential c) =>
      _do('rooms', () => own);
  @override
  Future<List<TalkRoom>> listedRooms(
    NextcloudCredential c, {
    String searchTerm = '',
  }) => _do('listedRooms', () => listed);
  @override
  Future<TalkRoom> room(NextcloudCredential c, String token) => _do(
    'room:$token',
    () => <TalkRoom>[...own, ...listed].firstWhere(
      (TalkRoom r) => r.token == token,
      orElse: () => throw const TalkFailure(TalkFailureKind.notFound),
    ),
  );
  @override
  Future<TalkRoom> join(NextcloudCredential c, String token) => _do(
    'join:$token',
    () {
      final TalkRoom room = listed.firstWhere((TalkRoom r) => r.token == token);
      listed = listed.where((TalkRoom r) => r.token != token).toList();
      own = <TalkRoom>[...own, room];
      return room;
    },
  );
  @override
  Future<void> leave(NextcloudCredential c, String token) =>
      _do('leave:$token', () {
        own = own.where((TalkRoom r) => r.token != token).toList();
      });
  final Map<String, TalkRoom> _direct = <String, TalkRoom>{};
  @override
  Future<TalkRoom> createOneToOne(NextcloudCredential c, String userId) =>
      _do('createOneToOne:$userId', () {
        final TalkRoom room = _direct.putIfAbsent(
          userId,
          () => demoRoom(
            'direct${_direct.length}x',
            'Demo $userId',
            type: TalkRoomType.oneToOne,
            participantType: 1,
          ),
        );
        if (!own.any((TalkRoom r) => r.token == room.token)) {
          own = <TalkRoom>[...own, room];
        }
        return room;
      });
  @override
  Future<void> setDefaultPermissions(
    NextcloudCredential c,
    String token,
    int permissions,
  ) => _do('setDefaultPermissions:$token:$permissions', () {});
  final Map<String, Uint8List> avatars = <String, Uint8List>{};

  /// Content of shared files by path, for downloads.
  /// Names of files shared as voice messages.
  final List<String> voiceShares = <String>[];

  /// Bytes of each shared file, by its name.
  final Map<String, Uint8List> uploads = <String, Uint8List>{};
  final Map<String, Uint8List> files = <String, Uint8List>{};

  /// Polls by id; created ones are added here.
  final Map<int, TalkPoll> polls = <int, TalkPoll>{};
  final List<List<int>> votes = <List<int>>[];
  @override
  Future<TalkRoom> setAvatar(
    NextcloudCredential c,
    String token,
    Uint8List png,
  ) => _do('setAvatar:$token', () {
    avatars[token] = png;
    return _updateOwn(
      token,
      (TalkRoom r) => _withAvatar(r, custom: true, version: 'v${png.length}'),
    );
  });
  @override
  Future<TalkRoom> deleteAvatar(NextcloudCredential c, String token) =>
      _do('deleteAvatar:$token', () {
        avatars.remove(token);
        return _updateOwn(
          token,
          (TalkRoom r) => _withAvatar(r, custom: false, version: null),
        );
      });
  @override
  Future<Uint8List?> avatar(NextcloudCredential c, String token) =>
      _do('avatar:$token', () => avatars[token]);

  TalkRoom _updateOwn(String token, TalkRoom Function(TalkRoom) change) {
    final TalkRoom updated = change(
      own.firstWhere((TalkRoom r) => r.token == token),
    );
    own = <TalkRoom>[
      for (final TalkRoom r in own) r.token == token ? updated : r,
    ];
    return updated;
  }

  static TalkRoom _withAvatar(
    TalkRoom r, {
    required bool custom,
    required String? version,
  }) => TalkRoom(
    token: r.token,
    type: r.type,
    displayName: r.displayName,
    description: r.description,
    listable: r.listable,
    participantType: r.participantType,
    attendeeId: r.attendeeId,
    unreadMessages: r.unreadMessages,
    canDeleteConversation: r.canDeleteConversation,
    isCustomAvatar: custom,
    avatarVersion: version,
  );
  @override
  Future<void> deleteRoom(NextcloudCredential c, String token) =>
      _do('delete-room:$token', () {
        own = own.where((TalkRoom r) => r.token != token).toList();
        listed = listed.where((TalkRoom r) => r.token != token).toList();
      });
  @override
  Future<TalkRoom> createGroup(NextcloudCredential c, String name) =>
      _do('createGroup:$name', () {
        final TalkRoom room = demoRoom(
          'new${own.length}tok',
          name,
          listable: 0,
          participantType: 1,
        );
        own = <TalkRoom>[...own, room];
        return room;
      });
  @override
  Future<void> setDescription(NextcloudCredential c, String t, String d) =>
      _do('setDescription:$t', () {
        descriptions[t] = d;
      });
  @override
  Future<void> setListable(NextcloudCredential c, String t, int scope) =>
      _do('setListable:$t:$scope', () {});
  @override
  Future<List<TalkParticipant>> participants(NextcloudCredential c, String t) =>
      _do('participants:$t', () => people);
  @override
  Future<void> addParticipant(NextcloudCredential c, String t, String u) =>
      _do('addParticipant:$t:$u', () {});
  @override
  Future<void> promoteModerator(NextcloudCredential c, String t, int a) =>
      _do('promoteModerator:$t:$a', () {});
  @override
  Future<void> setNotificationLevel(
    NextcloudCredential c,
    String t,
    TalkNotificationLevel l,
  ) => _do('notify:$t:${l.value}', () {});
  @override
  Future<void> setFavorite(NextcloudCredential c, String t, bool f) =>
      _do('favorite:$t:$f', () {});
  @override
  Future<void> setArchived(NextcloudCredential c, String t, bool a) =>
      _do('archive:$t:$a', () {});

  /// The account's conversation tags; Talk always has the two built-ins.
  List<TalkTag> tagList = <TalkTag>[
    const TalkTag(id: '1', name: 'Favorites', kind: TalkTagKind.favorites),
    const TalkTag(
      id: '2',
      name: 'Other',
      kind: TalkTagKind.other,
      sortOrder: 1,
    ),
  ];
  int _nextTag = 100;

  List<TalkTag> _sortedTags() =>
      List<TalkTag>.of(tagList)
        ..sort((TalkTag a, TalkTag b) => a.sortOrder.compareTo(b.sortOrder));

  TalkTag _tagById(String id) => tagList.firstWhere(
    (TalkTag t) => t.id == id,
    orElse: () => throw const TalkFailure(TalkFailureKind.notFound),
  );

  @override
  Future<List<TalkTag>> tags(NextcloudCredential c) => _do('tags', _sortedTags);

  @override
  Future<TalkTag> createTag(NextcloudCredential c, String name) =>
      _do('createTag:$name', () {
        if (tagList.any((TalkTag t) => t.isCustom && t.name == name)) {
          throw const TalkFailure(TalkFailureKind.conflict);
        }
        int order = 0;
        for (final TalkTag t in tagList) {
          if (t.isCustom && t.sortOrder > order) order = t.sortOrder;
        }
        order++;
        tagList = <TalkTag>[
          for (final TalkTag t in tagList)
            t.kind == TalkTagKind.other && t.sortOrder == order
                ? t.copyWith(sortOrder: order + 1)
                : t,
        ];
        final TalkTag tag = TalkTag(
          id: '${_nextTag++}',
          name: name,
          sortOrder: order,
        );
        tagList = <TalkTag>[...tagList, tag];
        return tag;
      });

  @override
  Future<TalkTag> renameTag(NextcloudCredential c, String id, String name) =>
      _do('renameTag:$id:$name', () {
        final TalkTag tag = _tagById(id).copyWith(name: name);
        tagList = <TalkTag>[
          for (final TalkTag t in tagList) t.id == id ? tag : t,
        ];
        return tag;
      });

  @override
  Future<void> deleteTag(NextcloudCredential c, String id) =>
      _do('deleteTag:$id', () {
        _tagById(id);
        tagList = tagList.where((TalkTag t) => t.id != id).toList();
        own = <TalkRoom>[
          for (final TalkRoom r in own)
            r.copyWith(tagIds: r.tagIds.where((String t) => t != id).toList()),
        ];
      });

  @override
  Future<List<TalkTag>> reorderTags(NextcloudCredential c, List<String> ids) =>
      _do('reorderTags:${ids.join(',')}', () {
        tagList = <TalkTag>[
          for (final TalkTag t in tagList)
            ids.contains(t.id) ? t.copyWith(sortOrder: ids.indexOf(t.id)) : t,
        ];
        return _sortedTags();
      });

  @override
  Future<TalkTag> setTagCollapsed(
    NextcloudCredential c,
    String id,
    bool collapsed,
  ) => _do('setTagCollapsed:$id:$collapsed', () {
    final TalkTag tag = _tagById(id).copyWith(collapsed: collapsed);
    tagList = <TalkTag>[for (final TalkTag t in tagList) t.id == id ? tag : t];
    return tag;
  });

  @override
  Future<TalkRoom> setRoomTags(
    NextcloudCredential c,
    String token,
    List<String> tagIds,
  ) => _do('setRoomTags:$token:${tagIds.join(',')}', () {
    final TalkRoom room = own
        .firstWhere(
          (TalkRoom r) => r.token == token,
          orElse: () => throw const TalkFailure(TalkFailureKind.notFound),
        )
        .copyWith(tagIds: List<String>.unmodifiable(tagIds));
    own = <TalkRoom>[for (final TalkRoom r in own) r.token == token ? room : r];
    return room;
  });

  /// The `lastKnownMessageId` of every long poll, in order.
  final List<int?> pollsSince = <int?>[];

  /// Answers a long poll instead of letting it wait for its cancellation.
  Future<TalkChatPage> Function(int? since)? onPoll;

  /// Holds every request for older messages a person scrolled up for (a
  /// page of 100) until completed; the background's pages of 200 pass.
  Completer<void>? holdOlder;

  @override
  Future<TalkChatPage> messages(
    NextcloudCredential c,
    String token, {
    int? lastKnownMessageId,
    bool lookIntoFuture = false,
    int limit = 100,
    Future<void>? canceled,
  }) async {
    if (lookIntoFuture) {
      calls.add('poll:$token');
      pollsSince.add(lastKnownMessageId);
      final Future<void> stop = canceled ?? Completer<void>().future;
      final Future<TalkChatPage> Function(int? since)? answer = onPoll;
      if (answer == null) {
        // Long poll: wait until canceled.
        await stop;
        return TalkChatPage.empty;
      }
      return Future.any(<Future<TalkChatPage>>[
        answer(lastKnownMessageId),
        stop.then((_) => TalkChatPage.empty),
      ]);
    }
    if (lastKnownMessageId != null && limit == 100) await holdOlder?.future;
    // As Talk answers: the newest [limit] messages older than
    // [lastKnownMessageId], newest first.
    return _do('messages:$token', () {
      final List<TalkMessage> older =
          chat
              .where(
                (TalkMessage m) =>
                    lastKnownMessageId == null || m.id < lastKnownMessageId,
              )
              .toList()
            ..sort((TalkMessage a, TalkMessage b) => b.id.compareTo(a.id));
      return TalkChatPage(
        messages: older.take(limit).toList(),
        lastCommonRead: lastCommonRead,
      );
    });
  }

  @override
  Future<TalkMessage> send(
    NextcloudCredential c,
    String token,
    String message, {
    int? replyTo,
    required String referenceId,
    bool silent = false,
  }) => _do(silent ? 'send:$token:silent' : 'send:$token', () {
    final TalkMessage m = TalkMessage(
      id: _nextId++,
      actorId: c.userId,
      authorName: 'Demo',
      timestamp: DateTime.utc(2026, 12, 5),
      text: message,
      isOwn: true,
    );
    chat = <TalkMessage>[...chat, m];
    return m;
  });
  @override
  Future<TalkMessage> edit(NextcloudCredential c, String t, int id, String m) =>
      _do('edit:$t:$id', () {
        final TalkMessage old = chat.firstWhere((TalkMessage x) => x.id == id);
        return TalkMessage(
          id: id,
          actorId: old.actorId,
          authorName: old.authorName,
          timestamp: old.timestamp,
          text: m,
          isOwn: old.isOwn,
          edited: true,
        );
      });
  @override
  Future<void> delete(NextcloudCredential c, String t, int id) =>
      _do('delete:$t:$id', () {});
  @override
  Future<void> setReadMarker(NextcloudCredential c, String t, int id) =>
      _do('read:$t:$id', () {});
  @override
  Future<List<TalkUserSuggestion>> mentionSuggestions(
    NextcloudCredential c,
    String t,
    String s,
  ) => _do('mentions:$t', () => users);
  @override
  Future<List<TalkUserSuggestion>> searchUsers(
    NextcloudCredential c,
    String s,
  ) => _do('searchUsers', () => users);
  @override
  Future<TalkPoll> createPoll(
    NextcloudCredential c,
    String t, {
    required String question,
    required List<String> options,
    required bool hiddenResults,
    required bool multipleChoice,
  }) => _do('createPoll:$t', () {
    final TalkPoll poll = TalkPoll(
      id: polls.length + 1,
      question: question,
      options: options,
      status: TalkPollStatus.open,
      hiddenResults: hiddenResults,
      maxVotes: multipleChoice ? 0 : 1,
      votedSelf: const <int>{},
      authorType: 'users',
      authorId: demoTalkCredential.userId,
      authorName: 'Demo Person',
      isOwn: true,
    );
    return polls[poll.id] = poll;
  });
  @override
  Future<TalkPoll> poll(NextcloudCredential c, String t, int id) => _do(
    'poll:$t:$id',
    () => polls[id] ?? (throw const TalkFailure(TalkFailureKind.notFound)),
  );
  @override
  Future<TalkPoll> votePoll(
    NextcloudCredential c,
    String t,
    int id,
    List<int> optionIds,
  ) => _do('votePoll:$t:$id', () {
    votes.add(optionIds);
    final TalkPoll p = polls[id]!;
    return polls[id] = TalkPoll(
      id: p.id,
      question: p.question,
      options: p.options,
      status: p.status,
      hiddenResults: p.hiddenResults,
      maxVotes: p.maxVotes,
      votedSelf: optionIds.toSet(),
      authorType: p.authorType,
      authorId: p.authorId,
      authorName: p.authorName,
      votes: p.hiddenResults
          ? null
          : <int, int>{for (final int o in optionIds) o: 1},
      numVoters: 1,
      isOwn: p.isOwn,
    );
  });
  @override
  Future<TalkPoll> closePoll(NextcloudCredential c, String t, int id) =>
      _do('closePoll:$t:$id', () {
        final TalkPoll p = polls[id]!;
        return polls[id] = TalkPoll(
          id: p.id,
          question: p.question,
          options: p.options,
          status: TalkPollStatus.closed,
          hiddenResults: p.hiddenResults,
          maxVotes: p.maxVotes,
          votedSelf: p.votedSelf,
          authorType: p.authorType,
          authorId: p.authorId,
          authorName: p.authorName,
          votes: p.votes ?? const <int, int>{},
          numVoters: p.numVoters ?? 0,
          isOwn: p.isOwn,
        );
      });
  @override
  Future<void> react(
    NextcloudCredential c,
    String t,
    int id,
    String r, {
    required bool add,
  }) => _do('react:$t:$id:$r:$add', () {});
  @override
  Future<DateTime?> reminder(NextcloudCredential c, String t, int id) =>
      _do('reminder:$t:$id', () => reminders[id]);
  @override
  Future<void> setReminder(
    NextcloudCredential c,
    String t,
    int id,
    DateTime at,
  ) => _do('setReminder:$t:$id', () => reminders[id] = at);
  @override
  Future<void> deleteReminder(NextcloudCredential c, String t, int id) =>
      _do('deleteReminder:$t:$id', () => reminders.remove(id));
  @override
  Future<Map<String, List<TalkReactor>>> reactionDetails(
    NextcloudCredential c,
    String t,
    int id,
  ) => _do('reactions:$t:$id', () => reactors);
  @override
  Future<void> shareFile(
    NextcloudCredential c,
    String t,
    TalkUploadFile f, {
    required String folder,
    bool voiceMessage = false,
  }) => _do('shareFile:$t:${f.filename}', () async {
    if (voiceMessage) voiceShares.add(f.filename);
    final BytesBuilder bytes = BytesBuilder(copy: false);
    await for (final Uint8List chunk in f.openRead()) {
      bytes.add(chunk);
    }
    uploads[f.filename] = bytes.takeBytes();
  });
  @override
  Future<AppDocument> downloadFile(NextcloudCredential c, TalkSharedFile f) =>
      _do(
        'download:${f.path}',
        () => AppDocument(
          bytes: files[f.path] ?? Uint8List(0),
          filename: f.name,
          mediaType: f.mediaType ?? 'application/octet-stream',
        ),
      );
  @override
  Future<List<TalkNotification>> notifications(NextcloudCredential c) =>
      _do('notifications', () => pending);

  // ---- user_status ----

  TalkUserStatus status = TalkUserStatus.none;
  List<TalkPredefinedStatus> predefined = demoPredefinedStatuses;

  @override
  Future<TalkUserStatus> ownStatus(NextcloudCredential c) =>
      _do('ownStatus', () => status);
  @override
  Future<TalkUserStatus> setPresence(NextcloudCredential c, TalkPresence p) =>
      _do(
        'setPresence:${p.value}',
        () => _asSetAnswer(
          status = TalkUserStatus(
            presence: p,
            icon: status.icon,
            message: status.message,
            clearAt: status.clearAt,
            predefinedId: status.predefinedId,
          ),
        ),
      );

  /// What Nextcloud answers on a change: a ready-made message comes back by
  /// its id only, without its emoji and text (only a read fills them in).
  TalkUserStatus _asSetAnswer(TalkUserStatus full) => full.predefinedId == null
      ? full
      : TalkUserStatus(
          presence: full.presence,
          clearAt: full.clearAt,
          predefinedId: full.predefinedId,
        );
  @override
  Future<TalkUserStatus> setStatusMessage(
    NextcloudCredential c, {
    required String message,
    String icon = '',
    DateTime? clearAt,
  }) => _do(
    'setStatusMessage:$icon$message',
    () => status = TalkUserStatus(
      presence: status.presence,
      icon: icon.isEmpty ? null : icon,
      message: message,
      clearAt: clearAt,
    ),
  );
  @override
  Future<TalkUserStatus> setPredefinedStatus(
    NextcloudCredential c,
    String id, {
    DateTime? clearAt,
  }) => _do('setPredefinedStatus:$id', () {
    final TalkPredefinedStatus p = predefined.firstWhere(
      (TalkPredefinedStatus x) => x.id == id,
    );
    return _asSetAnswer(
      status = TalkUserStatus(
        presence: status.presence,
        icon: p.icon,
        message: p.message,
        clearAt: clearAt,
        predefinedId: id,
      ),
    );
  });
  @override
  Future<void> clearStatusMessage(NextcloudCredential c) =>
      _do('clearStatusMessage', () {
        status = TalkUserStatus(presence: status.presence);
      });
  @override
  Future<List<TalkPredefinedStatus>> predefinedStatuses(
    NextcloudCredential c,
  ) => _do('predefinedStatuses', () => predefined);
}

/// Demo ready-made messages, marked as demo.
const List<TalkPredefinedStatus> demoPredefinedStatuses =
    <TalkPredefinedStatus>[
      TalkPredefinedStatus(
        id: 'meeting',
        icon: '📅',
        message: 'Demo: In einer Besprechung',
        clear: TalkStatusClear.oneHour,
      ),
      TalkPredefinedStatus(
        id: 'vacationing',
        icon: '🌴',
        message: 'Demo: Im Urlaub',
      ),
    ];
