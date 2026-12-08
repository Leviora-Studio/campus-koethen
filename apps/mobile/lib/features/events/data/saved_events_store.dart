// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'package:hive_ce_flutter/hive_flutter.dart';

import '../../../core/cache/encrypted_box.dart';
import '../../../core/cache/encrypted_user_box.dart';

import '../domain/saved_event_snapshot.dart';

enum SavedEventsStoreOperation { open, migrate, read, write }

/// A typed persistence failure for the user's saved-event collection.
class SavedEventsStoreFailure implements Exception {
  const SavedEventsStoreFailure(this.operation, this.cause);

  final SavedEventsStoreOperation operation;
  final Object cause;

  @override
  String toString() => 'SavedEventsStoreFailure($operation, $cause)';
}

/// Persists the offline saved-events list ("Meine gemerkten Events").
///
/// Each snapshot is stored under its stable [SavedEventSnapshot.eventRef].
/// Failures are surfaced because these are user choices, not a disposable
/// content cache.
abstract interface class SavedEventsStore {
  Future<List<SavedEventSnapshot>> readAll();
  Future<void> writeAll(List<SavedEventSnapshot> snapshots);
  Future<void> upsert(SavedEventSnapshot snapshot);
  Future<void> upsertAll(Iterable<SavedEventSnapshot> snapshots);
  Future<void> delete(String eventRef);
}

class HiveSavedEventsStore implements SavedEventsStore {
  /// The list lives in an encrypted box whose key is held by the
  /// keychain/keystore; the earlier plaintext box is moved into it once
  /// ([openEncryptedUserBox]). [box] replaces all of that in tests.
  factory HiveSavedEventsStore({
    Box<String>? box,
    Future<void> Function()? initializeHive,
  }) {
    final EncryptedBox encrypted = EncryptedBox(
      boxName: boxName,
      keyStorageKey: keyStorageKey,
      initializeHive: initializeHive,
      // User data, not a cache: an unopenable box is kept for a retry.
      discardUnreadable: false,
    );
    return HiveSavedEventsStore._(
      box,
      () => openEncryptedUserBox(
        encrypted,
        legacy: const PlaintextBox(legacyBoxName),
      ),
    );
  }

  HiveSavedEventsStore._(this._box, this._openBox);

  static const String boxName = 'campus_saved_events_secure_v1';
  static const String keyStorageKey = 'savedEvents.key.v1';

  /// The plaintext box of earlier versions.
  static const String legacyBoxName = 'campus_saved_events_v1';
  static const String _itemsKey = 'items';
  static const String _schemaKey = '_schema';
  static const String _schemaVersion = '3';
  static const String _eventPrefix = 'event.';

  /// The random secret behind the entry keys. A value, so it is encrypted.
  static const String _saltKey = '_keySalt';

  Box<String>? _box;
  List<int>? _salt;
  final Future<Box<String>> Function() _openBox;
  Future<Box<String>>? _readyFuture;

  Future<Box<String>> _ready() async {
    final Future<Box<String>>? pending = _readyFuture;
    if (pending != null) return pending;
    final Future<Box<String>> created = _openAndMigrate();
    _readyFuture = created;
    try {
      return await created;
    } catch (_) {
      if (identical(_readyFuture, created)) _readyFuture = null;
      rethrow;
    }
  }

  Future<Box<String>> _openAndMigrate() async {
    final Box<String> box = await _open();
    await _migrate(box);
    return box;
  }

  /// Reads the key secret, or creates one; `true` when it is new.
  Future<bool> _loadSalt(Box<String> box) async {
    final String? stored = box.get(_saltKey);
    if (stored != null) {
      final List<int> salt = base64Decode(stored);
      if (salt.length != 32) throw const FormatException('Invalid key salt');
      _salt = salt;
      return false;
    }
    final Random random = Random.secure();
    final List<int> salt = List<int>.generate(32, (_) => random.nextInt(256));
    await box.put(_saltKey, base64Encode(salt));
    _salt = salt;
    return true;
  }

