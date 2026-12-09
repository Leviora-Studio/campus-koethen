// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/cache/hive_content_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// A payload comfortably past [kCacheDecodeIsolateThreshold], so the read
/// takes the background path.
Map<String, dynamic> _largePayload() => <String, dynamic>{
  'articles': <Map<String, dynamic>>[
    for (int i = 0; i < 400; i++)
      <String, dynamic>{
        'slug': 'artikel-$i',
        'title': 'Überschrift $i',
        'body':
            'Ein Absatz mit genug Text, um das Dokument wachsen zu lassen. '
                'Wiederholt, damit die Schwelle real überschritten wird. ' *
            2,
      },
  ],
};

void main() {
  late Directory directory;
  late Box<String> box;
  late HiveContentCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('content-cache-test-');
    Hive.init(directory.path);
    box = await Hive.openBox<String>('content-cache-test');
    cache = HiveContentCache(box);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('a small document round-trips on the direct path', () async {
    await cache.write('small', <String, dynamic>{
      'data': <String>['a', 'b'],
    });

    final CacheEntry? entry = await cache.read('small');

    expect(entry, isNotNull);
    expect(entry!.payload['data'], <String>['a', 'b']);
    expect(box.get('small')!.length, lessThan(kCacheDecodeIsolateThreshold));
  });

  test('a large document round-trips through the background isolate', () async {
    final Map<String, dynamic> payload = _largePayload();
    await cache.write('large', payload);

    expect(
      box.get('large')!.length,
      greaterThan(kCacheDecodeIsolateThreshold),
      reason: 'the fixture has to cross the threshold to test that path',
    );

    final CacheEntry? entry = await cache.read('large');

    expect(entry, isNotNull);
    expect(
      (entry!.payload['articles'] as List<dynamic>).length,
      (payload['articles'] as List<dynamic>).length,
    );
    expect(
      (entry.payload['articles'] as List<dynamic>).last,
      (payload['articles'] as List<dynamic>).last,
    );
  });

  test('a missing key reads as null', () async {
    expect(await cache.read('nothing'), isNull);
  });

  test('a corrupt entry is dropped rather than thrown', () async {
    await box.put('broken', '{not json');
    expect(await cache.read('broken'), isNull);
  });

  test('an envelope without a payload or a timestamp is dropped', () async {
    await box.put('bare', jsonEncode(<String, dynamic>{'payload': null}));
    expect(await cache.read('bare'), isNull);
  });

  test('evicts the least recently used document at the entry budget', () async {
    DateTime now = DateTime.utc(2026, 10, 1, 12);
    final HiveContentCache bounded = HiveContentCache(
      box,
      now: () => now,
      budget: const ContentCacheBudget(maxEntries: 2, maxBytes: 1024 * 1024),
    );
    await bounded.write('a', <String, dynamic>{'value': 'a'});
    now = now.add(const Duration(minutes: 1));
    await bounded.write('b', <String, dynamic>{'value': 'b'});
    now = now.add(const Duration(minutes: 1));
    expect(await bounded.read('a'), isNotNull);
    now = now.add(const Duration(minutes: 1));

    await bounded.write('c', <String, dynamic>{'value': 'c'});

    expect(await bounded.read('a'), isNotNull);
    expect(await bounded.read('b'), isNull);
    expect(await bounded.read('c'), isNotNull);
    expect((await bounded.stats()).entryCount, 2);
  });

  test('keeps the encrypted-on-disk payload within the byte budget', () async {
    final HiveContentCache bounded = HiveContentCache(
      box,
      budget: const ContentCacheBudget(maxEntries: 20, maxBytes: 900),
    );

    for (int index = 0; index < 8; index++) {
      await bounded.write('entry.$index', <String, dynamic>{
        'value': 'x' * 220,
      });
    }

    final ContentCacheStats stats = await bounded.stats();
    expect(stats.byteCount, lessThanOrEqualTo(900));
    expect(stats.entryCount, lessThan(8));
  });

  test('byte accounting matches the real UTF-8 size of every entry', () async {
    await cache.write('mixed', <String, dynamic>{
      'text': 'Grüße 日本語 😀 \u{1F680} ü',
    });
    await cache.write('ascii', <String, dynamic>{'text': 'plain'});

    final ContentCacheStats stats = await cache.stats();

    expect(
      stats.byteCount,
      utf8.encode(box.get('mixed')!).length +
          utf8.encode(box.get('ascii')!).length,
    );
    expect(stats.entryCount, 2);
  });

  test(
    'size accounting follows overwrites, deletes and corrupt drops',
    () async {
      await cache.write('a', <String, dynamic>{'v': 'x' * 100});
      await cache.write('a', <String, dynamic>{'v': 'y'});
      await cache.write('b', <String, dynamic>{'v': 'z' * 50});
      await cache.delete('b');
      await box.put('bare', jsonEncode(<String, dynamic>{'payload': null}));
      expect(await cache.read('bare'), isNull);

      final ContentCacheStats stats = await cache.stats();

      expect(stats.entryCount, 1);
      expect(stats.byteCount, utf8.encode(box.get('a')!).length);
    },
  );

  test(
    'a read inside the flush interval does not rewrite the access times',
    () async {
      DateTime now = DateTime.utc(2026, 10, 1, 12);
      final HiveContentCache timed = HiveContentCache(box, now: () => now);
      await timed.write('a', <String, dynamic>{'v': 1});
      final String? persisted = box.get('__access.v1');

      now = now.add(const Duration(seconds: 5));
      expect(await timed.read('a'), isNotNull);
      expect(box.get('__access.v1'), persisted);

      now = now.add(const Duration(minutes: 1));
      expect(await timed.read('a'), isNotNull);
      expect(box.get('__access.v1'), isNot(persisted));
    },
  );

  test('a write within budget does not decode the whole box again', () async {
    // Every write used to run the full prune, which JSON-decodes every entry
    // (up to 128 of them, up to 20 MB). Observable here through the corrupt
    // entry that only a full pass drops. The pass at open has already run.
    await cache.prune();
    await box.put('broken', '{not json');

    await cache.write('small', <String, dynamic>{'value': 'a'});

    expect(box.containsKey('broken'), isTrue);
    expect(await cache.read('small'), isNotNull);
  });

  test('a write past the entry budget still prunes', () async {
    final HiveContentCache bounded = HiveContentCache(
      box,
      budget: const ContentCacheBudget(maxEntries: 1, maxBytes: 1024 * 1024),
    );
    await bounded.prune();
    await box.put('broken', '{not json');

    await bounded.write('small', <String, dynamic>{'value': 'a'});

    expect(box.containsKey('broken'), isFalse);
    expect((await bounded.stats()).entryCount, 1);
  });

  test(
    'prunes old range windows but preserves their newest successful entry',
    () async {
      DateTime now = DateTime.utc(2026, 1, 1);
      final HiveContentCache bounded = HiveContentCache(
        box,
        now: () => now,
        budget: const ContentCacheBudget(
          maxEntries: 20,
          maxBytes: 1024 * 1024,
          rangeRetention: Duration(days: 30),
        ),
      );
      const String oldKey = 'timetable.entries.de.group.2025-12-01.2025-12-07';
      const String newestKey =
          'timetable.entries.de.group.2025-12-08.2025-12-14';
      await bounded.write(oldKey, <String, dynamic>{'value': 'old'});
      now = now.add(const Duration(days: 1));
      await bounded.write(newestKey, <String, dynamic>{'value': 'newest'});
      now = now.add(const Duration(days: 40));

      await bounded.prune();

      expect(await bounded.read(oldKey), isNull);
      expect(await bounded.read(newestKey), isNotNull);
    },
  );

  // The pass decides what to delete from what it read first. A write
  // landing while it ran (the pass at open runs while the first screens
  // load) was deleted on the strength of the entry it replaced.
  test('a write during a prune pass is not deleted by it', () async {
    DateTime now = DateTime.utc(2026, 1, 1);
    final HiveContentCache bounded = HiveContentCache(
      box,
      now: () => now,
      budget: const ContentCacheBudget(
        maxEntries: 20,
        maxBytes: 1024 * 1024,
        rangeRetention: Duration(days: 30),
      ),
    );
    const String oldKey = 'timetable.entries.de.group.2025-12-01.2025-12-07';
    const String newestKey = 'timetable.entries.de.group.2025-12-08.2025-12-14';
    await bounded.write(oldKey, <String, dynamic>{'value': 'old'});
    now = now.add(const Duration(days: 1));
    await bounded.write(newestKey, <String, dynamic>{'value': 'newest'});
    now = now.add(const Duration(days: 40));

    final Future<void> pass = bounded.prune();
    await bounded.write(oldKey, <String, dynamic>{'value': 'fresh'});
    await pass;

    expect((await bounded.read(oldKey))?.payload, <String, dynamic>{
      'value': 'fresh',
    });
    expect(await bounded.read(newestKey), isNotNull);
    expect((await bounded.stats()).entryCount, 2);
  });

  group('keys past Hive\'s 255-byte limit', () {
    // Hive stores a key's UTF-8 length in ONE byte. Its own check runs only
    // inside an assert and counts UTF-16 units, so 150 umlauts (300 bytes)
    // pass it even here and would be written with a truncated length.
    final String tooLong = 'posts.page1.de.${'ü' * 150}';

    test('are never written, so the box still opens afterwards', () async {
      await cache.write('kept', <String, dynamic>{'a': 1});
      await cache.write(tooLong, <String, dynamic>{'b': 2});

      expect(await cache.read(tooLong), isNull);
      await Hive.close();
      final Box<String> reopened = await Hive.openBox<String>(
        'content-cache-test',
      );
      final CacheEntry? kept = await HiveContentCache(reopened).read('kept');
      expect(kept?.payload, <String, dynamic>{'a': 1});
    });

    test('are refused by delete as well', () async {
      await cache.delete(tooLong);
      await Hive.close();
      await expectLater(Hive.openBox<String>('content-cache-test'), completes);
    });
  });

  group('openRecoveringBox', () {
    test('replaces a box that no longer opens with an empty one', () async {
      // A key past the limit, written behind the cache's back, leaves exactly
      // the file an older release could leave behind.
      // (A plain open of it throws; not repeated here, because hive_ce
      // reports a second failed open of the same box as an unhandled error.)
      await box.put('k${'ü' * 150}', 'x');
      await box.put('after', 'y');
      await Hive.close();

      final Box<String> recovered = await HiveContentCache.openRecoveringBox(
        'content-cache-test',
      );

      expect(recovered.isOpen, isTrue);
      // 'after' was readable had the box not been replaced.
      expect(recovered.containsKey('after'), isFalse);
      expect(recovered.isEmpty, isTrue);
    });
  });

  test('a prune drops what is not JSON, on both decode paths', () async {
    await cache.write('kept', <String, dynamic>{'data': 1});
    await box.put('small-broken', '{nope');
    await box.put('large-broken', '{${'"x":1,' * 20000}');

    await cache.prune();

    expect(box.containsKey('kept'), isTrue);
    expect(box.containsKey('small-broken'), isFalse);
    expect(box.containsKey('large-broken'), isFalse);
  });

  test('a decoder that fails for its own reasons costs no entry', () async {
    // The large path decodes in a background isolate. When that cannot be
    // started, the failure says nothing about the entry: deleting it would
    // throw away the last successful answer of every large document at once.
    await cache.write('kept', <String, dynamic>{'data': 1});
    final HiveContentCache withoutIsolate = HiveContentCache(
      box,
      decoder: (String _) async => throw StateError('no isolate'),
    );

    await withoutIsolate.prune();

    expect(box.containsKey('kept'), isTrue);
    expect((await cache.read('kept'))?.payload['data'], 1);
    // Reading through the failing decoder is a miss, not a deletion either.
    expect(await withoutIsolate.read('kept'), isNull);
    expect(box.containsKey('kept'), isTrue);
  });

  group('decodeCacheDocument', () {
    test('decodes below and above the threshold alike', () async {
      final String small = jsonEncode(<String, dynamic>{'a': 1});
      final String large = jsonEncode(_largePayload());
      expect(large.length, greaterThan(kCacheDecodeIsolateThreshold));

      expect(await decodeCacheDocument(small), <String, dynamic>{'a': 1});
      expect(
        ((await decodeCacheDocument(large))!
            as Map<String, dynamic>)['articles'],
        hasLength(400),
      );
    });

    test('malformed input yields null on both paths', () async {
      expect(await decodeCacheDocument('{nope'), isNull);
      expect(await decodeCacheDocument('{${'"x":1,' * 20000}'), isNull);
    });
  });
}
