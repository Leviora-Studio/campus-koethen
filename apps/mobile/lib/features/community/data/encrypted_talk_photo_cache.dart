// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import '../../../core/cache/campus_hive.dart';
import '../../../core/cache/encrypted_box.dart';
import '../domain/talk_message.dart';
import '../domain/talk_photo_store.dart';

/// [TalkPhotoStore] on an encrypted lazy `hive_ce` box: only the photo
/// being shown is read into memory, never the whole store.
///
/// The AES key lives in the keychain/keystore under its own name. Hive
/// encrypts values but not keys, so entries are stored under neutral slot
/// names (`p17`); which file a slot holds is kept only in the encrypted
/// index entry, together with the order in which photos were last shown.
class EncryptedTalkPhotoCache implements TalkPhotoStore {
  EncryptedTalkPhotoCache({
    FlutterSecureStorage? storage,
    HiveInterface? hive,
    Future<void> Function()? initializeHive,
    this.budgetBytes = 150 * 1024 * 1024,
    this.maxItemBytes = 12 * 1024 * 1024,
  }) : _storage = storage ?? EncryptedBox.deviceSecureStorage(),
       _hive = hive ?? Hive,
       _initializeHive = initializeHive ?? initCampusHive;

  static const String boxName = 'campus_talk_photos_v1';
  static const String keyStorageKey = 'talk.photos.key.v1';
  static const String _indexKey = 'index';

  /// All kept photos together stay below this.
  final int budgetBytes;

  /// A larger photo is shown, but not kept.
  final int maxItemBytes;

  final FlutterSecureStorage _storage;
  final HiveInterface _hive;
  final Future<void> Function() _initializeHive;

  LazyBox<Uint8List>? _box;
  Future<LazyBox<Uint8List>?>? _opening;
  _PhotoIndex? _index;

  /// Every change runs after the one before, so the index never loses one.
  Future<void> _queue = Future<void>.value();

  /// Set by [wipe]: nothing is opened or written by this instance again.
  bool _sealed = false;

  static String _idOf(TalkSharedFile file) =>
      '${file.path}|${file.sizeBytes ?? ''}|${file.mediaType ?? ''}';

