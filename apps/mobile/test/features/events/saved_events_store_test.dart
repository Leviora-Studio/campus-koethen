// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/features/events/data/saved_events_store.dart';
import 'package:campus_koethen/features/events/domain/saved_event_snapshot.dart';
import 'package:campus_koethen/features/events/domain/unified_event.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

SavedEventSnapshot _snapshot(String eventRef, DateTime savedAt) =>
    SavedEventSnapshot(
      eventRef: eventRef,
      kind: UnifiedEventKind.postEvent,
      title: eventRef,
      start: DateTime.utc(2026, 8, 10),
      savedAt: savedAt,
    );

void main() {
  late Directory directory;
  late Box<String> box;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('saved-events-test-');
    Hive.init(directory.path);
    box = await Hive.openBox<String>('saved-events');
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test(
    'keeps the saved events encrypted and moves the plaintext box',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      const String ref = 'post:demo-geheimes-treffen';
      final Box<String> plaintext = await Hive.openBox<String>(
        HiveSavedEventsStore.legacyBoxName,
      );
      // The format of the last plaintext version: one key per reference.
      await plaintext.putAll(<String, String>{
        'event.$ref': jsonEncode(
          _snapshot(ref, DateTime.utc(2026, 8, 1)).toJson(),
        ),
        '_schema': '2',
      });
      await plaintext.close();

      final HiveSavedEventsStore store = HiveSavedEventsStore(
        initializeHive: () async {},
      );

      expect((await store.readAll()).single.eventRef, ref);
      expect(await Hive.boxExists(HiveSavedEventsStore.legacyBoxName), isFalse);
      // Hive encrypts values, not keys: the reference must not stay in a key,
      // nor in the file's log of earlier keys.
      final String onDisk = latin1.decode(
        File('${directory.path}/${HiveSavedEventsStore.boxName}.hive')
            .readAsBytesSync(),
      );
      expect(onDisk, isNot(contains(ref)));
    },
  );

  // Hive encrypts the values only. A key `event.post:<slug>` showed which
  // events someone saved to anyone reading the file.
  test('keeps event references out of the keys', () async {
    final HiveSavedEventsStore store = HiveSavedEventsStore(box: box);

    await store.writeAll(<SavedEventSnapshot>[
      _snapshot('post:a', DateTime.utc(2026, 8, 1)),
      _snapshot('post:b', DateTime.utc(2026, 8, 2)),
    ]);
    await store.delete('post:a');

    expect(
      box.keys.map((dynamic key) => '$key'),
      everyElement(isNot(contains('post:'))),
    );
    expect(
      (await HiveSavedEventsStore(
        box: box,
      ).readAll()).map((SavedEventSnapshot item) => item.eventRef),
      <String>['post:b'],
    );
  });

  test('moves the per-reference keys of the earlier version', () async {
    await box.putAll(<String, String>{
      'event.post:a': jsonEncode(
        _snapshot('post:a', DateTime.utc(2026, 8, 1)).toJson(),
      ),
      '_schema': '2',
    });

    final HiveSavedEventsStore store = HiveSavedEventsStore(box: box);

    expect(
      (await store.readAll()).map((SavedEventSnapshot item) => item.eventRef),
      <String>['post:a'],
    );
    expect(
      box.keys.map((dynamic key) => '$key'),
      everyElement(isNot(contains('post:'))),
    );
    await store.delete('post:a');
    expect(await store.readAll(), isEmpty);
  });

  test('migrates the legacy list once without losing a snapshot', () async {
    final List<SavedEventSnapshot> legacy = <SavedEventSnapshot>[
      _snapshot('post:a', DateTime.utc(2026, 8, 1)),
      _snapshot('post:b', DateTime.utc(2026, 8, 2)),
    ];
    await box.put(
      'items',
      jsonEncode(
        legacy.map((SavedEventSnapshot item) => item.toJson()).toList(),
      ),
    );
    final HiveSavedEventsStore store = HiveSavedEventsStore(box: box);

    expect(
      (await store.readAll()).map((SavedEventSnapshot item) => item.eventRef),
      <String>['post:a', 'post:b'],
    );
    expect(box.get('items'), isNull);
    expect(
      box.keys.where((dynamic key) => '$key'.startsWith('event.')),
      hasLength(2),
    );

    final HiveSavedEventsStore reopened = HiveSavedEventsStore(box: box);
    expect(
      (await reopened.readAll()).map(
        (SavedEventSnapshot item) => item.eventRef,
      ),
      <String>['post:a', 'post:b'],
    );
  });

  test('updating one snapshot leaves the other ID entry intact', () async {
    final HiveSavedEventsStore store = HiveSavedEventsStore(box: box);
    final SavedEventSnapshot first = _snapshot(
      'post:a',
      DateTime.utc(2026, 8, 1),
    );
    final SavedEventSnapshot second = _snapshot(
      'post:b',
      DateTime.utc(2026, 8, 2),
    );
    await store.writeAll(<SavedEventSnapshot>[first, second]);
    // The keys are opaque, so the entry is found by its content.
    final String untouched = box.values.singleWhere(
      (String value) => value.contains('post:b'),
    );

    await store.upsert(first.copyWith(isOrphaned: true));

    expect(box.values, contains(untouched));
    expect((await store.readAll()).first.isOrphaned, isTrue);
  });

  test('a corrupt entry is a typed read error, not an empty list', () async {
    final HiveSavedEventsStore store = HiveSavedEventsStore(box: box);
    await store.readAll();
    await box.put('event.broken', '{not-json');

    await expectLater(
      store.readAll(),
      throwsA(
        isA<SavedEventsStoreFailure>().having(
          (SavedEventsStoreFailure failure) => failure.operation,
          'operation',
          SavedEventsStoreOperation.read,
        ),
      ),
    );
  });
}
