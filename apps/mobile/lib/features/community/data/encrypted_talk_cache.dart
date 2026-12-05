// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import '../../../core/cache/encrypted_box.dart';
import '../domain/community_flags.dart';
import '../domain/community_folders.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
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
  static const String _folders = 'folders.v1';
  static const String _notified = 'notified.v1';
  static String _chat(String token) => 'chat.v1.$token';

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
  Future<List<TalkRoom>?> readRooms() async {
    final Object? json = await _readJson(_rooms);
    if (json is! List) return null;
    return <TalkRoom>[for (final Object? raw in json) ?decodeRoom(raw)];
  }

  @override
  Future<void> writeRooms(List<TalkRoom> rooms) =>
      _writeJson(_rooms, rooms.map(encodeRoom).toList());

  @override
  Future<ChatFolders> readFolders() async =>
      ChatFolders.fromJson(await _readJson(_folders));

  @override
  Future<void> writeFolders(ChatFolders folders) =>
      _writeJson(_folders, folders.toJson());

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

  @override
  Future<bool> wipe() async {
    try {
      return (await _box.wipeChecked()).isComplete;
    } catch (_) {
      return false;
    }
  }
}
