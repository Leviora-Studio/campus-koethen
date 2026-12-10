// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Where drafts, cases and a student card actually end up on disk.
library;

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/features/requests/application/requests_providers.dart';
import 'package:campus_koethen/features/requests/data/encrypted_attachment_store.dart';
import 'package:campus_koethen/features/requests/data/encrypted_request_store.dart';
import 'package:campus_koethen/features/requests/domain/request_drafts.dart';
import 'package:campus_koethen/features/requests/domain/submitted_case.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../../support/fake_gremio.dart';

final DateTime _now = DateTime(2026, 8, 6, 12);

/// An [EncryptedBox] stand-in that records what it was given.
///
/// The real box needs a keychain and a file system; what these tests are about
/// is the *protocol* around it — read back before reporting success, migrate
/// before clearing, never write plaintext anywhere else.
class RecordingBox implements EncryptedBox {
  RecordingBox({this.failWrites = false, this.failOnWriteNumber});

  final Map<String, String> entries = <String, String>{};
  bool failWrites;
  final int? failOnWriteNumber;
  int _writes = 0;

  /// Simulates a box that cannot be opened (keystore locked, I/O error):
  /// plain reads fold that into "absent", checked reads report it.
  bool unavailable = false;

  @override
  String get boxName => 'recording';

  @override
  String get keyStorageKey => 'recording-key';

  @override
  bool get discardUnreadable => false;

  @override
  Future<String?> read(String key) async => unavailable ? null : entries[key];

  @override
  Future<String?> readChecked(String key) async {
    if (unavailable) throw const EncryptedBoxUnavailable();
    return entries[key];
  }

  @override
  Future<List<String>> keysChecked() async {
    if (unavailable) throw const EncryptedBoxUnavailable();
    return entries.keys.toList();
  }

  /// The protocol under test never opens the Hive box itself.
  @override
  Future<Never> boxChecked() async =>
      throw UnsupportedError('RecordingBox has no Hive box');

  @override
  Future<void> deleteChecked(String key) async {
    if (unavailable) throw const EncryptedBoxUnavailable();
    entries.remove(key);
  }

  @override
  Future<EncryptedBoxWipeResult> wipeAndSeal() => wipeChecked();

  @override
  Future<void> write(String key, String value) async {
    _writes++;
    if (failWrites || _writes == failOnWriteNumber) {
      return; // silently drops, exactly like a full disk
    }
    entries[key] = value;
  }

  @override
  Future<bool> writeChecked(String key, String value) async {
    await write(key, value);
    return entries[key] == value;
  }

  @override
  Future<void> writeAll(Map<String, String> values) async {
    if (failWrites) return;
    entries.addAll(values);
  }

  @override
  Future<void> delete(String key) async => entries.remove(key);

  @override
  Future<Iterable<String>> keys() async => entries.keys;

  @override
  Future<void> wipe() async => entries.clear();

  @override
  Future<EncryptedBoxOpenResult> openChecked() async =>
      const EncryptedBoxOpenResult.opened();

  @override
  Future<EncryptedBoxWipeResult> wipeChecked() async {
    entries.clear();
    return const EncryptedBoxWipeResult(keyAbsent: true, boxAbsent: true);
  }
}

/// A legacy box whose contents the test controls.
class FakeLegacyBox implements LegacyDraftBox {
  FakeLegacyBox(this.contents, {this.failClear = false});

  String? contents;
  bool failClear;
  bool cleared = false;

  @override
  Future<String?> read() async => contents;

  @override
  Future<bool> clear() async {
    if (failClear) return false;
    cleared = true;
    contents = null;
    return true;
  }
}

FeedbackDraft _draft(String id) => FeedbackDraft(
  id: id,
  createdAt: _now,
  updatedAt: _now,
  idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
  areaId: 1,
  feedback: 'Ein Hinweis.',
);

SubmittedCase _case(String id) => SubmittedCase(
  id: id,
  kind: RequestKind.feedback,
  submittedAt: _now,
  statusUrl: kFakeStatusUrl,
  receiptPdfUrl: kFakeReceiptUrl,
);

