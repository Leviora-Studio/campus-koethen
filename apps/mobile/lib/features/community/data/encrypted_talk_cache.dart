// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';

import '../../../core/cache/encrypted_box.dart';
import '../domain/chat_history_sync.dart';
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
            opaqueKeys: true,
          );

  final EncryptedBox _box;

  /// Messages kept per chat, the newest ones; older ones are loaded from
  /// Talk on demand. Enough for months of a busy group, so chats open and
  /// can be searched offline, as in a messenger.
  static const int maxCachedMessages = kTalkKeptMessagesPerChat;

  /// Messages per stored block. A new message rewrites only the newest
  /// block, not the whole history.
  static const int messagesPerBlock = 250;

  static final int _maxBlocks = (maxCachedMessages / messagesPerBlock).ceil();

  final Map<String, Future<void>> _tokenLocks = <String, Future<void>>{};

  /// Serialises per-token message/meta reads, writes and deletes so concurrent
  /// updates from background sync and an open chat cannot interleave block
  /// indices or leave orphaned blocks behind.
  Future<T> _serialized<T>(String token, Future<T> Function() action) {
    final Future<void> previous = _tokenLocks[token] ?? Future<void>.value();
    final Completer<void> done = Completer<void>();
    final Future<void> next = done.future;
    _tokenLocks[token] = next;
    return previous
        .catchError((Object _) {})
        .then((_) => action())
        .whenComplete(() {
          if (identical(_tokenLocks[token], next)) {
            _tokenLocks.remove(token);
          }
          if (!done.isCompleted) done.complete();
        });
  }

  static const String _rooms = 'rooms.v1';
  static const String _tags = 'tags.v1';

  /// The sections of earlier versions; read once for the move to Talk.
  static const String _localSections = 'folders.v1';
  static const String _looks = 'looks.v1';

  /// The single-list form of earlier versions; read until the next write.
  static String _legacyChat(String token) => 'chat.v1.$token';
  static String _chatMeta(String token) => 'chatmeta.v2.$token';
  static String _chatBlock(String token, int index) => 'chat.v2.$token.$index';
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

  /// Null when the cache cannot be read: only a readable cache without looks
  /// means "none", which lets the clean-up remove unused pictures.
  @override
  Future<Map<String, ChatLookOverride>?> readChatLooks() async {
    try {
      final String? raw = await _box.readChecked(_looks);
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

  /// `(blocks, complete)` of a chat in the block form, or null.
  Future<(int, bool)?> _readMeta(String token) async {
    final Object? json = await _readJson(_chatMeta(token));
    if (json is! Map) return null;
    final Object? blocks = json['b'];
    if (blocks is! int || blocks < 0) return null;
    return (blocks > _maxBlocks ? _maxBlocks : blocks, json['c'] == true);
  }

  @override
  Future<List<TalkMessage>?> readMessages(String token) {
    if (!isValidTalkToken(token)) return Future<List<TalkMessage>?>.value();
    return _serialized(token, () async {
      final (int, bool)? meta = await _readMeta(token);
      final List<Object?> raw = <Object?>[];
      if (meta == null) {
        final Object? json = await _readJson(_legacyChat(token));
        if (json is! List) return null;
        raw.addAll(json);
      } else {
        for (int i = 0; i < meta.$1; i++) {
          final Object? block = await _readJson(_chatBlock(token, i));
          if (block is List) raw.addAll(block);
        }
      }
      // By id, once each: a write cut short must not show a message twice.
      final Map<int, TalkMessage> byId = <int, TalkMessage>{
        for (final Object? entry in raw)
          if (decodeMessage(entry) case final TalkMessage m) m.id: m,
      };
      return byId.values.toList()
        ..sort((TalkMessage a, TalkMessage b) => a.id.compareTo(b.id));
    });
  }

  @override
  Future<bool> readHistoryComplete(String token) {
    if (!isValidTalkToken(token)) return Future<bool>.value(false);
    return _serialized(
      token,
      () async => (await _readMeta(token))?.$2 ?? false,
    );
  }

  @override
  Future<void> writeMessages(
    String token,
    List<TalkMessage> messages, {
    bool? historyComplete,
  }) {
    if (!isValidTalkToken(token)) return Future<void>.value();
    return _serialized(token, () async {
      try {
        final (int, bool)? before = await _readMeta(token);
        final bool cut = messages.length > maxCachedMessages;
        final List<TalkMessage> tail = cut
            ? messages.sublist(messages.length - maxCachedMessages)
            : messages;
        final bool complete = !cut && (historyComplete ?? before?.$2 ?? false);
        final int blocks = (tail.length / messagesPerBlock).ceil();
        final Map<String, String> changed = <String, String>{};
        for (int i = 0; i < blocks; i++) {
          final int end = (i + 1) * messagesPerBlock;
          final String encoded = jsonEncode(<Object?>[
            for (final TalkMessage m in tail.sublist(
              i * messagesPerBlock,
              end < tail.length ? end : tail.length,
            ))
              encodeMessage(m),
          ]);
          final String key = _chatBlock(token, i);
          // Unchanged blocks are not written again: a new message touches
          // the newest block only.
          if (await _box.read(key) != encoded) changed[key] = encoded;
        }
        // The blocks and the note on how many there are in one write.
        changed[_chatMeta(token)] = jsonEncode(<String, Object?>{
          'b': blocks,
          'c': complete,
        });
        await _box.writeAll(changed);
        for (int i = blocks; i < (before?.$1 ?? 0); i++) {
          await _box.delete(_chatBlock(token, i));
        }
        if (before == null) await _box.delete(_legacyChat(token));
      } catch (_) {
        // A cache that cannot store is an unavailable optimisation.
      }
    });
  }

  @override
  Future<void> deleteMessages(String token) {
    if (!isValidTalkToken(token)) return Future<void>.value();
    return _serialized(token, () async {
      try {
        final (int, bool)? before = await _readMeta(token);
        await _box.delete(_chatMeta(token));
        for (int i = 0; i < (before?.$1 ?? 0); i++) {
          await _box.delete(_chatBlock(token, i));
        }
        await _box.delete(_legacyChat(token));
        await _box.delete(_commonRead(token));
      } catch (_) {
        // Best effort: the room is already gone from the account.
      }
    });
  }

  @override
  Future<int?> readCommonRead(String token) {
    if (!isValidTalkToken(token)) return Future<int?>.value();
    return _serialized(token, () async {
      final Object? json = await _readJson(_commonRead(token));
      return json is int ? json : null;
    });
  }

  @override
  Future<void> writeCommonRead(String token, int messageId) {
    if (!isValidTalkToken(token)) return Future<void>.value();
    return _serialized(token, () => _writeJson(_commonRead(token), messageId));
  }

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
