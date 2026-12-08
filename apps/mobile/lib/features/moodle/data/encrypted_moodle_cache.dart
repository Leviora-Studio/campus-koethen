// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;

import '../../../core/documents/app_document.dart';
import '../../../core/cache/encrypted_box.dart';
import '../domain/moodle_announcement.dart';
import '../domain/moodle_assignment.dart';
import '../domain/moodle_cache.dart';
import '../domain/moodle_content.dart';
import '../domain/moodle_course.dart';
import '../domain/moodle_deadline.dart';
import '../domain/moodle_failure.dart';
import '../domain/moodle_forum.dart';
import 'moodle_codec.dart';
import 'moodle_forum_codec.dart';

/// [MoodleCacheStore] backed by the shared [EncryptedBox] (encrypted at rest
/// with a device-held 256-bit key — the same infrastructure the grades cache
/// uses, not a second crypto implementation).
///
/// All personal Moodle data lives only here on-device. A corrupt or missing
/// entry decodes to null so the caller keeps the last good data; [clear] wipes
/// the whole box AND deletes its key.
class EncryptedMoodleCache implements MoodleCacheStore {
  EncryptedMoodleCache([
    EncryptedBox? box,
    int blobAreaEncodedLimit = _defaultBlobAreaEncodedLimit,
  ]) : _box =
           box ??
           EncryptedBox(
             boxName: 'campus_moodle_cache_v1',
             keyStorageKey: 'moodle.cache.key.v1',
             opaqueKeys: true,
           ),
       _blobAreaEncodedLimit = blobAreaEncodedLimit;

  final EncryptedBox _box;

  /// Encoded budget of one blob area. Past it the least recently used go first.
  final int _blobAreaEncodedLimit;
  static const int _defaultBlobAreaEncodedLimit = 64 * 1024 * 1024;

  /// Tail of the blob write queue: index changes and migrations never overlap.
  Future<void> _blobWrites = Future.value();

  /// In-memory copy of each area's index (entry id → size and recency).
  final Map<_BlobArea, Map<String, _BlobMeta>> _blobIndex =
      <_BlobArea, Map<String, _BlobMeta>>{};
  final Set<_BlobArea> _migrated = <_BlobArea>{};
  final Set<_BlobArea> _legacyUnreadable = <_BlobArea>{};

  /// Monotonic recency counter. Not wall-clock time: it stays ordered across a
  /// clock change and needs no injected clock to be testable.
  int _tick = 0;

  static const int _blobEntryLimit = 25 * 1024 * 1024;

  /// Above this many bytes (de)serialising an entry leaves the UI isolate.
  static const int _blobIsolateThreshold = 256 * 1024;

  @override
  Future<MoodleCachedImage?> readEmbeddedImage(MoodleFile file) =>
      _readBlob(file, _BlobArea.image);
  @override
  Future<MoodleCachedDocument?> readForumAttachment(MoodleFile file) =>
      _readBlob(file, _BlobArea.attachment);

  @override
  Future<void> writeEmbeddedImage(MoodleFile file, MoodleCachedImage value) =>
      _writeBlob(file, value, _BlobArea.image);
  @override
  Future<void> writeForumAttachment(
    MoodleFile file,
    MoodleCachedDocument value,
  ) => _writeBlob(file, value, _BlobArea.attachment);

