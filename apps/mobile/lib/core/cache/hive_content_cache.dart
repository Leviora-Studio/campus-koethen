// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:hive_ce_flutter/hive_flutter.dart';

import '../network/json.dart';
import 'cache_keys.dart';
import 'campus_hive.dart';
import 'content_cache.dart';

/// `hive_ce` backed [ContentCache].
///
/// Documents are stored as JSON strings. That keeps the box free of custom
/// type adapters (no build_runner, no generated files) and makes a corrupted
/// entry a local, recoverable problem: it is dropped on read.
class HiveContentCache implements ContentCache {
  HiveContentCache(
    this._box, {
    DateTime Function()? now,
    this.budget = const ContentCacheBudget(),
    @visibleForTesting Future<Object?> Function(String raw)? decoder,
  }) : _now = now ?? DateTime.now,
       _decode = decoder ?? _decodeCacheJson,
       assert(budget.maxEntries > 0 && budget.maxBytes > 0);

  static const String boxName = 'campus_content_cache_v1';
  static const String _payloadKey = 'payload';
  static const String _cachedAtKey = 'cachedAt';
  static const String _accessedAtKey = 'accessedAt';
  static const String _namespaceKey = 'namespace';
  static const String _accessMetadataKey = '__access.v1';

  final Box<String> _box;
  final DateTime Function() _now;

  /// Throws a [FormatException] for a document that is not JSON, and anything
  /// else when the decoding itself could not run.
  final Future<Object?> Function(String raw) _decode;
  final ContentCacheBudget budget;

  /// The longest a write goes without a full [prune] pass.
  static const Duration _pruneInterval = Duration(days: 1);
  DateTime? _lastPrunedAt;

  /// How long access times may stay in memory before they are written back.
  ///
  /// The access map is one JSON document holding every key. Rewriting it on
  /// every read meant a disk write — and a re-encode of all keys — for each
  /// cache hit. A hint for eviction order may be a little stale (and lose the
  /// last seconds in a crash); the document is flushed with the next write or
  /// prune, or by a read once this interval has passed.
  static const Duration _accessFlushInterval = Duration(seconds: 30);

  /// Encoded size of every entry, kept in step with the box.
  ///
  /// Budget checks used to re-read and UTF-8-encode every entry (up to the
  /// whole 20 MB budget) on each write. They now work from this index; it is
  /// rebuilt from the box whenever the box's own entry count disagrees with it.
  Map<String, int>? _sizes;
  int _totalBytes = 0;

  Map<String, String>? _access;
  bool _accessDirty = false;
  DateTime? _accessFlushedAt;

