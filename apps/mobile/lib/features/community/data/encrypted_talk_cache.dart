// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import '../../../core/cache/encrypted_box.dart';
import '../domain/chat_look.dart';
import '../domain/community_flags.dart';
import '../domain/community_folders.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
import '../domain/talk_tags.dart';
import 'talk_codec.dart';

/// [TalkLocalStore] on the shared [EncryptedBox] (encrypted at rest with a
/// device-held key in the keychain/keystore, readable after first unlock so
/// the background check can use it).
class EncryptedTalkCache implements TalkLocalStore {
  EncryptedTalkCache([EncryptedBox? box])
    : _box =
          box ??
          EncryptedBox(
            boxName: 'campus_talk_cache_v1',
            keyStorageKey: 'talk.cache.key.v1',
          );

  final EncryptedBox _box;

  /// Messages kept per chat; older ones are reloaded from Talk on demand.
  static const int maxCachedMessages = 100;

  /// Notification ids remembered to avoid showing one twice.
  static const int maxNotifiedIds = 500;

  static const String _rooms = 'rooms.v1';
  static const String _tags = 'tags.v1';

  /// The sections of earlier versions; read once for the move to Talk.
  static const String _localSections = 'folders.v1';
  static const String _notified = 'notified.v1';
  static const String _looks = 'looks.v1';
  static String _chat(String token) => 'chat.v1.$token';
  static String _commonRead(String token) => 'chatread.v1.$token';

  Future<Object?> _readJson(String key) async {
    try {
      final String? raw = await _box.read(key);
      return raw == null ? null : jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeJson(String key, Object? value) async {
    try {
      await _box.write(key, jsonEncode(value));
    } catch (_) {
      // A cache that cannot store is an unavailable optimisation.
    }
  }

  @override
  Future<Map<String, ChatLookOverride>?> readChatLooks() async {
    try {
      final String? raw = await _box.read(_looks);
      return raw == null
          ? <String, ChatLookOverride>{}
          : decodeChatLooks(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeChatLooks(Map<String, ChatLookOverride> looks) =>
      _writeJson(_looks, encodeChatLooks(looks));

  @override
  Future<List<TalkRoom>?> readRooms() async {
    final Object? json = await _readJson(_rooms);
    if (json is! List) return null;
    return <TalkRoom>[for (final Object? raw in json) ?decodeRoom(raw)];
  }

  @override
  Future<void> writeRooms(List<TalkRoom> rooms) =>
      _writeJson(_rooms, rooms.map(encodeRoom).toList());

  @override
  Future<List<TalkTag>?> readTags() async {
    final Object? json = await _readJson(_tags);
    if (json is! List) return null;
    return <TalkTag>[for (final Object? raw in json) ?decodeTag(raw)];
  }

  @override
  Future<void> writeTags(List<TalkTag> tags) =>
      _writeJson(_tags, tags.map(encodeTag).toList());

  @override
  Future<LocalChatSections?> readLocalSections() async =>
      LocalChatSections.fromJson(await _readJson(_localSections));

  @override
  Future<void> deleteLocalSections() async {
    try {
      await _box.delete(_localSections);
    } catch (_) {
      // Tried again on the next start; the move to Talk is repeatable.
    }
  }

  @override
  Future<List<TalkMessage>?> readMessages(String token) async {
    if (!isValidTalkToken(token)) return null;
    final Object? json = await _readJson(_chat(token));
    if (json is! List) return null;
    return <TalkMessage>[for (final Object? raw in json) ?decodeMessage(raw)];
  }

  @override
  Future<void> writeMessages(String token, List<TalkMessage> messages) {
    if (!isValidTalkToken(token)) return Future<void>.value();
    final List<TalkMessage> tail = messages.length > maxCachedMessages
        ? messages.sublist(messages.length - maxCachedMessages)
        : messages;
    return _writeJson(_chat(token), tail.map(encodeMessage).toList());
  }

  @override
  Future<int?> readCommonRead(String token) async {
    if (!isValidTalkToken(token)) return null;
    final Object? json = await _readJson(_commonRead(token));
    return json is int ? json : null;
  }

  @override
  Future<void> writeCommonRead(String token, int messageId) {
    if (!isValidTalkToken(token)) return Future<void>.value();
    return _writeJson(_commonRead(token), messageId);
  }

  @override
  Future<List<int>?> readNotifiedIds() async {
    final Object? json = await _readJson(_notified);
    if (json is! List) return null;
    return <int>[
      for (final Object? id in json)
        if (id is int) id,
    ];
  }

  @override
  Future<void> writeNotifiedIds(List<int> ids) => _writeJson(
    _notified,
    ids.length > maxNotifiedIds
        ? ids.sublist(ids.length - maxNotifiedIds)
        : ids,
  );

  /// Deletes everything and keeps this instance closed afterwards: a request
  /// that was still running at logout and answers late must not recreate the
  /// box and write chats back to disk. The next session gets a fresh store
  /// (see `talkLocalStoreProvider`).
  @override
  Future<bool> wipe() async {
    try {
      return (await _box.wipeAndSeal()).isComplete;
    } catch (_) {
      return false;
    }
  }
}
