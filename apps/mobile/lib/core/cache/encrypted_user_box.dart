// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:hive_ce_flutter/hive_flutter.dart';

import 'encrypted_box.dart';

/// The plaintext box a store wrote before it was encrypted.
///
/// Kept only to move away from it; never written to again.
class PlaintextBox {
  const PlaintextBox(this.name);

  final String name;

  /// Every entry, or `null` when there is no such box.
  Future<Map<String, String>?> readAll() async {
    if (!await Hive.boxExists(name)) return null;
    final Box<String> box = await Hive.openBox<String>(name);
    try {
      return <String, String>{
        for (final Object? key in box.keys)
          if (key is String && box.get(key) != null) key: box.get(key)!,
      };
    } finally {
      await box.close();
    }
  }

  /// Deletes the box from disk, so the plaintext is gone rather than emptied.
  Future<void> delete() => Hive.deleteBoxFromDisk(name);
}

/// Marks an encrypted box that took over its plaintext predecessor.
const String _movedFromKey = '_movedFrom';

/// Opens the encrypted box of a user-data store and, once, moves the store's
/// plaintext box into it.
///
/// Tasks and saved events were kept in plaintext boxes, readable from the file
/// system without any key. They now live under a key in the keychain/keystore
/// like every other personal store ([EncryptedBox]).
///
/// The move copies every entry, marks the encrypted box and only then deletes
/// the plaintext box. A deletion that fails is retried on the next open, but
/// the copy is not: it would bring back what the user changed in between. An
/// unavailable keystore throws [EncryptedBoxUnavailable] and leaves the
/// plaintext box where it is.
///
/// The key is bound to this device: a backup restored onto another phone
/// brings the box but not its key, so these lists start empty there, as the
/// accounts do (see `appSecureStorage`).
Future<Box<String>> openEncryptedUserBox(
  EncryptedBox encrypted, {
  required PlaintextBox legacy,
}) async {
  final Box<String> box = await encrypted.boxChecked();
  if (box.get(_movedFromKey) != legacy.name) {
    final Map<String, String>? entries = await legacy.readAll();
    if (entries == null) return box;
    await box.putAll(<String, String>{...entries, _movedFromKey: legacy.name});
  }
  try {
    await legacy.delete();
  } catch (_) {
    // Retried on the next open; the marker keeps the copy from repeating.
  }
  return box;
}
