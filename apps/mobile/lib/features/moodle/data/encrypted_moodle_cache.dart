// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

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
  EncryptedMoodleCache([EncryptedBox? box])
    : _box =
          box ??
          EncryptedBox(
            boxName: 'campus_moodle_cache_v1',
            keyStorageKey: 'moodle.cache.key.v1',
          );

  final EncryptedBox _box;
  Future<void> _imageWrites = Future.value();

  static const int _imageCacheEncodedLimit = 64 * 1024 * 1024;
  static const int _imageEntryLimit = 25 * 1024 * 1024;

  @override
  Future<MoodleCachedImage?> readEmbeddedImage(MoodleFile file) =>
      _readDocument(file, 'embeddedImages');
  @override
  Future<MoodleCachedDocument?> readForumAttachment(MoodleFile file) =>
      _readDocument(file, 'forumAttachments');

  Future<MoodleCachedDocument?> _readDocument(
    MoodleFile file,
    String cacheKey,
  ) async {
    await _imageWrites;
    final raw = await _box.read(cacheKey);
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final item = data[file.fileUrl] as Map<String, dynamic>?;
      if (item == null) return null;
      final bytes = base64Decode(item['bytes'] as String);
      if (bytes.isEmpty || bytes.length > _imageEntryLimit) return null;
      return MoodleCachedImage(
        document: AppDocument(
          filename: file.fileName,
          mediaType: item['mediaType'] as String,
          bytes: bytes,
          sizeBytes: bytes.length,
        ),
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(
          item['fetchedAt'] as int,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeEmbeddedImage(MoodleFile file, MoodleCachedImage value) =>
      _writeDocument(file, value, 'embeddedImages');
  @override
  Future<void> writeForumAttachment(
    MoodleFile file,
    MoodleCachedDocument value,
  ) => _writeDocument(file, value, 'forumAttachments');

  Future<void> _writeDocument(
    MoodleFile file,
    MoodleCachedDocument value,
    String cacheKey,
  ) {
    if (value.document.bytes.length > _imageEntryLimit) return Future.value();
    final operation = _imageWrites.then((_) async {
      Map<String, dynamic> data;
      try {
        final raw = await _box.readChecked(cacheKey);
        data = raw == null
            ? <String, dynamic>{}
            : Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {
        throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
      }
      data.remove(file.fileUrl);
      data[file.fileUrl] = {
        'bytes': base64Encode(value.document.bytes),
        'mediaType': value.document.mediaType,
        'fetchedAt': value.fetchedAt.millisecondsSinceEpoch,
      };
      var encoded = jsonEncode(data);
      while (encoded.length > _imageCacheEncodedLimit && data.length > 1) {
        data.remove(data.keys.first);
        encoded = jsonEncode(data);
      }
      if (!await _box.writeChecked(cacheKey, encoded)) {
        throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
      }
    });
    _imageWrites = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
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
    final EncryptedBoxWipeResult result = await _box.wipeChecked();
    if (!result.isComplete) {
      throw const MoodleFailure(MoodleFailureKind.cacheUnavailable);
    }
  }
}
