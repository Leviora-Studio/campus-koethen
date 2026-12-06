// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/features/community/data/encrypted_talk_photo_cache.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// Demo data only: synthetic file names and bytes.

const FlutterSecureStorage _storage = FlutterSecureStorage();

TalkSharedFile _photo(String name, {int size = 4}) => TalkSharedFile(
  name: name,
  path: 'Talk/$name',
  mediaType: 'image/jpeg',
  sizeBytes: size,
);

Uint8List _bytes(int length, [int fill = 7]) =>
    Uint8List.fromList(List<int>.filled(length, fill));

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('talk-photos-test-');
    Hive.init(directory.path);
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  EncryptedTalkPhotoCache cache({int budget = 1024, int maxItem = 512}) =>
      EncryptedTalkPhotoCache(
        storage: _storage,
        hive: Hive,
        initializeHive: () async {},
        budgetBytes: budget,
        maxItemBytes: maxItem,
      );

  test('a kept photo is there again after a restart', () async {
    await cache().write(_photo('demo-a.jpg'), _bytes(64));
    await Hive.close();

    expect(await cache().read(_photo('demo-a.jpg')), _bytes(64));
    expect(await cache().read(_photo('demo-b.jpg')), isNull);
  });

  test('neither the bytes nor the file names are readable on disk', () async {
    await cache().write(
      _photo('demo-geheim.jpg'),
      Uint8List.fromList(utf8.encode('DEMO-KLARTEXT' * 4)),
    );
    await Hive.close();

    final List<int> raw = <int>[
      for (final FileSystemEntity f in directory.listSync())
        if (f is File) ...f.readAsBytesSync(),
    ];
    final String text = latin1.decode(raw);
    expect(raw, isNotEmpty);
    expect(text, isNot(contains('DEMO-KLARTEXT')));
    expect(text, isNot(contains('demo-geheim')));
  });

  test('the photos shown least recently make room first', () async {
    final EncryptedTalkPhotoCache store = cache(budget: 300);
    await store.write(_photo('demo-1.jpg'), _bytes(100, 1));
    await store.write(_photo('demo-2.jpg'), _bytes(100, 2));
    await store.write(_photo('demo-3.jpg'), _bytes(100, 3));
    // Shown again: now the most recent.
    expect(await store.read(_photo('demo-1.jpg')), isNotNull);
    await store.write(_photo('demo-4.jpg'), _bytes(100, 4));

    expect(await store.read(_photo('demo-2.jpg')), isNull);
    expect(await store.read(_photo('demo-1.jpg')), _bytes(100, 1));
    expect(await store.read(_photo('demo-3.jpg')), _bytes(100, 3));
    expect(await store.read(_photo('demo-4.jpg')), _bytes(100, 4));
  });

  test('a photo too large to keep is not kept', () async {
    final EncryptedTalkPhotoCache store = cache(maxItem: 100);
    await store.write(_photo('demo-gross.jpg'), _bytes(101));
    expect(await store.read(_photo('demo-gross.jpg')), isNull);
  });

  test('a changed file under the same path is not mixed up', () async {
    final EncryptedTalkPhotoCache store = cache();
    await store.write(_photo('demo.jpg', size: 4), _bytes(4, 1));
    expect(await store.read(_photo('demo.jpg', size: 5)), isNull);
  });

  test('wipe removes the photos and the key and keeps nothing more', () async {
    final EncryptedTalkPhotoCache store = cache();
    await store.write(_photo('demo-a.jpg'), _bytes(64));

    expect(await store.wipe(), isTrue);
    expect(
      await _storage.read(key: EncryptedTalkPhotoCache.keyStorageKey),
      isNull,
    );
    expect(await Hive.boxExists(EncryptedTalkPhotoCache.boxName), isFalse);

    // A download that finishes after the wipe writes nothing.
    await store.write(_photo('demo-b.jpg'), _bytes(64));
    expect(await Hive.boxExists(EncryptedTalkPhotoCache.boxName), isFalse);
    expect(await cache().read(_photo('demo-a.jpg')), isNull);
  });

  test('a box whose key is gone is discarded, not misread', () async {
    await cache().write(_photo('demo-a.jpg'), _bytes(64));
    await Hive.close();
    await _storage.delete(key: EncryptedTalkPhotoCache.keyStorageKey);

    final EncryptedTalkPhotoCache store = cache();
    expect(await store.read(_photo('demo-a.jpg')), isNull);
    await store.write(_photo('demo-b.jpg'), _bytes(32));
    expect(await store.read(_photo('demo-b.jpg')), _bytes(32));
  });

  test('without secure storage nothing is kept and nothing fails', () async {
    final EncryptedTalkPhotoCache store = EncryptedTalkPhotoCache(
      storage: _storage,
      hive: Hive,
      initializeHive: () async => throw const FileSystemException('demo'),
    );
    await store.write(_photo('demo-a.jpg'), _bytes(8));
    expect(await store.read(_photo('demo-a.jpg')), isNull);
  });
}
