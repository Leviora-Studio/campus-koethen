// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import '../security/app_secure_storage.dart';
import 'campus_hive.dart';

enum EncryptedBoxOpenFailure {
  secureStorageUnavailable,
  hiveUnavailable,
  cleanupFailed,
}

class EncryptedBoxOpenResult {
  const EncryptedBoxOpenResult._({this.failure});

  const EncryptedBoxOpenResult.opened() : this._();

  const EncryptedBoxOpenResult.failed(EncryptedBoxOpenFailure failure)
    : this._(failure: failure);

  final EncryptedBoxOpenFailure? failure;

  bool get isOpen => failure == null;
}

class EncryptedBoxWipeResult {
  const EncryptedBoxWipeResult({
    required this.keyAbsent,
    required this.boxAbsent,
  });

  final bool keyAbsent;
  final bool boxAbsent;

  bool get isComplete => keyAbsent && boxAbsent;
}

/// Thrown by [EncryptedBox.readChecked] when the box could not be opened or
/// read.
///
/// Carries neither the platform error nor anything that was stored: callers
/// only need to know that "nothing there" is **not** what happened.
class EncryptedBoxUnavailable implements Exception {
  const EncryptedBoxUnavailable();

  @override
  String toString() => 'EncryptedBoxUnavailable';
}

/// A string key/value store backed by an encrypted `hive_ce` box.
///
/// Normal reads and writes fail soft. Security-sensitive initialization and
/// deletion use [openChecked] and [wipeChecked], which verify key material and
/// artifact absence without exposing raw platform errors or stored values.
///
/// Opening and wiping run **one at a time** per instance. Two callers that
/// reach a fresh box in the same frame share a single open attempt: separate
/// attempts would each generate a key, Hive would keep the box opened with
/// the first one and ignore the second, while the keystore ended up holding
/// the second — and the next start would silently truncate the box.
class EncryptedBox {
  EncryptedBox({
    required this.boxName,
    required this.keyStorageKey,
    FlutterSecureStorage? storage,
    HiveInterface? hive,
    Future<void> Function()? initializeHive,
    this.discardUnreadable = true,
    bool opaqueKeys = false,
  }) : _storage = storage ?? deviceSecureStorage(),
       _hive = hive ?? Hive,
       _initializeHive = initializeHive ?? initCampusHive,
       // Private field keeps mock `implements EncryptedBox` classes untouched.
       // ignore: prefer_initializing_formals
       _opaqueKeys = opaqueKeys;

  final String boxName;
  final String keyStorageKey;

  /// Whether logical keys are hashed with an HMAC derived from the box's
  /// encryption key before being handed to Hive.
  ///
  /// Hive encrypts values, not key frames. Enabling this prevents sensitive
  /// identifiers (such as Talk room tokens or Moodle course/module IDs) from
  /// appearing in plaintext inside the `.hive` file. Existing plaintext keys
  /// are migrated transparently on open.
  final bool _opaqueKeys;

  /// Whether a box that its valid key cannot open may be deleted and
  /// recreated empty.
  ///
  /// Right for a cache, which is rebuilt from its source. Wrong for user data
  /// that exists nowhere else — the status links of submitted requests are
  /// the only access to those cases — so such stores pass `false`: an
  /// unopenable box is left on disk untouched and reported as unavailable,
  /// and only the explicit [wipeChecked] removes it.
  ///
  /// A box whose key is **missing** is discarded either way: without the key
  /// (gone after a keystore reset, or never restored onto a new device) the
  /// ciphertext cannot be decrypted by anyone, and keeping it would only
  /// lock the feature.
  final bool discardUnreadable;

  final FlutterSecureStorage _storage;
  final HiveInterface _hive;
  final Future<void> Function() _initializeHive;

  static const String _opaqueKeyPrefix = 'h:';

  Box<String>? _box;
  Hmac? _keyMac;

  /// The open attempt in flight, shared by every caller arriving meanwhile.
  Future<EncryptedBoxOpenResult>? _opening;

  /// Explicit [openChecked] queued to lift a seal or wait behind a pending wipe.
  Future<EncryptedBoxOpenResult>? _unsealingOpen;

  /// Tail of the open/wipe queue: lifecycle steps never overlap.
  Future<void> _lifecycle = Future<void>.value();

  /// Number of wipes queued or running. While > 0, fast-path opens must not
  /// hand out the currently open box before the wipe closes and deletes it.
  int _pendingWipes = 0;