  /// Writes, deletions and [prune] passes, one after another.
  ///
  /// A pass decides what to delete from what it read first, and it awaits
  /// between entries. A write landing meanwhile, such as one while the pass
  /// at open was still running, was deleted on the strength of the entry it
  /// had replaced.
  Future<void> _mutations = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() mutation) {
    final Future<T> result = _mutations.then((_) => mutation());
    _mutations = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Opens the cache box. Returns a [MemoryContentCache] when Hive is not
  /// usable on this device, so the app keeps working without persistence.
  ///
  /// Only opening the box belongs to the first-frame path. The maintenance
  /// pass can decode every cached document (up to the whole cache budget), so
  /// it starts after this method returns rather than keeping Android's launch
  /// screen visible for seconds on a full cache. Reads remain valid while it
  /// runs; writes still enforce the same budget immediately.
  static Future<ContentCache> open() async {
    try {
      await initCampusHive();
      final Box<String> box = await openRecoveringBox(boxName);
      final HiveContentCache cache = HiveContentCache(box);
      unawaited(_maintainAfterOpen(cache, box));
      return SafeContentCache(cache);
    } catch (_) {
      return SafeContentCache(MemoryContentCache());
    }
  }

  /// Opens [name], and replaces it with an empty box when it cannot be read.
  ///
  /// The box holds nothing but public content that is fetched again, so
  /// starting empty costs one download. Without this, a box an older release
  /// left unreadable (a key past [maxKeyBytes]) failed every open and the app
  /// ran without a persistent cache for good.
  @visibleForTesting
  static Future<Box<String>> openRecoveringBox(String name) async {
    try {
      return await Hive.openBox<String>(name);
    } catch (_) {
      // The failed attempt still closes its files in the background and
      // removes its lock file meanwhile, so one delete may find a file gone.
      for (int attempt = 1; ; attempt++) {
        try {
          await Hive.deleteBoxFromDisk(name);
          break;
        } on FileSystemException {
          if (attempt == 3) rethrow;
        }
      }
      return Hive.openBox<String>(name);
    }
  }

  /// Hive writes a key's UTF-8 length into ONE byte. A longer key is stored
  /// with a truncated length, and the box can no longer be opened. Hive's own
  /// check runs only inside an assert, so release builds do not have it.
  static const int maxKeyBytes = 255;

  static bool _storable(String key) => _byteLength(key) <= maxKeyBytes;

  static Future<void> _maintainAfterOpen(
    HiveContentCache cache,
    Box<String> box,
  ) async {
    try {
      await cache._serialized(() async {
        await _deleteLegacyNewsKeys(box);
        await cache._prune();
      });
    } catch (_) {
      // A cache cleanup is an optimisation. A later write will make another
      // bounded prune attempt; neither outcome may affect app availability.
    }
  }

  /// One-time, idempotent cleanup of every `news.*` entry left over from the
  /// News → Posts rename. Only entries with that prefix are touched — every
  /// other module's cache entries in this shared box are left alone. Safe to
  /// run on every open: after the first successful run there is nothing left
  /// to delete.
  static Future<void> _deleteLegacyNewsKeys(Box<String> box) async {
    final List<String> legacyKeys = box.keys
        .whereType<String>()
        .where(CacheKeys.isLegacyNewsKey)
        .toList(growable: false);
    if (legacyKeys.isNotEmpty) await box.deleteAll(legacyKeys);
  }

  @override
  Future<CacheEntry?> read(String key) async {
    if (!_storable(key)) return null;
    final String? raw = _box.get(key);
    if (raw == null) return null;
    final Object? document;
    try {
      document = await _decode(raw);
    } catch (_) {
      // A miss, never a throw: the caller fetches from the network instead.
      return null;
    }
    final Map<String, dynamic>? envelope = asJsonMap(document);
    if (envelope == null) return null;
    final Map<String, dynamic>? payload = asJsonMap(envelope[_payloadKey]);
    final DateTime? cachedAt = asDateTime(envelope[_cachedAtKey]);
    if (payload == null || cachedAt == null) {
      await _box.delete(key);
      _forget(key);
      return null;
    }
    await _touch(key, _now().toUtc());
    return CacheEntry(payload: payload, cachedAt: cachedAt);
  }

  @override
  Future<void> write(String key, Map<String, dynamic> payload) {
    // Not cached at all rather than written into a box that will not open.
    if (!_storable(key)) return Future<void>.value();
    return _serialized(() => _write(key, payload));
  }

  Future<void> _write(String key, Map<String, dynamic> payload) async {
    final DateTime now = _now().toUtc();
    final String raw = jsonEncode(<String, dynamic>{
      _cachedAtKey: now.toIso8601String(),
      _accessedAtKey: now.toIso8601String(),
      _namespaceKey: CacheKeys.namespaceOf(key),
      _payloadKey: payload,
    });
    // An entry that cannot fit must not evict a previously useful successful
    // response only to be deleted itself by the same budget pass.
    final int size = _byteLength(raw);
    if (size > budget.maxBytes) return;
    _ensureSizes();
    await _box.put(key, raw);
    _remember(key, size);
    await _touch(key, now, force: true);
    if (_needsPrune(now)) await _prune();
  }

  /// Whether the full [prune] pass is due after a write.
  ///
  /// The pass JSON-decodes every entry — up to [ContentCacheBudget.maxEntries]
  /// documents and [ContentCacheBudget.maxBytes] of them — which used to run
  /// on every single write. The budgets are checked here from keys and raw
  /// sizes alone; the time-based range retention is caught by the pass at
  /// [open] and at the latest a day after the previous one.
  bool _needsPrune(DateTime now) {
    final DateTime? last = _lastPrunedAt;
    if (last == null || now.difference(last) >= _pruneInterval) return true;
    final Map<String, int> sizes = _ensureSizes();
    int ranges = 0;
    for (final String key in sizes.keys) {
      if (CacheKeys.isRangeNamespace(CacheKeys.namespaceOf(key))) ranges++;
    }
    return sizes.length > budget.maxEntries ||
        ranges > budget.maxRangeEntries ||
        _totalBytes > budget.maxBytes;
  }

  /// The size index, rebuilt from the box when it no longer matches it.
  ///
  /// The box's entry count is the cheap consistency check: anything written
  /// to it behind this object's back changes the count.
  Map<String, int> _ensureSizes() {
    final Map<String, int>? sizes = _sizes;
    final int expected =
        (sizes?.length ?? 0) + (_box.containsKey(_accessMetadataKey) ? 1 : 0);
    if (sizes != null && _box.length == expected) return sizes;
    final Map<String, int> rebuilt = <String, int>{};
    int total = 0;
    for (final String key in _box.keys.whereType<String>()) {
      if (key == _accessMetadataKey) continue;
      final String? raw = _box.get(key);
      if (raw == null) continue;
      final int size = _byteLength(raw);
      rebuilt[key] = size;
      total += size;
    }
    _totalBytes = total;
    return _sizes = rebuilt;
  }

  /// Records a put that [_ensureSizes] already accounted for: calling it again
  /// here would see the new key as a mismatch and rebuild the whole index.
  void _remember(String key, int size) {
    final Map<String, int>? sizes = _sizes;
    if (sizes == null) return;
    _totalBytes += size - (sizes[key] ?? 0);
    sizes[key] = size;
  }

  void _forget(String key) {
    final int? size = _sizes?.remove(key);
    if (size != null) _totalBytes -= size;
  }

  @override
  Future<void> delete(String key) {
    // A deletion writes the key too. A key that is too long was never stored.
    if (!_storable(key)) return Future<void>.value();
    return _serialized(() => _delete(key));
  }

  Future<void> _delete(String key) async {
    _ensureSizes();
    await _box.delete(key);
    _forget(key);
    if (_accessMap().remove(key) != null) {
      _accessDirty = true;
      await _flushAccess(_now().toUtc(), force: true);
    }
  }

  Future<ContentCacheStats> stats() async {
    final Map<String, int> sizes = _ensureSizes();
    return ContentCacheStats(entryCount: sizes.length, byteCount: _totalBytes);
  }

  Future<void> prune() => _serialized(_prune);

  Future<void> _prune() async {
    final DateTime now = _now().toUtc();
    _lastPrunedAt = now;
    final Map<String, String> access = _accessMap();
    final List<_CacheRecord> records = <_CacheRecord>[];
    final List<String> invalid = <String>[];
    for (final String key in _box.keys.whereType<String>()) {
      if (key == _accessMetadataKey) continue;
      final String? raw = _box.get(key);
      if (raw == null) continue;
      final Object? document;
      try {
        document = await _decode(raw);
      } on FormatException {
        invalid.add(key);
        continue;
      } catch (_) {
        // The decoder failed, not the entry: a large document is decoded in
        // a background isolate, and one that cannot be started says nothing
        // about what is stored. Deleting here would throw away the last
        // successful answer of every large document in one pass.
        continue;
      }
      final Map<String, dynamic>? envelope = asJsonMap(document);
      final DateTime? cachedAt = envelope == null
          ? null
          : asDateTime(envelope[_cachedAtKey]);
      if (envelope == null ||
          cachedAt == null ||
          asJsonMap(envelope[_payloadKey]) == null) {
        invalid.add(key);
        continue;
      }
      final DateTime accessedAt =
          DateTime.tryParse(access[key] ?? '') ??
          asDateTime(envelope[_accessedAtKey]) ??
          cachedAt;
      final String namespace =
          (envelope[_namespaceKey] as String?) ?? CacheKeys.namespaceOf(key);
      records.add(
        _CacheRecord(
          key: key,
          byteCount: _byteLength(raw),
          cachedAt: cachedAt,
          accessedAt: accessedAt,
          namespace: namespace,
        ),
      );
    }
    if (invalid.isNotEmpty) {
      await _box.deleteAll(invalid);
      for (final String key in invalid) {
        access.remove(key);
      }
      _accessDirty = true;
    }

    final Set<String> remove = <String>{};
    final List<_CacheRecord> ranges = records
        .where(
          (_CacheRecord record) => CacheKeys.isRangeNamespace(record.namespace),
        )
        .toList();
    final Map<String, _CacheRecord> newestByScope = <String, _CacheRecord>{};
    for (final _CacheRecord record in ranges) {
      final String scope = CacheKeys.rangeScopeOf(record.key);
      final _CacheRecord? current = newestByScope[scope];
      if (current == null || record.cachedAt.isAfter(current.cachedAt)) {
        newestByScope[scope] = record;
      }
    }
    for (final _CacheRecord record in ranges) {
      final bool isNewest = identical(
        newestByScope[CacheKeys.rangeScopeOf(record.key)],
        record,
      );
      if (!isNewest &&
          now.difference(record.cachedAt) > budget.rangeRetention) {
        remove.add(record.key);
      }
    }

    final List<_CacheRecord> liveRanges =
        ranges
            .where((_CacheRecord record) => !remove.contains(record.key))
            .toList()
          ..sort(_leastRecentlyUsedFirst);
    while (liveRanges.length > budget.maxRangeEntries) {
      remove.add(liveRanges.removeAt(0).key);
    }

    final List<_CacheRecord> live =
        records
            .where((_CacheRecord record) => !remove.contains(record.key))
            .toList()
          ..sort(_leastRecentlyUsedFirst);
    int bytes = live.fold<int>(
      0,
      (int total, _CacheRecord record) => total + record.byteCount,
    );
    while (live.length > budget.maxEntries || bytes > budget.maxBytes) {
      final _CacheRecord evicted = live.removeAt(0);
      remove.add(evicted.key);
      bytes -= evicted.byteCount;
    }
    if (remove.isNotEmpty) {
      await _box.deleteAll(remove);
      for (final String key in remove) {
        access.remove(key);
      }
      _accessDirty = true;
    }
    // The pass has just measured every surviving entry; keep that as the index.
    final Map<String, int> sizes = <String, int>{
      for (final _CacheRecord record in records)
        if (!remove.contains(record.key)) record.key: record.byteCount,
    };
    _sizes = sizes;
    _totalBytes = sizes.values.fold<int>(0, (int a, int b) => a + b);
    await _flushAccess(now, force: true);
  }

  Future<void> _touch(String key, DateTime at, {bool force = false}) async {
    _accessMap()[key] = at.toUtc().toIso8601String();
    _accessDirty = true;
    await _flushAccess(at, force: force);
  }

  /// The access times, loaded from the box once and kept in memory.
  Map<String, String> _accessMap() => _access ??= _readAccessMetadata();

  /// Writes the access times back when they changed — at most once per
  /// [_accessFlushInterval] unless [force]d (writes and prunes already touch
  /// the disk, so they carry the document along).
  Future<void> _flushAccess(DateTime now, {bool force = false}) async {
    if (!_accessDirty) return;
    final DateTime? flushed = _accessFlushedAt;
    if (!force &&
        flushed != null &&
        now.difference(flushed) < _accessFlushInterval) {
      return;
    }
    _accessDirty = false;
    _accessFlushedAt = now;
    await _writeAccessMetadata(_accessMap());
  }

  Map<String, String> _readAccessMetadata() {
    final String? raw = _box.get(_accessMetadataKey);
    if (raw == null) return <String, String>{};
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      return <String, String>{
        for (final MapEntry<dynamic, dynamic> entry in decoded.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> _writeAccessMetadata(Map<String, String> access) async {
    if (access.isEmpty) {
      await _box.delete(_accessMetadataKey);
    } else {
      await _box.put(_accessMetadataKey, jsonEncode(access));
    }
  }

  /// The UTF-8 length of [value], counted without allocating the encoding.
  static int _byteLength(String value) {
    int bytes = 0;
    final int length = value.length;
    for (int i = 0; i < length; i++) {
      final int unit = value.codeUnitAt(i);
      if (unit < 0x80) {
        bytes += 1;
      } else if (unit < 0x800) {
        bytes += 2;
      } else if (unit >= 0xD800 &&
          unit < 0xDC00 &&
          i + 1 < length &&
          (value.codeUnitAt(i + 1) & 0xFC00) == 0xDC00) {
        bytes += 4;
        i++;
      } else {
        bytes += 3;
      }
    }
    return bytes;
  }

  static int _leastRecentlyUsedFirst(_CacheRecord a, _CacheRecord b) {
    final int access = a.accessedAt.compareTo(b.accessedAt);
    return access != 0 ? access : a.key.compareTo(b.key);
  }
}

class _CacheRecord {
  const _CacheRecord({
    required this.key,
    required this.byteCount,
    required this.cachedAt,
    required this.accessedAt,
    required this.namespace,
  });

  final String key;
  final int byteCount;
  final DateTime cachedAt;
  final DateTime accessedAt;
  final String namespace;
}

/// Above this many characters a cached document is decoded in its own isolate.
///
/// The network path already works this way: dio's default transformer moves
/// any JSON response past 50 KB off the UI isolate, because below that the
/// decode is a couple of milliseconds and above it the frame is gone. The
/// cache carries exactly the same documents — the news page with every
/// article's content blocks, a calendar month, a canteen plan — but decoded
/// them on the UI isolate, on the one path where it matters most: the cold
/// start and the offline read, immediately before the first frame.
///
/// Writing keeps the direct path. Handing the payload to an isolate would copy
/// the whole map there and the encoded string back, which costs about as much
/// as the encode itself, and there is no cheap way to know the size before
/// encoding.
@visibleForTesting
const int kCacheDecodeIsolateThreshold = 50 * 1024;

/// Decodes one cached document, off the UI isolate when it is large enough to
/// be worth it.
///
/// A malformed entry yields `null` rather than throwing — the same contract
/// [ContentCache] states: a cache is an optimisation and degrades to a plain
/// network fetch, it never takes down a screen.
@visibleForTesting
Future<Object?> decodeCacheDocument(String raw) async {
  try {
    return await _decodeCacheJson(raw);
  } catch (_) {
    return null;
  }
}

/// [decodeCacheDocument] without the catch: a [FormatException] means the
/// document is not JSON, any other error that the decoding could not run.
Future<Object?> _decodeCacheJson(String raw) async {
  if (raw.length < kCacheDecodeIsolateThreshold) return jsonDecode(raw);
  return compute(jsonDecode, raw);
}
