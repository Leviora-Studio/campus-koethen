// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const FlutterSecureStorage _storage = FlutterSecureStorage();

const String _boxName = 'checked-write-test';
const String _keyName = 'checked-write-test-key';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('encrypted-box-test-');
    Hive.init(directory.path);
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  EncryptedBox box({
    FlutterSecureStorage storage = _storage,
    HiveInterface? hive,
    bool discardUnreadable = true,
    bool opaqueKeys = false,
  }) => EncryptedBox(
    boxName: _boxName,
    keyStorageKey: _keyName,
    storage: storage,
    hive: hive ?? Hive,
    initializeHive: () async {},
    discardUnreadable: discardUnreadable,
    opaqueKeys: opaqueKeys,
  );

  test('checked writes replace and confirm the exact payload', () async {
    final EncryptedBox store = box();

    expect(await store.writeChecked('case', 'old-payload'), isTrue);
    expect(await store.writeChecked('case', 'new-payload'), isTrue);
    expect(await store.read('case'), 'new-payload');
  });

  test('checked writes report unavailable secure storage', () async {
    expect(
      await box(storage: const _UnavailableStorage())
          .writeChecked('case', 'payload'),
      isFalse,
    );
  });

  group('parallel first opens (G-02)', () {
    test('two concurrent reads on a fresh box agree on one key', () async {
      // Two providers reading in the same frame: each used to generate its
      // own key. Hive kept the box opened with the first one, the keystore
      // ended up with the second — and the next start truncated the box.
      final _CountingStorage storage = _CountingStorage();
      final EncryptedBox first = box(storage: storage);

      await Future.wait(<Future<String?>>[
        first.read('drafts'),
        first.read('cases'),
      ]);
      expect(await first.writeChecked('cases', 'status-links'), isTrue);
      expect(storage.keyWrites, 1, reason: 'exactly one key may be created');

      // Next app start: same keystore, fresh instance.
      await Hive.close();
      expect(await box(storage: storage).read('cases'), 'status-links');
    });

    test('concurrent checked opens share one attempt', () async {
      final _CountingStorage storage = _CountingStorage();
      final EncryptedBox store = box(storage: storage);

      final List<EncryptedBoxOpenResult> results = await Future.wait(
        <Future<EncryptedBoxOpenResult>>[
          store.openChecked(),
          store.openChecked(),
          store.openChecked(),
        ],
      );

      expect(results.every((EncryptedBoxOpenResult r) => r.isOpen), isTrue);
      expect(storage.keyWrites, 1);
    });
  });

  group('checked reads (E-03)', () {
    test('an absent entry reads as null', () async {
      expect(await box().readChecked('cases'), isNull);
    });

    test('an unavailable keystore is reported, not folded into absent', () {
      expect(
        box(storage: const _UnavailableStorage()).readChecked('cases'),
        throwsA(isA<EncryptedBoxUnavailable>()),
      );
    });

    test('user data is never discarded when its box fails to open', () async {
      // A cache may be thrown away and rebuilt. Status links cannot: they are
      // the only access to a submitted case.
      final _CountingStorage storage = _CountingStorage();
      expect(
        await box(
          storage: storage,
          discardUnreadable: false,
        ).writeChecked('cases', 'status-links'),
        isTrue,
      );
      await Hive.close();

      final EncryptedBox failing = box(
        storage: storage,
        hive: _FailingOpenHive(Hive, failures: 2),
        discardUnreadable: false,
      );
      await expectLater(
        failing.readChecked('cases'),
        throwsA(isA<EncryptedBoxUnavailable>()),
      );
      expect(await Hive.boxExists(_boxName), isTrue);

      expect(
        await box(storage: storage, discardUnreadable: false).read('cases'),
        'status-links',
      );
    });
  });

  group('sealing after a wipe (C-13)', () {
    test(
      'a sealed box is not recreated by an implicit read or write',
      () async {
        final _CountingStorage storage = _CountingStorage();
        final EncryptedBox store = box(storage: storage);
        expect(await store.writeChecked('k', 'v'), isTrue);

        final EncryptedBoxWipeResult wiped = await store.wipeAndSeal();
        expect(wiped.isComplete, isTrue);

        expect(await store.read('k'), isNull);
        await store.write('k', 'late write from a read path');
        expect(await store.writeChecked('k', 'again'), isFalse);
        expect(await Hive.boxExists(_boxName), isFalse);
        expect(storage.values.containsKey(_keyName), isFalse);

        // Only an explicit open lifts the seal.
        expect((await store.openChecked()).isOpen, isTrue);
        expect(await store.writeChecked('k', 'fresh'), isTrue);
        expect(await store.read('k'), 'fresh');
      },
    );

    test('a read racing the wipe leaves nothing behind', () async {
      final _CountingStorage storage = _CountingStorage();
      final EncryptedBox store = box(storage: storage);

      final Future<String?> racing = store.read('k');
      final EncryptedBoxWipeResult wiped = await store.wipeAndSeal();
      await racing;
      await store.write('k', 'v');

      expect(wiped.isComplete, isTrue);
      expect(await Hive.boxExists(_boxName), isFalse);
      expect(storage.values.containsKey(_keyName), isFalse);
    });

    test('a plain wipe still reopens on demand for the other stores', () async {
      final EncryptedBox store = box();
      expect(await store.writeChecked('k', 'v'), isTrue);

      expect((await store.wipeChecked()).isComplete, isTrue);

      expect(await store.read('k'), isNull);
      expect(await store.writeChecked('k', 'again'), isTrue);
    });

    test('read and openChecked wait for an in-flight wipe instead of using the '
        'already-open box fast path', () async {
      final Completer<void> deleteGate = Completer<void>();
      final _GatedDeleteStorage storage = _GatedDeleteStorage(deleteGate);
      final EncryptedBox store = box(storage: storage);
      expect(await store.writeChecked('k', 'secret-before-wipe'), isTrue);

      // Start wiping while the box is already open, pausing inside delete().
      final Future<EncryptedBoxWipeResult> wiping = store.wipeChecked();
      await storage.deleteStarted.future;

      // A concurrent read must NOT read the doomed open box via fast path.
      final Future<String?> concurrentRead = store.read('k');
      deleteGate.complete();

      final EncryptedBoxWipeResult wiped = await wiping;
      expect(wiped.isComplete, isTrue);
      expect(await concurrentRead, isNull);
    });

    test(
      'openChecked queued during wipeAndSeal waits for wipe before unsealing',
      () async {
        final Completer<void> deleteGate = Completer<void>();
        final _GatedDeleteStorage storage = _GatedDeleteStorage(deleteGate);
        final EncryptedBox store = box(storage: storage);
        expect(await store.writeChecked('k', 'secret-before-wipe'), isTrue);

        final Future<EncryptedBoxWipeResult> wiping = store.wipeAndSeal();
        await storage.deleteStarted.future;

        // Concurrent openChecked must wait until the wipe completes, never
        // returning the doomed pre-wipe box immediately.
        final Future<EncryptedBoxOpenResult> reopening = store.openChecked();
        var reopenedEarly = false;
        unawaited(reopening.then((_) => reopenedEarly = true));
        await Future<void>.delayed(Duration.zero);
        expect(reopenedEarly, isFalse);

        deleteGate.complete();
        expect((await wiping).isComplete, isTrue);
        expect((await reopening).isOpen, isTrue);
        expect(await store.read('k'), isNull);
      },
    );

    test('openChecked arriving after a queued wipeAndSeal does not reuse an '
        'in-flight pre-wipe unsealing open', () async {
      final Completer<void> readGate = Completer<void>();
      final _GatedReadStorage storage = _GatedReadStorage(readGate);
      final EncryptedBox store = box(storage: storage);
      expect((await store.wipeAndSeal()).isComplete, isTrue);

      // O1 starts unsealing from sealed state and pauses inside storage.read().
      storage.gateNextRead = true;
      final Future<EncryptedBoxOpenResult> o1 = store.openChecked();
      await storage.readStarted.future;

      // While O1 is in flight, W2 queues wipeAndSeal(), then O3 requests openChecked().
      var w2Done = false;
      final Future<EncryptedBoxWipeResult> w2 = store.wipeAndSeal().then((r) {
        w2Done = true;
        return r;
      });
      var o3Done = false;
      var w2DoneWhenO3Resolved = false;
      final Future<EncryptedBoxOpenResult> o3 = store.openChecked().then((r) {
        o3Done = true;
        w2DoneWhenO3Resolved = w2Done;
        return r;
      });

      readGate.complete();
      await o1;
      final EncryptedBoxWipeResult wipeResult = await w2;
      final EncryptedBoxOpenResult o3Result = await o3;

      expect(wipeResult.isComplete, isTrue);
      expect(o3Done, isTrue);
      expect(
        w2DoneWhenO3Resolved,
        isTrue,
        reason: 'O3 must resolve only after W2 completes, not from O1',
      );
      expect(o3Result.isOpen, isTrue);
      // After O3 resolves, the box must remain unsealed and usable.
      expect(await store.writeChecked('after', 'relogin'), isTrue);
      expect(await store.read('after'), 'relogin');
    });
  });

  group('opaque Hive keys', () {
    test(
      'keeps sensitive logical keys out of the plaintext Hive key frame',
      () async {
        const String token = 'secretRoomToken42';
        final EncryptedBox store = box(opaqueKeys: true);
        expect(await store.writeChecked('chat.v1.$token', 'payload'), isTrue);
        expect(await store.read('chat.v1.$token'), 'payload');

        await Hive.close();
        final List<int> diskBytes = File('${directory.path}/$_boxName.hive')
            .readAsBytesSync();
        expect(
          String.fromCharCodes(diskBytes),
          isNot(contains(token)),
          reason:
              'Hive keys are stored unencrypted; logical keys must be MACed',
        );

        // Reopen with the same key and confirm round-trip and deletion.
        final EncryptedBox reopened = box(opaqueKeys: true);
        expect(await reopened.read('chat.v1.$token'), 'payload');
        await reopened.deleteChecked('chat.v1.$token');
        expect(await reopened.read('chat.v1.$token'), isNull);
      },
    );

    test(
      'migrates legacy plaintext keys into opaque keys on first open',
      () async {
        const String logical = 'sections.99123';
        final EncryptedBox legacy = box(opaqueKeys: false);
        expect(await legacy.writeChecked(logical, 'legacy-value'), isTrue);
        await Hive.close();

        final EncryptedBox upgraded = box(opaqueKeys: true);
        expect(await upgraded.read(logical), 'legacy-value');
        final List<String> rawKeys = await upgraded.keysChecked();
        expect(rawKeys, isNot(contains(logical)));
        expect(rawKeys.every((String k) => k.startsWith('h:')), isTrue);
      },
    );
  });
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
  }) async => throw StateError('secure storage unavailable');
}