  Future<T> _serial<T>(Future<T> Function() action) {
    final Future<T> result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<LazyBox<Uint8List>?> _open() {
    if (_sealed) return Future<LazyBox<Uint8List>?>.value();
    final LazyBox<Uint8List>? box = _box;
    if (box != null && box.isOpen) {
      return Future<LazyBox<Uint8List>?>.value(box);
    }
    return _opening ??= _openFresh().whenComplete(() => _opening = null);
  }

  Future<LazyBox<Uint8List>?> _openFresh() async {
    try {
      await _initializeHive();
      List<int>? key = _validKey(await _storage.read(key: keyStorageKey));
      if (key == null) {
        // Without its key the old ciphertext is noise: start over.
        await _hive.deleteBoxFromDisk(boxName);
        key = _hive.generateSecureKey();
        final String encoded = base64Encode(key);
        await _storage.write(key: keyStorageKey, value: encoded);
        if (await _storage.read(key: keyStorageKey) != encoded) return null;
      }
      LazyBox<Uint8List> box;
      try {
        box = await _hive.openLazyBox<Uint8List>(
          boxName,
          encryptionCipher: HiveAesCipher(key),
        );
      } catch (_) {
        // A cache is disposable: an unreadable box is replaced once.
        await _hive.deleteBoxFromDisk(boxName);
        box = await _hive.openLazyBox<Uint8List>(
          boxName,
          encryptionCipher: HiveAesCipher(key),
        );
      }
      if (_sealed) return null;
      final _PhotoIndex? index = _PhotoIndex.decode(await box.get(_indexKey));
      if (index == null) {
        // Slots nobody can name would never be counted or dropped.
        await box.clear();
      }
      _index = index ?? _PhotoIndex(<String, _PhotoEntry>{}, 0);
      return _box = box;
    } catch (_) {
      _box = null;
      return null;
    }
  }

  static List<int>? _validKey(String? encoded) {
    if (encoded == null) return null;
    try {
      final List<int> decoded = base64Decode(encoded);
      return decoded.length == 32 ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveIndex(LazyBox<Uint8List> box) =>
      box.put(_indexKey, _index!.encode());

  @override
  Future<Uint8List?> read(TalkSharedFile file) => _serial(() async {
    try {
      final LazyBox<Uint8List>? box = await _open();
      final _PhotoIndex? index = _index;
      if (box == null || index == null) return null;
      final String id = _idOf(file);
      final _PhotoEntry? entry = index.entries[id];
      if (entry == null) return null;
      final Uint8List? bytes = await box.get(entry.slot);
      if (bytes == null) {
        index.entries.remove(id);
        await _saveIndex(box);
        return null;
      }
      index.touch(id);
      await _saveIndex(box);
      return bytes;
    } catch (_) {
      return null;
    }
  });

  @override
  Future<void> write(TalkSharedFile file, Uint8List bytes) => _serial(() async {
    if (bytes.isEmpty || bytes.length > maxItemBytes) return;
    try {
      final LazyBox<Uint8List>? box = await _open();
      final _PhotoIndex? index = _index;
      if (box == null || index == null) return;
      final String id = _idOf(file);
      final _PhotoEntry? old = index.entries.remove(id);
      if (old != null) await box.delete(old.slot);
      final String slot = 'p${index.next++}';
      await box.put(slot, bytes);
      index.entries[id] = _PhotoEntry(slot, bytes.length);
      while (index.totalBytes > budgetBytes && index.entries.length > 1) {
        final String oldest = index.entries.keys.first;
        await box.delete(index.entries.remove(oldest)!.slot);
      }
      await _saveIndex(box);
    } catch (_) {
      // Not kept: it is fetched from Talk again next time.
    }
  });

  @override
  Future<bool> wipe() {
    _sealed = true;
    return _serial(() async {
      final Future<LazyBox<Uint8List>?>? opening = _opening;
      if (opening != null) await opening;
      bool keyAbsent = false;
      bool boxAbsent = false;
      try {
        await _initializeHive();
      } catch (_) {}
      try {
        await _storage.delete(key: keyStorageKey);
        keyAbsent = await _storage.read(key: keyStorageKey) == null;
      } catch (_) {}
      try {
        final LazyBox<Uint8List>? box = _box;
        if (box != null && box.isOpen) await box.close();
        _box = null;
        _index = null;
        await _hive.deleteBoxFromDisk(boxName);
        boxAbsent = !await _hive.boxExists(boxName);
      } catch (_) {}
      return keyAbsent && boxAbsent;
    });
  }
}

class _PhotoEntry {
  const _PhotoEntry(this.slot, this.bytes);

  final String slot;
  final int bytes;
}

/// Which slot holds which photo, oldest shown first.
class _PhotoIndex {
  _PhotoIndex(this.entries, this.next);

  final Map<String, _PhotoEntry> entries;
  int next;

  int get totalBytes =>
      entries.values.fold(0, (int sum, _PhotoEntry e) => sum + e.bytes);

  void touch(String id) {
    final _PhotoEntry? entry = entries.remove(id);
    if (entry != null) entries[id] = entry;
  }

  /// Validated field by field; `null` for anything unexpected. No index at
  /// all is a new, empty store.
  static _PhotoIndex? decode(Uint8List? raw) {
    const _PhotoIndex? empty = null;
    if (raw == null) return _PhotoIndex(<String, _PhotoEntry>{}, 0);
    try {
      final Object? json = jsonDecode(utf8.decode(raw));
      if (json is! Map<String, Object?>) return empty;
      final Object? next = json['next'];
      final Object? items = json['items'];
      if (next is! int || next < 0 || items is! List<Object?>) return empty;
      final Map<String, _PhotoEntry> entries = <String, _PhotoEntry>{};
      for (final Object? item in items) {
        if (item is! List<Object?> || item.length != 3) return empty;
        final Object? id = item[0];
        final Object? slot = item[1];
        final Object? bytes = item[2];
        if (id is! String || slot is! String || bytes is! int || bytes < 0) {
          return empty;
        }
        entries[id] = _PhotoEntry(slot, bytes);
      }
      return _PhotoIndex(entries, next);
    } catch (_) {
      return empty;
    }
  }

  Uint8List encode() => Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object>{
        'next': next,
        'items': <List<Object>>[
          for (final MapEntry<String, _PhotoEntry> e in entries.entries)
            <Object>[e.key, e.value.slot, e.value.bytes],
        ],
      }),
    ),
  );
}