  /// Set by [wipeAndSeal]: implicit opens behind [read], [write] and the
  /// other accessors are refused until [openChecked] is called again.
  bool _sealed = false;

  /// The app-wide keychain/keystore configuration — see
  /// [appSecureStorage]. Kept as a named member because the box's
  /// constructor reads it as a default.
  static FlutterSecureStorage deviceSecureStorage() => appSecureStorage();

  /// Opens the box, creating and verifying its key on first use.
  ///
  /// An explicit open: it also lifts the seal a [wipeAndSeal] put in place,
  /// waiting behind any queued wipe so it never returns a doomed box.
  Future<EncryptedBoxOpenResult> openChecked() {
    if (!_sealed && _pendingWipes == 0) {
      return _openShared();
    }
    final Future<EncryptedBoxOpenResult>? current = _unsealingOpen;
    if (current != null) return current;
    late final Future<EncryptedBoxOpenResult> pending;
    pending = _openUnsealing().whenComplete(() {
      if (identical(_unsealingOpen, pending)) _unsealingOpen = null;
    });
    _unsealingOpen = pending;
    return pending;
  }

  Future<EncryptedBoxOpenResult> _openUnsealing() => _exclusive(() async {
    _sealed = false;
    return _openFresh();
  });

  Future<EncryptedBoxOpenResult> _openShared() {
    final Box<String>? box = _box;
    if (_pendingWipes == 0 && !_sealed && box != null && box.isOpen) {
      return Future<EncryptedBoxOpenResult>.value(
        const EncryptedBoxOpenResult.opened(),
      );
    }
    final Future<EncryptedBoxOpenResult>? current = _opening;
    if (current != null) return current;
    late final Future<EncryptedBoxOpenResult> pending;
    pending = _exclusive(_openFresh).whenComplete(() {
      if (identical(_opening, pending)) _opening = null;
    });
    _opening = pending;
    return pending;
  }