void main() {
  group('the encrypted request store', () {
    test('keeps drafts and cases in the encrypted box only', () async {
      final RecordingBox box = RecordingBox();
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: FakeLegacyBox(null),
      );

      await store.writeDrafts(<RequestDraft>[_draft('d1')]);
      await store.writeCases(<SubmittedCase>[_case('c1')]);

      expect(await store.readDrafts(), hasLength(1));
      expect((await store.readCases()).single.statusUrl, kFakeStatusUrl);
      // Nothing lands anywhere else — these two keys are the whole footprint.
      expect(box.entries.keys.toSet(), <String>{'drafts', 'cases'});
    });

    test('after the wipe it stays closed: a status write-back still on its '
        'way keeps no link', () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'requests-store-test-',
      );
      Hive.init(directory.path);
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      EncryptedBox box() => EncryptedBox(
        boxName: 'campus_requests_secure_v1',
        keyStorageKey: 'campus_requests_secure_key_v1',
        storage: const FlutterSecureStorage(),
        hive: Hive,
        initializeHive: () async {},
        discardUnreadable: false,
      );
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box(),
        legacy: FakeLegacyBox(null),
      );
      await store.writeCases(<SubmittedCase>[_case('c1')]);

      expect(await store.wipeEverything(), isTrue);
      // A refresh read the list before the wipe and writes it back now.
      await expectLater(
        store.writeCases(<SubmittedCase>[_case('c1')]),
        throwsA(isA<RequestStoreUnavailable>()),
      );

      final EncryptedRequestStore next = EncryptedRequestStore(
        box: box(),
        legacy: FakeLegacyBox(null),
      );
      expect(await next.readCases(), isEmpty);
    });

    test('reports a failed write instead of swallowing it', () async {
      // The caller is about to delete a draft; a silent failure would lose the
      // only link back to a case that already exists.
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: RecordingBox(failWrites: true),
        legacy: FakeLegacyBox(null),
      );

      expect(
        () => store.writeCases(<SubmittedCase>[_case('c1')]),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      expect(
        () => store.writeDrafts(<RequestDraft>[_draft('d1')]),
        throwsA(isA<RequestStoreUnavailable>()),
      );
    });

    test(
      'rejects a failed write when an older value is still present',
      () async {
        final RecordingBox box = RecordingBox();
        box.entries['cases'] = jsonEncode(<Map<String, dynamic>>[
          _case('old-case').toJson(),
        ]);
        box.failWrites = true;
        final EncryptedRequestStore store = EncryptedRequestStore(
          box: box,
          legacy: FakeLegacyBox(null),
        );

        expect(
          () => store.writeCases(<SubmittedCase>[_case('new-case')]),
          throwsA(isA<RequestStoreUnavailable>()),
        );
        expect(
          (jsonDecode(box.entries['cases']!) as List<Object?>).single,
          containsPair('id', 'old-case'),
        );
      },
    );

    // E-03: "could not read" used to come back as "nothing stored", and the
    // next write replaced every status link on the device with a list of one.
    test('reports an unreadable box instead of an empty list', () async {
      final RecordingBox box = RecordingBox();
      box.entries['cases'] = jsonEncode(<Map<String, dynamic>>[
        _case('old-case').toJson(),
      ]);
      box.unavailable = true;
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: FakeLegacyBox(null),
      );

      await expectLater(
        store.readCases(),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      await expectLater(
        store.readDrafts(),
        throwsA(isA<RequestStoreUnavailable>()),
      );
    });

    test('never writes over a stored list it cannot decode', () async {
      final RecordingBox box = RecordingBox();
      box.entries['cases'] = 'not json at all';
      box.entries['drafts'] = '{"not":"a list"}';
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: FakeLegacyBox(null),
      );

      await expectLater(
        store.readCases(),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      await expectLater(
        store.writeCases(<SubmittedCase>[_case('new-case')]),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      await expectLater(
        store.writeDrafts(<RequestDraft>[_draft('d1')]),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      // The raw bytes are left exactly as they were, for a later build or a
      // deliberate wipe to deal with.
      expect(box.entries['cases'], 'not json at all');
      expect(box.entries['drafts'], '{"not":"a list"}');
    });

    test('refuses to write while the box cannot be read', () async {
      final RecordingBox box = RecordingBox();
      box.entries['cases'] = jsonEncode(<Map<String, dynamic>>[
        _case('old-case').toJson(),
      ]);
      box.unavailable = true;
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: FakeLegacyBox(null),
      );

      await expectLater(
        store.writeCases(<SubmittedCase>[_case('new-case')]),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      box.unavailable = false;
      expect((await store.readCases()).single.id, 'old-case');
    });

    test('carries entries it cannot parse through every write', () async {
      // An entry this build does not understand — a kind from a newer
      // version, say — still holds a status link. Dropping it on the next
      // write would lose that case for good.
      final Map<String, dynamic> unknown = <String, dynamic>{
        ..._case('future-case').toJson(),
        'kind': 'kind-from-a-newer-build',
      };
      final RecordingBox box = RecordingBox();
      box.entries['cases'] = jsonEncode(<Object?>[
        _case('old-case').toJson(),
        unknown,
      ]);
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: FakeLegacyBox(null),
      );

      final List<SubmittedCase> visible = await store.readCases();
      expect(visible.map((SubmittedCase c) => c.id), <String>['old-case']);
      await store.writeCases(<SubmittedCase>[...visible, _case('new-case')]);

      final List<Object?> raw = jsonDecode(box.entries['cases']!) as List;
      expect(raw, hasLength(3));
      expect(raw, contains(equals(unknown)));
    });

    test('a draft it cannot parse survives a write as well', () async {
      final Map<String, dynamic> unknown = <String, dynamic>{
        'id': 'draft-future',
        'kind': 'kind-from-a-newer-build',
      };
      final RecordingBox box = RecordingBox();
      box.entries['drafts'] = jsonEncode(<Object?>[unknown]);
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: FakeLegacyBox(null),
      );

      expect(await store.readDrafts(), isEmpty);
      await store.writeDrafts(<RequestDraft>[_draft('d1')]);

      final List<Object?> raw = jsonDecode(box.entries['drafts']!) as List;
      expect(raw, hasLength(2));
      expect(raw, contains(equals(unknown)));
    });
  });

  group('migrating away from the plaintext box', () {
    test('moves old drafts across and only then clears the old box', () async {
      final RecordingBox box = RecordingBox();
      final FakeLegacyBox legacy = FakeLegacyBox(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'old-1',
            'kind': 'feedback',
            'idempotencyKey': '550e8400-e29b-41d4-a716-446655440000',
            'description': 'Alter Text',
          },
        ]),
      );
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: legacy,
      );

      final List<RequestDraft> drafts = await store.readDrafts();

      expect(drafts, hasLength(1));
      expect((drafts.single as FeedbackDraft).feedback, 'Alter Text');
      expect(legacy.cleared, isTrue, reason: 'the plaintext copy must go');
      expect(box.entries.containsKey('drafts'), isTrue);
    });

    test('leaves the old box alone when the encrypted write fails', () async {
      // A duplicate is recoverable; a lost draft is not.
      final FakeLegacyBox legacy = FakeLegacyBox(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'old-1',
            'kind': 'feedback',
            'idempotencyKey': '550e8400-e29b-41d4-a716-446655440000',
            'description': 'Alter Text',
          },
        ]),
      );
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: RecordingBox(failWrites: true),
        legacy: legacy,
      );

      await store.readDrafts();

      expect(legacy.cleared, isFalse);
    });

    test('does not duplicate a draft that was already migrated', () async {
      final RecordingBox box = RecordingBox();
      box.entries['drafts'] = jsonEncode(<Map<String, dynamic>>[
        _draft('old-1').toJson(),
      ]);
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: box,
        legacy: FakeLegacyBox(
          jsonEncode(<Map<String, dynamic>>[_draft('old-1').toJson()]),
        ),
      );

      expect(await store.readDrafts(), hasLength(1));
    });
  });

  // The app no longer stores or reads such files (AGENTS.md §2: a new finance
  // application is filed in the browser). What an earlier version left in the
  // box has to stay removable, in both layouts it wrote: one entry per file,
  // or a metadata entry plus numbered chunks.
  group('the encrypted attachment store', () {
    const RequestAttachment card = RequestAttachment(
      fileName: 'ausweis.pdf',
      path: 'attachment:aaaa',
      sizeBytes: 3,
    );
    const RequestAttachment annex = RequestAttachment(
      fileName: 'anlage.pdf',
      path: 'attachment:bbbb',
    );

    RecordingBox boxOfAnEarlierVersion() =>
        RecordingBox()
          ..entries.addAll(<String, String>{
            // Chunked: metadata under the identifier, the bytes beside it.
            'attachment:aaaa': '{"version":2,"size":3,"chunks":2}',
            'attachment:aaaa.chunk.0': base64Encode(<int>[1, 2]),
            'attachment:aaaa.chunk.1': base64Encode(<int>[3]),
            // The oldest layout: the whole file in one entry.
            'attachment:bbbb': base64Encode(<int>[4, 5, 6]),
            // Another draft's file whose identifier merely starts the same way.
            'attachment:aaaab': '{"version":2,"size":1,"chunks":1}',
            'attachment:aaaab.chunk.0': base64Encode(<int>[7]),
          });

    test('deleting a file removes its entry and every chunk of it', () async {
      final RecordingBox box = boxOfAnEarlierVersion();

      await EncryptedAttachmentStore(box: box).delete(card);

      expect(box.entries.keys, <String>[
        'attachment:bbbb',
        'attachment:aaaab',
        'attachment:aaaab.chunk.0',
      ]);
    });

    test('deleting a file stored as one entry removes it', () async {
      final RecordingBox box = boxOfAnEarlierVersion();

      await EncryptedAttachmentStore(box: box).delete(annex);

      expect(box.entries.containsKey('attachment:bbbb'), isFalse);
      expect(box.entries, hasLength(5));
    });

    test('deleting the files of a draft leaves other files alone', () async {
      final RecordingBox box = boxOfAnEarlierVersion();

      await EncryptedAttachmentStore(box: box)
          .deleteAll(<RequestAttachment>[card, annex]);

      expect(box.entries.keys, <String>[
        'attachment:aaaab',
        'attachment:aaaab.chunk.0',
      ]);
    });

    test('a file that is already gone is not an error', () async {
      final RecordingBox box = boxOfAnEarlierVersion();

      await EncryptedAttachmentStore(box: box).delete(
        const RequestAttachment(fileName: 'x.pdf', path: 'attachment:gone'),
      );

      expect(box.entries, hasLength(6));
    });

    test('its own box is never recreated empty when unreadable', () {
      // The attachments include the copy of the student card. A box its valid
      // key cannot open stays on disk for a retry or the deliberate wipe.
      expect(EncryptedAttachmentStore.defaultBox().discardUnreadable, isFalse);
    });

    test('an attachment never names its own path in a log line', () {
      expect(card.toString(), contains('ausweis.pdf'));
      expect(card.toString(), isNot(contains(card.path)));
    });

    test('the wipe removes box and key, and a late delete brings neither '
        'back', () async {
      final Directory directory = await Directory.systemTemp.createTemp(
        'attachment-store-test-',
      );
      Hive.init(directory.path);
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      final EncryptedBox box = EncryptedBox(
        boxName: 'campus_request_files_v1',
        keyStorageKey: 'campus_request_files_key_v1',
        storage: const FlutterSecureStorage(),
        hive: Hive,
        initializeHive: () async {},
        discardUnreadable: false,
      );
      // What an earlier version stored: the copy of a student card.
      expect(await box.writeChecked(card.path, base64Encode(<int>[1])), isTrue);
      expect(await const FlutterSecureStorage().readAll(), isNotEmpty);
      final EncryptedAttachmentStore store = EncryptedAttachmentStore(box: box);

      expect(await store.wipeEverything(), isTrue);
      // A draft deleted in the same moment still asks for its files.
      await store.delete(card);

      expect(
        await const FlutterSecureStorage().readAll(),
        isEmpty,
        reason: 'no key was created again for the wiped box',
      );
      expect(await Hive.boxExists('campus_request_files_v1'), isFalse);
    });

    test('deleting an attachment throws when the box is unavailable', () async {
      final RecordingBox box = boxOfAnEarlierVersion()..unavailable = true;

      await expectLater(
        EncryptedAttachmentStore(box: box).delete(card),
        throwsA(isA<EncryptedBoxUnavailable>()),
      );
    });
  });

  test(
    'wipeEverything reports false when the legacy box cannot be cleared',
    () async {
      final EncryptedRequestStore store = EncryptedRequestStore(
        box: RecordingBox(),
        legacy: FakeLegacyBox('[]', failClear: true),
      );

      expect(await store.wipeEverything(), isFalse);
    },
  );

  test('every wipe generation gets a store of its own', () {
    // The wiped store stays sealed; the app must not keep using it.
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    final Object first = container.read(requestStoreProvider);

    container.read(requestsDataGenerationProvider.notifier).advance();

    expect(container.read(requestStoreProvider), isNot(same(first)));
  });

  test('every wipe generation gets an attachment store of its own', () {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    final Object first = container.read(attachmentStoreProvider);

    container.read(requestsDataGenerationProvider.notifier).advance();

    expect(container.read(attachmentStoreProvider), isNot(same(first)));
  });

  test('a stored case never names its links in a log line', () {
    expect(_case('c1').toString(), isNot(contains('testtoken')));
  });
}