  /// Runs [action] after every blob operation queued before it.
  Future<T> _blobExclusive<T>(Future<T> Function() action) {
    final Future<T> result = _blobWrites.then((_) => action());
    _blobWrites = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// One entry per key, so a read touches only the document it wants.
  ///
  /// All images used to share a single JSON value that every write read,
  /// decoded, re-encoded and wrote back whole — up to 64 MB for each cached
  /// picture, and a read decoded all of it too.
  Future<MoodleCachedDocument?> _readBlob(
    MoodleFile file,
    _BlobArea area,
  ) async {
    try {
      await _blobExclusive(() => _migrateLegacy(area, strict: false));
      final String id = _blobId(file.fileUrl);
      final String? raw = await _box.read(area.entryKey(id));
      if (raw == null) return null;
      final _Blob? blob = await _decodeBlob(raw);
      if (blob == null ||
          blob.url != file.fileUrl ||
          blob.bytes.isEmpty ||
          blob.bytes.length > _blobEntryLimit) {
        return null;
      }
      // Recency is kept in memory and reaches the disk with the next write.
      final Map<String, _BlobMeta>? index = _blobIndex[area];
      final _BlobMeta? meta = index?[id];
      if (meta != null) index![id] = meta.touched(++_tick);
      return MoodleCachedDocument(
        document: AppDocument(
          filename: file.fileName,
          mediaType: blob.mediaType,
          bytes: blob.bytes,
          sizeBytes: blob.bytes.length,
        ),
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(blob.fetchedAt),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeBlob(
    MoodleFile file,
    MoodleCachedDocument value,
    _BlobArea area,
  ) {
    if (value.document.bytes.length > _blobEntryLimit) return Future.value();
    return _blobExclusive(() async {
      await _migrateLegacy(area, strict: true);
      final Map<String, _BlobMeta> index = await _loadIndex(area, strict: true);
      final String id = _blobId(file.fileUrl);
      final String encoded = await _encodeBlob(
        file.fileUrl,
        value.document.bytes,
        value.document.mediaType,
        value.fetchedAt.millisecondsSinceEpoch,
      );
      if (!await _box.writeChecked(area.entryKey(id), encoded)) {
        throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
      }
      index[id] = _BlobMeta(size: encoded.length, usedAt: ++_tick);
      final List<String> evicted = <String>[];
      int total = index.values.fold<int>(
        0,
        (int sum, _BlobMeta m) => sum + m.size,
      );
      while (total > _blobAreaEncodedLimit && index.length > 1) {
        String? oldest;
        for (final MapEntry<String, _BlobMeta> entry in index.entries) {
          if (entry.key == id) continue;
          if (oldest == null || entry.value.usedAt < index[oldest]!.usedAt) {
            oldest = entry.key;
          }
        }
        if (oldest == null) break;
        total -= index.remove(oldest)!.size;
        evicted.add(oldest);
      }
      await _persistIndex(area, index);
      for (final String old in evicted) {
        await _box.delete(area.entryKey(old));
      }
    });
  }

  Future<Map<String, _BlobMeta>> _loadIndex(
    _BlobArea area, {
    required bool strict,
  }) async {
    final Map<String, _BlobMeta>? loaded = _blobIndex[area];
    if (loaded != null) return loaded;
    String? raw;
    try {
      raw = strict
          ? await _box.readChecked(area.indexKey)
          : await _box.read(area.indexKey);
    } catch (_) {
      throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
    }
    final Map<String, _BlobMeta> index = <String, _BlobMeta>{};
    if (raw != null) {
      // An unreadable index only costs recency and orphans its entries until
      // the next wipe; it never blocks caching.
      try {
        final Object? decoded = jsonDecode(raw);
        final Object? entries = decoded is Map ? decoded['e'] : null;
        if (entries is Map) {
          for (final MapEntry<dynamic, dynamic> entry in entries.entries) {
            final Object? value = entry.value;
            if (entry.key is String &&
                value is List &&
                value.length == 2 &&
                value[0] is int &&
                value[1] is int) {
              index[entry.key as String] = _BlobMeta(
                size: value[0] as int,
                usedAt: value[1] as int,
              );
              if ((value[1] as int) > _tick) _tick = value[1] as int;
            }
          }
        }
      } catch (_) {
        index.clear();
      }
    }
    return _blobIndex[area] = index;
  }

  Future<void> _persistIndex(
    _BlobArea area,
    Map<String, _BlobMeta> index,
  ) async {
    final String encoded = jsonEncode(<String, Object>{
      'e': <String, List<int>>{
        for (final MapEntry<String, _BlobMeta> entry in index.entries)
          entry.key: <int>[entry.value.size, entry.value.usedAt],
      },
    });
    if (!await _box.writeChecked(area.indexKey, encoded)) {
      throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
    }
  }

  /// Splits the former single-document store into per-entry keys, once.
  ///
  /// The old documents hold offline copies the reader opened on purpose
  /// (forum attachments), so they are carried over rather than dropped. A
  /// corrupt old document is left untouched: a write must not destroy what it
  /// could not read.
  Future<void> _migrateLegacy(_BlobArea area, {required bool strict}) async {
    if (_migrated.contains(area)) return;
    // A read must not re-read a large, unreadable old document every time.
    if (!strict && _legacyUnreadable.contains(area)) return;
    MoodleFailure unavailable() =>
        const MoodleFailure(MoodleFailureKind.cacheUnavailable);
    final String? raw;
    try {
      raw = await _box.readChecked(area.legacyKey);
    } catch (_) {
      if (strict) throw unavailable();
      return;
    }
    if (raw == null) {
      _migrated.add(area);
      return;
    }
    final Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      _legacyUnreadable.add(area);
      if (strict) throw unavailable();
      return;
    }
    final Map<String, _BlobMeta> index = await _loadIndex(area, strict: strict);
    for (final MapEntry<String, dynamic> entry in data.entries) {
      final Object? item = entry.value;
      if (item is! Map ||
          item['bytes'] is! String ||
          item['mediaType'] is! String ||
          item['fetchedAt'] is! int) {
        continue;
      }
      final String encoded = jsonEncode(<String, Object>{
        'url': entry.key,
        'bytes': item['bytes'] as String,
        'mediaType': item['mediaType'] as String,
        'fetchedAt': item['fetchedAt'] as int,
      });
      final String id = _blobId(entry.key);
      if (!await _box.writeChecked(area.entryKey(id), encoded)) {
        if (strict) throw unavailable();
        return;
      }
      index[id] = _BlobMeta(size: encoded.length, usedAt: ++_tick);
    }
    try {
      await _persistIndex(area, index);
    } catch (_) {
      if (strict) rethrow;
      return;
    }
    await _box.delete(area.legacyKey);
    _migrated.add(area);
  }

  /// A stable, key-safe name for [url]. Hive keys are limited to 255 ASCII
  /// characters; URLs are not. A collision is harmless: the entry carries its
  /// URL and a mismatch reads as a miss.
  static String _blobId(String url) {
    int hash = 0xcbf29ce484222325;
    for (int i = 0; i < url.length; i++) {
      hash = (hash ^ url.codeUnitAt(i)) * 0x100000001b3;
    }
    return '${hash.toUnsigned(64).toRadixString(16).padLeft(16, '0')}'
        '${url.length.toRadixString(16)}';
  }

  Future<String> _encodeBlob(
    String url,
    Uint8List bytes,
    String mediaType,
    int fetchedAt,
  ) {
    final Map<String, Object> args = <String, Object>{
      'url': url,
      'bytes': bytes,
      'mediaType': mediaType,
      'fetchedAt': fetchedAt,
    };
    return bytes.length > _blobIsolateThreshold
        ? compute(_encodeBlobSync, args)
        : Future<String>.value(_encodeBlobSync(args));
  }

  Future<_Blob?> _decodeBlob(String raw) async {
    final Map<String, Object?>? decoded = raw.length > _blobIsolateThreshold
        ? await compute(_decodeBlobSync, raw)
        : _decodeBlobSync(raw);
    if (decoded == null) return null;
    return _Blob(
      url: decoded['url']! as String,
      bytes: decoded['bytes']! as Uint8List,
      mediaType: decoded['mediaType']! as String,
      fetchedAt: decoded['fetchedAt']! as int,
    );
  }

  @override
  Future<MoodleForumSnapshot<MoodleForumDiscussion>?> readForumDiscussions(
    int forumId,
    int page,
  ) => _read('forum.$forumId.page.$page', decodeForumDiscussions);
  @override
  Future<void> writeForumDiscussions(
    int forumId,
    int page,
    MoodleForumSnapshot<MoodleForumDiscussion> value,
  ) async {
    if (!await _box.writeChecked(
      'forum.$forumId.page.$page',
      encodeForumDiscussions(value),
    )) {
      throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
    }
  }

  @override
  Future<MoodleForumSnapshot<MoodleForumPost>?> readForumPosts(
    int courseId,
    int forumId,
    int discussionId,
  ) => _read('forum.$courseId.$forumId.$discussionId.posts', decodeForumPosts);
  @override
  Future<void> writeForumPosts(
    int courseId,
    int forumId,
    int discussionId,
    MoodleForumSnapshot<MoodleForumPost> value,
  ) async {
    if (!await _box.writeChecked(
      'forum.$courseId.$forumId.$discussionId.posts',
      encodeForumPosts(value),
    )) {
      throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
    }
  }

  static const String _coursesKey = 'courses';
  static const String _deadlinesKey = 'deadlines';
  static const String _marksKey = 'marks';
  static String _sectionsKey(int courseId) => 'sections.$courseId';
  static String _assignmentsKey(int courseId) => 'assignments.$courseId';
  static String _announcementsKey(int courseId) => 'announcements.$courseId';
  static String _fetchedAtKey(int courseId) => 'detailFetchedAt.$courseId';
  static String _pageKey(int courseId, int moduleId, int instanceId) =>
      'page.$courseId.$moduleId.$instanceId';

  Future<T?> _read<T>(String key, T Function(String) decode) async {
    final String? raw = await _box.read(key);
    if (raw == null) return null;
    try {
      return decode(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<MoodleCourse>?> readCourses() =>
      _read(_coursesKey, decodeCourses);

  @override
  Future<void> writeCourses(List<MoodleCourse> courses) =>
      _box.write(_coursesKey, encodeCourses(courses));

  @override
  Future<List<MoodleDeadline>?> readDeadlines() =>
      _read(_deadlinesKey, decodeDeadlines);

  @override
  Future<void> writeDeadlines(List<MoodleDeadline> deadlines) =>
      _box.write(_deadlinesKey, encodeDeadlines(deadlines));

  @override
  Future<List<MoodleSection>?> readSections(int courseId) =>
      _read(_sectionsKey(courseId), decodeSections);

  @override
  Future<void> writeSections(int courseId, List<MoodleSection> sections) =>
      _box.write(_sectionsKey(courseId), encodeSections(sections));

  @override
  Future<MoodlePageContent?> readPage(
    int courseId,
    int moduleId,
    int instanceId,
  ) => _read(_pageKey(courseId, moduleId, instanceId), (String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['html'] is! String ||
        (decoded['html'] as String).trim().isEmpty ||
        decoded['fetchedAt'] is! int) {
      throw const FormatException();
    }
    return MoodlePageContent(
      html: decoded['html'] as String,
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(
        decoded['fetchedAt'] as int,
      ),
    );
  });

  @override
  Future<void> writePage(
    int courseId,
    int moduleId,
    int instanceId,
    MoodlePageContent page,
  ) async {
    final bool success = await _box.writeChecked(
      _pageKey(courseId, moduleId, instanceId),
      jsonEncode(<String, Object>{
        'html': page.html,
        'fetchedAt': page.fetchedAt.millisecondsSinceEpoch,
      }),
    );
    if (!success) throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
  }

  @override
  Future<List<MoodleAssignment>?> readAssignments(int courseId) =>
      _read(_assignmentsKey(courseId), decodeAssignments);

  @override
  Future<void> writeAssignments(int courseId, List<MoodleAssignment> items) =>
      _box.write(_assignmentsKey(courseId), encodeAssignments(items));

  @override
  Future<List<MoodleAnnouncement>?> readAnnouncements(int courseId) =>
      _read(_announcementsKey(courseId), decodeAnnouncements);

  @override
  Future<void> writeAnnouncements(
    int courseId,
    List<MoodleAnnouncement> items,
  ) => _box.write(_announcementsKey(courseId), encodeAnnouncements(items));

  @override
  Future<DateTime?> readCourseDetailFetchedAt(int courseId) async {
    final String? raw = await _box.read(_fetchedAtKey(courseId));
    final int? ms = raw == null ? null : int.tryParse(raw);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Future<void> writeCourseDetailFetchedAt(int courseId, DateTime at) =>
      _box.write(_fetchedAtKey(courseId), '${at.millisecondsSinceEpoch}');

  @override
  Future<MoodleSyncMarks> readMarks() async {
    final MoodleSyncMarks? marks = await _read(_marksKey, decodeMarks);
    return marks ?? const MoodleSyncMarks();
  }

  @override
  Future<void> writeMarks(MoodleSyncMarks marks) =>
      _box.write(_marksKey, encodeMarks(marks));

  @override
  Future<void> clear() async {
    // Queued behind running blob writes, so none of them can recreate an entry
    // after the wipe, and the in-memory indexes never outlive their box.
    await _blobExclusive(() async {
      _blobIndex.clear();
      _migrated.clear();
      _legacyUnreadable.clear();
      final EncryptedBoxWipeResult result = await _box.wipeChecked();
      if (!result.isComplete) {
        throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
      }
    });
  }
}

/// The two stores of downloaded files inside the cache box.
enum _BlobArea {
  image('img', 'embeddedImages'),
  attachment('att', 'forumAttachments');

  const _BlobArea(this._prefix, this.legacyKey);
  final String _prefix;

  /// The single document this area used to live in.
  final String legacyKey;

  String get indexKey => 'blob.$_prefix.index';
  String entryKey(String id) => 'blob.$_prefix.$id';
}

class _BlobMeta {
  const _BlobMeta({required this.size, required this.usedAt});
  final int size;
  final int usedAt;

  _BlobMeta touched(int at) => _BlobMeta(size: size, usedAt: at);
}

class _Blob {
  const _Blob({
    required this.url,
    required this.bytes,
    required this.mediaType,
    required this.fetchedAt,
  });
  final String url;
  final Uint8List bytes;
  final String mediaType;
  final int fetchedAt;
}

String _encodeBlobSync(Map<String, Object> args) => jsonEncode(<String, Object>{
  'url': args['url']!,
  'bytes': base64Encode(args['bytes']! as Uint8List),
  'mediaType': args['mediaType']!,
  'fetchedAt': args['fetchedAt']!,
});

/// Null for anything that is not a well-formed entry.
Map<String, Object?>? _decodeBlobSync(String raw) {
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map ||
        decoded['url'] is! String ||
        decoded['bytes'] is! String ||
        decoded['mediaType'] is! String ||
        decoded['fetchedAt'] is! int) {
      return null;
    }
    return <String, Object?>{
      'url': decoded['url'],
      'bytes': base64Decode(decoded['bytes'] as String),
      'mediaType': decoded['mediaType'],
      'fetchedAt': decoded['fetchedAt'],
    };
  } catch (_) {
    return null;
  }
}
