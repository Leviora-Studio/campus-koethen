// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/documents/app_document.dart';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/features/moodle/data/encrypted_moodle_cache.dart';
import 'package:campus_koethen/features/moodle/data/moodle_repository_impl.dart';
import 'package:campus_koethen/features/moodle/data/secure_moodle_token_store.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_account.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_course.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_content.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_forum.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_failure.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_moodle.dart';

const MoodleToken _token = MoodleToken(
  value: 'new-token',
  userId: 7,
  username: 'student',
  siteName: 'Moodle',
);

void main() {
  test(
    'image cache never overwrites an unavailable or corrupt cache',
    () async {
      final box = _MemoryBox();
      final cache = EncryptedMoodleCache(box);
      const file = MoodleFile(
        fileName: 'a.png',
        fileUrl: 'https://moodle.hs-anhalt.de/a.png',
      );
      final image = MoodleCachedImage(
        document: AppDocument(
          filename: 'a.png',
          mediaType: 'image/png',
          bytes: Uint8List.fromList([1]),
        ),
        fetchedAt: DateTime.utc(2026),
      );
      box.values['embeddedImages'] = '{broken';
      await expectLater(
        cache.writeEmbeddedImage(file, image),
        throwsA(isA<MoodleFailure>()),
      );
      expect(box.values['embeddedImages'], '{broken');
      box.failCheckedRead = true;
      await expectLater(
        cache.writeEmbeddedImage(file, image),
        throwsA(isA<MoodleFailure>()),
      );
      expect(box.values['embeddedImages'], '{broken');
    },
  );
  test(
    'cache serializes concurrent image writes and forum posts through its encrypted box',
    () async {
      final box = _MemoryBox();
      final cache = EncryptedMoodleCache(box);
      const first = MoodleFile(
        fileName: 'a.png',
        fileUrl:
            'https://moodle.hs-anhalt.de/webservice/pluginfile.php/1/mod_page/content/1/a.png',
      );
      const second = MoodleFile(
        fileName: 'b.png',
        fileUrl:
            'https://moodle.hs-anhalt.de/webservice/pluginfile.php/1/mod_page/content/1/b.png',
      );
      MoodleCachedImage image(String name) => MoodleCachedImage(
        document: AppDocument(
          filename: name,
          mediaType: 'image/png',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        fetchedAt: DateTime.utc(2026),
      );
      await Future.wait([
        cache.writeEmbeddedImage(first, image('a.png')),
        cache.writeEmbeddedImage(second, image('b.png')),
      ]);
      expect((await cache.readEmbeddedImage(first))?.document.bytes, [1, 2, 3]);
      expect((await cache.readEmbeddedImage(second))?.document.bytes, [
        1,
        2,
        3,
      ]);
      final posts = MoodleForumSnapshot(
        fetchedAt: DateTime.utc(2026),
        items: [
          const MoodleForumPost(
            id: 1,
            subject: 'Demo',
            html: 'Demo',
            author: null,
            created: null,
          ),
        ],
      );
      await cache.writeForumPosts(2, 3, 4, posts);
      expect(
        (await cache.readForumPosts(2, 3, 4))?.items.single.subject,
        'Demo',
      );
    },
  );
  group('downloaded file storage', () {
    String url(String name) =>
        'https://moodle.hs-anhalt.de/webservice/pluginfile.php/1/mod_page/content/1/$name';
    MoodleFile fileOf(String name) =>
        MoodleFile(fileName: name, fileUrl: url(name));
    MoodleCachedImage imageOf(String name, int size) => MoodleCachedImage(
      document: AppDocument(
        filename: name,
        mediaType: 'image/png',
        bytes: Uint8List(size)..fillRange(0, size, 7),
      ),
      fetchedAt: DateTime.utc(2026),
    );

    test(
      'keeps one box entry per file instead of one shared document',
      () async {
        final box = _MemoryBox();
        final cache = EncryptedMoodleCache(box);
        await cache.writeEmbeddedImage(fileOf('a.png'), imageOf('a.png', 10));
        await cache.writeEmbeddedImage(fileOf('b.png'), imageOf('b.png', 10));

        expect(
          box.values.keys.where((k) => k.startsWith('blob.img.')).length,
          3,
        );
        expect(box.values.containsKey('embeddedImages'), isFalse);
        expect(
          (await cache.readEmbeddedImage(fileOf('b.png')))?.document.bytes,
          hasLength(10),
        );
        expect(await cache.readEmbeddedImage(fileOf('missing.png')), isNull);
      },
    );

    test('images and attachments do not see each other', () async {
      final cache = EncryptedMoodleCache(_MemoryBox());
      await cache.writeEmbeddedImage(fileOf('a.png'), imageOf('a.png', 4));

      expect(await cache.readForumAttachment(fileOf('a.png')), isNull);
    });

    test('a large file survives the isolate round trip', () async {
      final cache = EncryptedMoodleCache(_MemoryBox());
      await cache.writeForumAttachment(
        fileOf('big.png'),
        imageOf('big.png', 600 * 1024),
      );

      final read = await cache.readForumAttachment(fileOf('big.png'));

      expect(read!.document.bytes, hasLength(600 * 1024));
      expect(read.document.bytes.first, 7);
      expect(read.fetchedAt.toUtc(), DateTime.utc(2026));
    });

    test(
      'evicts the least recently used file when the budget is exceeded',
      () async {
        final cache = EncryptedMoodleCache(_MemoryBox(), 3000);
        await cache.writeEmbeddedImage(fileOf('a.png'), imageOf('a.png', 900));
        await cache.writeEmbeddedImage(fileOf('b.png'), imageOf('b.png', 900));
        expect(await cache.readEmbeddedImage(fileOf('a.png')), isNotNull);

        await cache.writeEmbeddedImage(fileOf('c.png'), imageOf('c.png', 900));

        expect(await cache.readEmbeddedImage(fileOf('a.png')), isNotNull);
        expect(await cache.readEmbeddedImage(fileOf('b.png')), isNull);
        expect(await cache.readEmbeddedImage(fileOf('c.png')), isNotNull);
      },
    );

    test(
      'carries an old single-document store over before it is dropped',
      () async {
        final box = _MemoryBox();
        box.values['forumAttachments'] =
            '{"${url('old.pdf')}":{"bytes":"AQID","mediaType":"application/pdf","fetchedAt":1000}}';
        final cache = EncryptedMoodleCache(box);

        final read = await cache.readForumAttachment(fileOf('old.pdf'));

        expect(read!.document.bytes, [1, 2, 3]);
        expect(read.document.mediaType, 'application/pdf');
        expect(box.values.containsKey('forumAttachments'), isFalse);
      },
    );

    test('an entry whose stored URL differs reads as a miss', () async {
      final box = _MemoryBox();
      final cache = EncryptedMoodleCache(box);
      await cache.writeEmbeddedImage(fileOf('a.png'), imageOf('a.png', 4));
      final key = box.values.keys.firstWhere(
        (k) => k.startsWith('blob.img.') && !k.endsWith('index'),
      );
      box.values[key] = box.values[key]!.replaceFirst('a.png', 'z.png');

      expect(await cache.readEmbeddedImage(fileOf('a.png')), isNull);
    });
  });
  test('token write rejects a silently retained older token', () async {
    final _ControlledStorage storage = _ControlledStorage(
      values: <String, String>{
        'moodle.token': 'old-token',
        'moodle.userid': '7',
      },
      droppedWrites: <String>{'moodle.token'},
    );

    await expectLater(
      SecureMoodleTokenStore(storage).write(_token),
      throwsA(const MoodleFailure(MoodleFailureKind.secureStorageUnavailable)),
    );
  });

  test('token write removes stale optional account metadata', () async {
    final _ControlledStorage storage = _ControlledStorage(
      values: <String, String>{
        'moodle.username': 'old-user',
        'moodle.sitename': 'Old Moodle',
      },
    );

    await SecureMoodleTokenStore(
      storage,
    ).write(const MoodleToken(value: 'token', userId: 9));

    expect(storage.values['moodle.username'], isNull);
    expect(storage.values['moodle.sitename'], isNull);
  });

  test('token clear rejects a silently retained secret', () async {
    final _ControlledStorage storage = _ControlledStorage(
      values: <String, String>{
        'moodle.token': 'secret-token',
        'moodle.userid': '7',
      },
      droppedDeletes: <String>{'moodle.token'},
    );

    await expectLater(
      SecureMoodleTokenStore(storage).clear(),
      throwsA(const MoodleFailure(MoodleFailureKind.secureStorageUnavailable)),
    );
  });

  test(
    'token read reports an unreadable keychain instead of "absent"',
    () async {
      final _ControlledStorage storage = _ControlledStorage(
        values: <String, String>{
          'moodle.token': 'stored-token',
          'moodle.userid': '7',
        },
      )..readError = StateError('keystore locked');

      await expectLater(
        SecureMoodleTokenStore(storage).read(),
        throwsA(
          const MoodleFailure(MoodleFailureKind.secureStorageUnavailable),
        ),
      );
    },
  );

  test('token read still reports a genuinely absent token as null', () async {
    expect(await SecureMoodleTokenStore(_ControlledStorage()).read(), isNull);
  });

  test(
    'reconnecting while the keychain is unreadable keeps the encrypted cache',
    () async {
      final _ControlledStorage storage = _ControlledStorage(
        values: <String, String>{
          'moodle.token': 'stored-token',
          'moodle.userid': '7',
        },
      )..readError = StateError('keystore locked');
      final InMemoryMoodleCacheStore cache = InMemoryMoodleCacheStore()
        ..courses = <MoodleCourse>[
          const MoodleCourse(id: 1, fullName: 'Beispielkurs Informatik'),
        ];
      final MoodleRepositoryImpl repo = MoodleRepositoryImpl(
        apiClient: FakeMoodleApiClient()
          ..siteInfo = const MoodleSiteInfo(userId: 7, username: 'demo'),
        tokenStore: SecureMoodleTokenStore(storage),
        cacheStore: cache,
      );

      // Not "disconnected": an unreadable token is an error, never a null
      // account the setup screen would then invite the user to replace.
      await expectLater(
        repo.currentAccount(),
        throwsA(
          const MoodleFailure(MoodleFailureKind.secureStorageUnavailable),
        ),
      );
      // And a reconnect must not treat the unreadable stored account as a
      // different identity whose cache has to go.
      await expectLater(
        repo.connect(username: 'demo', password: 'pw'),
        throwsA(
          const MoodleFailure(MoodleFailureKind.secureStorageUnavailable),
        ),
      );
      expect(cache.clears, 0);
      expect(cache.courses, hasLength(1));
      expect(storage.values['moodle.token'], 'stored-token');
    },
  );

  test('Moodle cache clear rejects an incomplete encrypted wipe', () async {
    final EncryptedMoodleCache cache = EncryptedMoodleCache(
      _WipeBox(const EncryptedBoxWipeResult(keyAbsent: true, boxAbsent: false)),
    );

    await expectLater(
      cache.clear(),
      throwsA(const MoodleFailure(MoodleFailureKind.cacheUnavailable)),
    );
  });
}

class _WipeBox extends EncryptedBox {
  _WipeBox(this.result) : super(boxName: 'unused', keyStorageKey: 'unused-key');

  final EncryptedBoxWipeResult result;

  @override
  Future<EncryptedBoxWipeResult> wipeChecked() async => result;
}

class _MemoryBox extends EncryptedBox {
  _MemoryBox() : super(boxName: 'unused', keyStorageKey: 'unused');
  final values = <String, String>{};
  bool failCheckedRead = false;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<String?> readChecked(String key) async {
    if (failCheckedRead) throw const EncryptedBoxUnavailable();
    return values[key];
  }

  @override
  Future<bool> writeChecked(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class _ControlledStorage extends FlutterSecureStorage {
  _ControlledStorage({
    Map<String, String>? values,
    Set<String>? droppedWrites,
    Set<String>? droppedDeletes,
  }) : values = values ?? <String, String>{},
       droppedWrites = droppedWrites ?? <String>{},
       droppedDeletes = droppedDeletes ?? <String>{};

  final Map<String, String> values;
  final Set<String> droppedWrites;
  final Set<String> droppedDeletes;

  /// When set, every read throws it — a locked or broken keystore.
  Object? readError;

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
    final Object? error = readError;
    if (error != null) throw error;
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
    if (droppedWrites.contains(key)) return;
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
    if (!droppedDeletes.contains(key)) values.remove(key);
  }
}
