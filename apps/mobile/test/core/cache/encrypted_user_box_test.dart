// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/core/cache/encrypted_user_box.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// Demo data only.

const String _legacyName = 'demo-plaintext-v1';
const String _encryptedName = 'demo-encrypted-v2';
const String _secretTitle = 'Demo: Arzttermin vorbereiten';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('encrypted-user-box-');
    Hive.init(directory.path);
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  EncryptedBox encrypted({FlutterSecureStorage? storage}) => EncryptedBox(
    boxName: _encryptedName,
    keyStorageKey: 'demo-encrypted-key',
    storage: storage ?? const FlutterSecureStorage(),
    initializeHive: () async {},
    discardUnreadable: false,
  );

  Future<void> writeLegacy(Map<String, String> entries) async {
    final Box<String> legacy = await Hive.openBox<String>(_legacyName);
    await legacy.putAll(entries);
    await legacy.close();
  }

  bool fileContains(String boxName, String text) {
    final File file = File('${directory.path}/$boxName.hive');
    if (!file.existsSync()) return false;
    final String bytes = latin1.decode(file.readAsBytesSync());
    return bytes.contains(text);
  }

  // Tasks and saved events were the last user-authored data kept in a
  // plaintext box: readable from the file system without any key.
  test(
    'moves the plaintext box into the encrypted one and deletes it',
    () async {
      await writeLegacy(<String, String>{
        'todo.a': jsonEncode(<String, String>{'title': _secretTitle}),
        '_schema': '2',
      });
      expect(fileContains(_legacyName, _secretTitle), isTrue);

      final Box<String> box = await openEncryptedUserBox(
        encrypted(),
        legacy: const PlaintextBox(_legacyName),
      );

      expect(box.get('todo.a'), contains(_secretTitle));
      expect(box.get('_schema'), '2');
      expect(await Hive.boxExists(_legacyName), isFalse);
      await box.compact();
      expect(fileContains(_encryptedName, _secretTitle), isFalse);
    },
  );

  // The copy and the deletion are two steps. Copying again after a failed
  // deletion would bring back what the user changed in between.
  test(
    'a copy that could not delete the plaintext box is not repeated',
    () async {
      await writeLegacy(<String, String>{
        'todo.a': 'first',
        'todo.b': 'second',
      });
      final EncryptedBox store = encrypted();

      final Box<String> box = await openEncryptedUserBox(
        store,
        legacy: const _UndeletablePlaintextBox(_legacyName),
      );
      expect(await Hive.boxExists(_legacyName), isTrue);
      await box.delete('todo.b');
      await box.put('todo.a', 'changed');

      final Box<String> again = await openEncryptedUserBox(
        store,
        legacy: const PlaintextBox(_legacyName),
      );
      expect(again.get('todo.a'), 'changed');
      expect(again.get('todo.b'), isNull);
      expect(await Hive.boxExists(_legacyName), isFalse);
    },
  );

  test('without a plaintext box it opens the encrypted one as it is', () async {
    final Box<String> box = await openEncryptedUserBox(
      encrypted(),
      legacy: const PlaintextBox(_legacyName),
    );

    expect(box.keys, isEmpty);
    expect(await Hive.boxExists(_legacyName), isFalse);
  });

  test(
    'an unavailable keystore leaves the plaintext box where it is',
    () async {
      await writeLegacy(<String, String>{'todo.a': 'first'});

      await expectLater(
        openEncryptedUserBox(
          encrypted(storage: const _UnavailableStorage()),
          legacy: const PlaintextBox(_legacyName),
        ),
        throwsA(isA<EncryptedBoxUnavailable>()),
      );
      expect(await Hive.boxExists(_legacyName), isTrue);
    },
  );

  test('PlaintextBox.readAll closes the legacy box after reading', () async {
    await writeLegacy(<String, String>{'todo.a': 'first'});

    final Map<String, String>? entries = await const PlaintextBox(_legacyName)
        .readAll();

    expect(entries, <String, String>{'todo.a': 'first'});
    expect(Hive.isBoxOpen(_legacyName), isFalse);
  });
}

/// A plaintext box whose deletion fails, as a busy file system may.
class _UndeletablePlaintextBox extends PlaintextBox {
  const _UndeletablePlaintextBox(super.name);

  @override
  Future<void> delete() async {
    throw const FileSystemException('demo: busy');
  }
}

class _UnavailableStorage extends FlutterSecureStorage {
  const _UnavailableStorage();

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw StateError('demo: keystore unavailable');
}