  Future<Box<String>> _open() async {
    if (_box != null && _box!.isOpen) return _box!;
    try {
      _box = await _openBox();
      return _box!;
    } catch (error) {
      throw SavedEventsStoreFailure(SavedEventsStoreOperation.open, error);
    }
  }

  /// Brings every entry under its opaque key.
  ///
  /// Hive encrypts values, not keys. Schema 2 kept each snapshot under
  /// `event.<eventRef>`, which showed which events someone saved to anyone
  /// reading the file, and schema 1 kept one list. Both are rewritten under
  /// keyed hashes of the reference ([_eventKey]), and the box is compacted
  /// so the old keys leave the file's log too. A new secret (first open, or
  /// one lost) re-keys every entry as well.
  Future<void> _migrate(Box<String> box) async {
    try {
      final bool newSalt = await _loadSalt(box);
      final String? schema = box.get(_schemaKey);
      if (schema == _schemaVersion && !newSalt) return;
      final Map<String, SavedEventSnapshot> byRef =
          <String, SavedEventSnapshot>{};
      final String? list = box.get(_itemsKey);
      // A list left behind by schema 2's own cleanup is stale.
      if (list != null && schema == null) {
        for (final SavedEventSnapshot snapshot in _decodeSnapshots(list)) {
          byRef[snapshot.eventRef] = snapshot;
        }
      }
      final List<String> oldKeys = <String>[
        for (final Object? key in box.keys)
          if (key is String && key.startsWith(_eventPrefix)) key,
      ];
      for (final String key in oldKeys) {
        final SavedEventSnapshot? snapshot = SavedEventSnapshot.fromJson(
          jsonDecode(box.get(key) ?? ''),
        );
        if (snapshot == null) {
          throw const FormatException('Invalid saved event');
        }
        byRef[snapshot.eventRef] = snapshot;
      }
      final Map<String, String> entries = <String, String>{
        for (final SavedEventSnapshot snapshot in byRef.values)
          _eventKey(snapshot.eventRef): jsonEncode(snapshot.toJson()),
      };
      await box.putAll(<String, String>{
        ...entries,
        _schemaKey: _schemaVersion,
      });
      await box.deleteAll(<String>[
        _itemsKey,
        for (final String key in oldKeys)
          if (!entries.containsKey(key)) key,
      ]);
      await box.compact();
    } catch (error) {
      if (error is SavedEventsStoreFailure) rethrow;
      throw SavedEventsStoreFailure(SavedEventsStoreOperation.migrate, error);
    }
  }

  @override
  Future<List<SavedEventSnapshot>> readAll() async {
    try {
      final Box<String> box = await _ready();
      final List<SavedEventSnapshot> snapshots = <SavedEventSnapshot>[];
      for (final Object key in box.keys) {
        if (key is! String || !key.startsWith(_eventPrefix)) continue;
        final String? raw = box.get(key);
        if (raw == null) throw const FormatException('Missing saved event');
        final SavedEventSnapshot? snapshot = SavedEventSnapshot.fromJson(
          jsonDecode(raw),
        );
        if (snapshot == null) {
          throw const FormatException('Invalid saved event');
        }
        snapshots.add(snapshot);
      }
      snapshots.sort(_compareSnapshots);
      return snapshots;
    } catch (error) {
      if (error is SavedEventsStoreFailure) rethrow;
      throw SavedEventsStoreFailure(SavedEventsStoreOperation.read, error);
    }
  }

  @override
  Future<void> writeAll(List<SavedEventSnapshot> snapshots) async {
    try {
      final Box<String> box = await _ready();
      final Set<String> nextKeys = snapshots
          .map((SavedEventSnapshot snapshot) => _eventKey(snapshot.eventRef))
          .toSet();
      await box.putAll(<String, String>{
        for (final SavedEventSnapshot snapshot in snapshots)
          _eventKey(snapshot.eventRef): jsonEncode(snapshot.toJson()),
      });
      await box.deleteAll(<Object>[
        for (final Object key in box.keys)
          if (key is String &&
              key.startsWith(_eventPrefix) &&
              !nextKeys.contains(key))
            key,
      ]);
    } catch (error) {
      if (error is SavedEventsStoreFailure) rethrow;
      throw SavedEventsStoreFailure(SavedEventsStoreOperation.write, error);
    }
  }