  /// Runs [action] after every open or wipe queued before it.
  Future<T> _exclusive<T>(Future<T> Function() action) {
    final Future<T> result = _lifecycle.then((_) => action());
    _lifecycle = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<EncryptedBoxOpenResult> _openFresh() async {
    final Box<String>? box = _box;
    if (box != null && box.isOpen) {
      return const EncryptedBoxOpenResult.opened();
    }
    // Sealed after this attempt was queued: the wipe that sealed it wins, and
    // nothing may recreate the key or the box behind its back.
    if (_sealed) {
      return const EncryptedBoxOpenResult.failed(
        EncryptedBoxOpenFailure.hiveUnavailable,
      );
    }
    try {
      return await _openUnguarded();
    } catch (_) {
      _box = null;
      _keyMac = null;
      return const EncryptedBoxOpenResult.failed(
        EncryptedBoxOpenFailure.hiveUnavailable,
      );
    }
  }

  Future<EncryptedBoxOpenResult> _openUnguarded() async {
    try {
      await _initializeHive();
    } catch (_) {
      return const EncryptedBoxOpenResult.failed(
        EncryptedBoxOpenFailure.hiveUnavailable,
      );
    }

    String? encodedKey;
    try {
      encodedKey = await _storage.read(key: keyStorageKey);
    } catch (_) {
      return const EncryptedBoxOpenResult.failed(
        EncryptedBoxOpenFailure.secureStorageUnavailable,
      );
    }

    List<int>? key = _validKey(encodedKey);
    if (key == null) {
      if (!await _deleteBoxAndConfirm()) {
        return const EncryptedBoxOpenResult.failed(
          EncryptedBoxOpenFailure.cleanupFailed,
        );
      }
      key = _hive.generateSecureKey();
      if (key.length != 32) {
        return const EncryptedBoxOpenResult.failed(
          EncryptedBoxOpenFailure.secureStorageUnavailable,
        );
      }
      final String generated = base64Encode(key);
      try {
        await _storage.write(key: keyStorageKey, value: generated);
        final String? written = await _storage.read(key: keyStorageKey);
        if (written != generated || _validKey(written) == null) {
          return const EncryptedBoxOpenResult.failed(
            EncryptedBoxOpenFailure.secureStorageUnavailable,
          );
        }
      } catch (_) {
        return const EncryptedBoxOpenResult.failed(
          EncryptedBoxOpenFailure.secureStorageUnavailable,
        );
      }
    }

    if (await _openWithKey(key)) {
      return const EncryptedBoxOpenResult.opened();
    }

    // User data stays exactly where it is: the failure may be transient, and
    // retrying — or the explicit wipe — is the caller's decision.
    if (!discardUnreadable) {
      return const EncryptedBoxOpenResult.failed(
        EncryptedBoxOpenFailure.hiveUnavailable,
      );
    }

    // A cache is disposable. A valid key with an unreadable box is recovered
    // once by deleting the corrupt/incompatible ciphertext and reopening empty.
    if (!await _deleteBoxAndConfirm() || !await _openWithKey(key)) {
      return const EncryptedBoxOpenResult.failed(
        EncryptedBoxOpenFailure.hiveUnavailable,
      );
    }
    return const EncryptedBoxOpenResult.opened();
  }

  Future<bool> _openWithKey(List<int> key) async {
    try {
      final Box<String> opened = await _hive.openBox<String>(
        boxName,
        encryptionCipher: HiveAesCipher(key),
      );
      if (_opaqueKeys) {
        final List<int> macKey = Hmac(
          sha256,
          key,
        ).convert(utf8.encode('campi-hive-key-v1')).bytes;
        _keyMac = Hmac(sha256, macKey);
        await _migrateLegacyKeys(opened);
      } else {
        _keyMac = null;
      }
      _box = opened;
      return true;
    } catch (_) {
      _box = null;
      _keyMac = null;
      return false;
    }
  }

  String _storageKey(String key) {
    if (!_opaqueKeys) return key;
    return '$_opaqueKeyPrefix${_keyMac!.convert(utf8.encode(key))}';
  }

  Future<void> _migrateLegacyKeys(Box<String> box) async {
    final List<String> legacy = box.keys
        .whereType<String>()
        .where((String k) => !k.startsWith(_opaqueKeyPrefix))
        .toList(growable: false);
    for (final String oldKey in legacy) {
      final String? value = box.get(oldKey);
      if (value != null) {
        final String hashed = _storageKey(oldKey);
        if (!box.containsKey(hashed)) {
          await box.put(hashed, value);
        }
      }
      await box.delete(oldKey);
    }
    if (legacy.isNotEmpty) {
      await box.compact();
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

  Future<bool> _deleteBoxAndConfirm() async {
    try {
      if (_box?.isOpen ?? false) await _box!.close();
      _box = null;
      _keyMac = null;
      await _hive.deleteBoxFromDisk(boxName);
      return !await _hive.boxExists(boxName);
    } catch (_) {
      return false;
    }
  }

  /// The implicit open behind every read and write. Refused while sealed.
  Future<Box<String>?> _open() async {
    if (_sealed) return null;
    final EncryptedBoxOpenResult result = await _openShared();
    // Sealed or wiped while this open was running: the box is about to be wiped.
    if (_sealed || _pendingWipes > 0 || !result.isOpen) return null;
    return _box;
  }

  Future<String?> read(String key) async {
    try {
      final Box<String>? box = await _open();
      if (box == null) return null;
      return box.get(_storageKey(key));
    } catch (_) {
      return null;
    }
  }

  /// Like [read], but an unavailable box **throws** [EncryptedBoxUnavailable]
  /// instead of reading as absent.
  ///
  /// For data that is not a cache: a caller that took "could not open" for
  /// "nothing stored" would write its next update over everything that is
  /// still on disk.
  Future<String?> readChecked(String key) async {
    final Box<String>? box = await _open();
    if (box == null) throw const EncryptedBoxUnavailable();
    try {
      return box.get(_storageKey(key));
    } catch (_) {
      throw const EncryptedBoxUnavailable();
    }
  }

  /// The opened box itself, for a user-data store that needs Hive's batch
  /// operations (see `openEncryptedUserBox`). An unavailable box **throws**
  /// [EncryptedBoxUnavailable], as in [readChecked].
  Future<Box<String>> boxChecked() async {
    final Box<String>? box = await _open();
    if (box == null) throw const EncryptedBoxUnavailable();
    return box;
  }

  Future<void> write(String key, String value) async {
    try {
      final Box<String>? box = await _open();
      if (box == null) return;
      await box.put(_storageKey(key), value);
    } catch (_) {}
  }

  /// Persists [value] and confirms that this exact payload can be read back.
  ///
  /// Security-sensitive callers must not infer success merely from a
  /// non-null read: an older value may still be present after a failed write.
  Future<bool> writeChecked(String key, String value) async {
    try {
      final Box<String>? box = await _open();
      if (box == null) return false;
      final String target = _storageKey(key);
      await box.put(target, value);
      return box.get(target) == value;
    } catch (_) {
      return false;
    }
  }

  /// Writes a related group with one Hive operation.
  ///
  /// Values still pass through the box's [HiveAesCipher]; this only avoids a
  /// separate persistence round trip for every entry in an already prepared
  /// batch. Like [write], cache failures remain best-effort.
  Future<void> writeAll(Map<String, String> entries) async {
    if (entries.isEmpty) return;
    try {
      final Box<String>? box = await _open();
      if (box == null) return;
      final Map<String, String> target = _opaqueKeys
          ? <String, String>{
              for (final MapEntry<String, String> entry in entries.entries)
                _storageKey(entry.key): entry.value,
            }
          : entries;
      await box.putAll(target);
    } catch (_) {}
  }

  Future<void> delete(String key) async {
    try {
      final Box<String>? box = await _open();
      if (box == null) return;
      await box.delete(_storageKey(key));
    } catch (_) {}
  }

  Future<Iterable<String>> keys() async {
    try {
      return (await _open())?.keys.whereType<String>().toList() ??
          const <String>[];
    } catch (_) {
      return const <String>[];
    }
  }

  Future<List<String>> keysChecked() async {
    final Box<String>? box = await _open();
    if (box == null) throw const EncryptedBoxUnavailable();
    try {
      return box.keys.whereType<String>().toList();
    } catch (_) {
      throw const EncryptedBoxUnavailable();
    }
  }

  Future<void> deleteChecked(String key) async {
    final Box<String>? box = await _open();
    if (box == null) throw const EncryptedBoxUnavailable();
    try {
      final String target = _storageKey(key);
      await box.delete(target);
      if (box.containsKey(target)) throw const EncryptedBoxUnavailable();
    } catch (_) {
      throw const EncryptedBoxUnavailable();
    }
  }

  /// Deletes the key and the box and verifies both are gone.
  ///
  /// Waits for an open that is already running. Afterwards the next read or
  /// write opens a fresh, empty box on demand — the behaviour every cache
  /// relies on. See [wipeAndSeal] for a store that must stay closed.
  Future<EncryptedBoxWipeResult> wipeChecked() => _enqueueWipe(seal: false);

  /// [wipeChecked], and keeps the box closed afterwards.
  ///
  /// Until [openChecked] is called again, implicit opens are refused: a read
  /// path that was already running when the wipe began cannot recreate the
  /// key and the box — and then write into them — behind the wipe's back.
  /// Opt-in, because the other stores rely on reopening on demand.
  Future<EncryptedBoxWipeResult> wipeAndSeal() {
    _sealed = true;
    return _enqueueWipe(seal: true);
  }

  Future<EncryptedBoxWipeResult> _enqueueWipe({required bool seal}) {
    _pendingWipes++;
    // Any open arriving after this wipe must queue behind it rather than
    // reusing a pre-wipe open attempt that is still in flight.
    _opening = null;
    _unsealingOpen = null;
    return _exclusive(() async {
      if (seal) _sealed = true;
      try {
        return await _wipeUnguarded();
      } finally {
        _pendingWipes--;
      }
    });
  }

  Future<EncryptedBoxWipeResult> _wipeUnguarded() async {
    // Detach and close the active box before awaiting key deletion so no
    // concurrent caller can touch the doomed handle mid-wipe.
    final Box<String>? openBox = _box;
    _box = null;
    _keyMac = null;
    if (openBox != null && openBox.isOpen) {
      try {
        await openBox.close();
      } catch (_) {}
    }
    try {
      await _initializeHive();
    } catch (_) {}

    bool keyAbsent = false;
    try {
      await _storage.delete(key: keyStorageKey);
      keyAbsent = await _storage.read(key: keyStorageKey) == null;
    } catch (_) {}

    final bool boxAbsent = await _deleteBoxAndConfirm();
    return EncryptedBoxWipeResult(keyAbsent: keyAbsent, boxAbsent: boxAbsent);
  }

  /// Best-effort compatibility API for existing non-mail caches.
  Future<void> wipe() async {
    await wipeChecked();
  }
}