/// In-memory keystore with a real asynchronous gap on every call, so
/// concurrent callers genuinely interleave.
class _CountingStorage extends FlutterSecureStorage {
  _CountingStorage();

  final Map<String, String> values = <String, String>{};
  int keyWrites = 0;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await Future<void>.delayed(Duration.zero);
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await Future<void>.delayed(Duration.zero);
    keyWrites++;
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await Future<void>.delayed(Duration.zero);
    values.remove(key);
  }
}

class _GatedDeleteStorage extends _CountingStorage {
  _GatedDeleteStorage(this.deleteGate);

  final Completer<void> deleteGate;
  final Completer<void> deleteStarted = Completer<void>();

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!deleteStarted.isCompleted) deleteStarted.complete();
    await deleteGate.future;
    values.remove(key);
  }
}

class _GatedReadStorage extends _CountingStorage {
  _GatedReadStorage(this.readGate);

  final Completer<void> readGate;
  final Completer<void> readStarted = Completer<void>();
  bool gateNextRead = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (gateNextRead) {
      gateNextRead = false;
      if (!readStarted.isCompleted) readStarted.complete();
      await readGate.future;
    }
    return super.read(key: key);
  }
}

/// Real Hive, except that the first opens throw — the shape of a transient
/// file-system error.
class _FailingOpenHive implements HiveInterface {
  _FailingOpenHive(this._inner, {required int failures}) : _left = failures;

  final HiveInterface _inner;
  int _left;

  @override
  Future<Box<E>> openBox<E>(
    String name, {
    HiveCipher? encryptionCipher,
    KeyComparator? keyComparator,
    CompactionStrategy? compactionStrategy,
    bool crashRecovery = true,
    String? path,
    Uint8List? bytes,
    String? collection,
    List<int>? encryptionKey,
  }) async {
    if (_left > 0) {
      _left--;
      throw const FileSystemException('transient');
    }
    return _inner.openBox<E>(name, encryptionCipher: encryptionCipher);
  }

  @override
  Future<void> deleteBoxFromDisk(String name, {String? path}) =>
      _inner.deleteBoxFromDisk(name, path: path);

  @override
  Future<bool> boxExists(String name, {String? path}) =>
      _inner.boxExists(name, path: path);

  @override
  List<int> generateSecureKey() => _inner.generateSecureKey();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('not used by EncryptedBox');
}