  @override
  Future<void> upsert(SavedEventSnapshot snapshot) =>
      upsertAll(<SavedEventSnapshot>[snapshot]);

  @override
  Future<void> upsertAll(Iterable<SavedEventSnapshot> snapshots) async {
    try {
      final Box<String> box = await _ready();
      await box.putAll(<String, String>{
        for (final SavedEventSnapshot snapshot in snapshots)
          _eventKey(snapshot.eventRef): jsonEncode(snapshot.toJson()),
      });
    } catch (error) {
      if (error is SavedEventsStoreFailure) rethrow;
      throw SavedEventsStoreFailure(SavedEventsStoreOperation.write, error);
    }
  }

  @override
  Future<void> delete(String eventRef) async {
    try {
      final Box<String> box = await _ready();
      await box.delete(_eventKey(eventRef));
    } catch (error) {
      if (error is SavedEventsStoreFailure) rethrow;
      throw SavedEventsStoreFailure(SavedEventsStoreOperation.write, error);
    }
  }

  /// An entry's key: a keyed hash of its reference, so the key says nothing
  /// without the secret, which is itself encrypted.
  String _eventKey(String eventRef) {
    final List<int> digest = Hmac(
      sha256,
      _salt!,
    ).convert(utf8.encode(eventRef)).bytes;
    return '$_eventPrefix${base64Url.encode(digest).replaceAll('=', '')}';
  }

  static List<SavedEventSnapshot> _decodeSnapshots(String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Invalid saved-event list');
    }
    final List<SavedEventSnapshot> snapshots = <SavedEventSnapshot>[];
    for (final Object? value in decoded) {
      final SavedEventSnapshot? snapshot = SavedEventSnapshot.fromJson(value);
      if (snapshot == null) {
        throw const FormatException('Invalid saved event');
      }
      snapshots.add(snapshot);
    }
    return snapshots;
  }

  static int _compareSnapshots(
    SavedEventSnapshot left,
    SavedEventSnapshot right,
  ) {
    final int bySavedAt = left.savedAt.compareTo(right.savedAt);
    return bySavedAt != 0 ? bySavedAt : left.eventRef.compareTo(right.eventRef);
  }
}

/// In-memory store used by tests and as a safe fallback.
class MemorySavedEventsStore implements SavedEventsStore {
  List<SavedEventSnapshot> _items = const <SavedEventSnapshot>[];

  @override
  Future<List<SavedEventSnapshot>> readAll() async =>
      List<SavedEventSnapshot>.unmodifiable(_items);

  @override
  Future<void> writeAll(List<SavedEventSnapshot> snapshots) async {
    _items = List<SavedEventSnapshot>.unmodifiable(snapshots);
  }

  @override
  Future<void> upsert(SavedEventSnapshot snapshot) =>
      upsertAll(<SavedEventSnapshot>[snapshot]);

  @override
  Future<void> upsertAll(Iterable<SavedEventSnapshot> snapshots) async {
    final List<SavedEventSnapshot> next = List<SavedEventSnapshot>.of(_items);
    for (final SavedEventSnapshot snapshot in snapshots) {
      final int index = next.indexWhere(
        (SavedEventSnapshot item) => item.eventRef == snapshot.eventRef,
      );
      if (index < 0) {
        next.add(snapshot);
      } else {
        next[index] = snapshot;
      }
    }
    _items = List<SavedEventSnapshot>.unmodifiable(next);
  }

  @override
  Future<void> delete(String eventRef) async {
    _items = List<SavedEventSnapshot>.unmodifiable(
      _items.where(
        (SavedEventSnapshot snapshot) => snapshot.eventRef != eventRef,
      ),
    );
  }
}
