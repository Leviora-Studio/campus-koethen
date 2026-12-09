// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/core/security/session_guard.dart';
import 'package:campus_koethen/features/moodle/data/moodle_repository_impl.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_account.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_assignment.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_cache.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_course.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_content.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_downloader.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_deadline.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_failure.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_forum.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_moodle.dart';

class _PendingDownloader implements MoodleFileDownloader {
  final started = Completer<void>();
  final result = Completer<AppDocument>();

  @override
  Future<AppDocument> download({
    required String token,
    required String fileUrl,
    required String fileName,
    String? declaredMimeType,
    int? declaredSize,
    MoodleDownloadProgress? onProgress,
    MoodleDownloadCancel? cancel,
  }) {
    started.complete();
    return result.future;
  }
}

class _ImageDownloader implements MoodleFileDownloader {
  Object? failure;
  @override
  Future<AppDocument> download({
    required String token,
    required String fileUrl,
    required String fileName,
    String? declaredMimeType,
    int? declaredSize,
    MoodleDownloadProgress? onProgress,
    MoodleDownloadCancel? cancel,
  }) async {
    if (failure != null) throw failure!;
    return AppDocument(
      filename: fileName,
      mediaType: 'image/png',
      bytes: Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0]),
    );
  }
}

class _BookDownloader implements MoodleFileDownloader {
  Object? failure;
  @override
  Future<AppDocument> download({
    required String token,
    required String fileUrl,
    required String fileName,
    String? declaredMimeType,
    int? declaredSize,
    MoodleDownloadProgress? onProgress,
    MoodleDownloadCancel? cancel,
  }) async {
    if (failure != null) throw failure!;
    return AppDocument(
      filename: fileName,
      mediaType: 'text/html',
      bytes: Uint8List.fromList('<p>Demo Kapitel</p>'.codeUnits),
    );
  }
}

MoodleDeadline deadline(int id) => MoodleDeadline(
  id: id,
  title: 'D$id',
  dueAt: DateTime.fromMillisecondsSinceEpoch(1704672000 * 1000),
);

void main() {
  late FakeMoodleApiClient api;
  late InMemoryMoodleTokenStore tokens;
  late InMemoryMoodleCacheStore cache;
  late MutableClock clock;
  late MoodleRepositoryImpl repo;

  setUp(() {
    api = FakeMoodleApiClient();
    tokens = InMemoryMoodleTokenStore();
    cache = InMemoryMoodleCacheStore();
    clock = MutableClock(DateTime(2026, 7, 20, 12));
    repo = MoodleRepositoryImpl(
      apiClient: api,
      tokenStore: tokens,
      cacheStore: cache,
      clock: clock,
    );
  });

  test('a download finishing during disconnect cannot return old data', () async {
    final downloader = _PendingDownloader();
    tokens.token = const MoodleToken(value: 'fake-token', userId: 7);
    repo = MoodleRepositoryImpl(
      apiClient: api,
      tokenStore: tokens,
      cacheStore: cache,
      fileDownloader: downloader,
      clock: clock,
      sessionGuard: SessionGuard<int>(),
    );
    final request = repo.downloadFile(
      const MoodleFile(
        fileName: 'demo.png',
        fileUrl:
            'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/demo.png',
      ),
    );
    final failure = expectLater(request, throwsA(isA<SessionInvalidated>()));
    await downloader.started.future;
    final disconnect = repo.disconnect();
    downloader.result.complete(
      AppDocument(
        filename: 'demo.png',
        mediaType: 'image/png',
        bytes: Uint8List(0),
      ),
    );
    await failure;
    await disconnect;
    expect(tokens.token, isNull);
  });

  test('forum posts fall back only for recoverable failures and are wiped on disconnect', () async {
    tokens.token = const MoodleToken(value: 'tok', userId: 7);
    api.forumPosts = [
      const MoodleForumPost(
        id: 13,
        subject: 'Demo',
        html: '<p>Demo</p>',
        author: null,
        created: null,
      ),
    ];
    final fresh = await repo.loadForumPosts(
      courseId: 1,
      forumId: 2,
      discussionId: 3,
    );
    expect(fresh.isOffline, isFalse);
    api.forumPostsError = const MoodleFailure(
      MoodleFailureKind.networkUnavailable,
    );
    final offline = await repo.loadForumPosts(
      courseId: 1,
      forumId: 2,
      discussionId: 3,
    );
    expect(offline.isOffline, isTrue);
    expect(offline.items.single.html, '<p>Demo</p>');
    api.forumPostsError = const MoodleFailure(
      MoodleFailureKind.permissionDenied,
    );
    await expectLater(
      repo.loadForumPosts(courseId: 1, forumId: 2, discussionId: 3),
      throwsA(const MoodleFailure(MoodleFailureKind.permissionDenied)),
    );
    await repo.disconnect();
    expect(cache.forumPosts, isEmpty);
  });

  test(
    'an embedded image is available offline but not after access denial',
    () async {
      final downloader = _ImageDownloader();
      tokens.token = const MoodleToken(value: 'tok', userId: 7);
      repo = MoodleRepositoryImpl(
        apiClient: api,
        tokenStore: tokens,
        cacheStore: cache,
        fileDownloader: downloader,
        clock: clock,
      );
      const file = MoodleFile(
        fileName: 'demo.png',
        fileUrl: 'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_page/content/1/demo.png',
      );
      final fresh = await repo.loadEmbeddedImage(file);
      expect(fresh.isOffline, isFalse);
      downloader.failure = const MoodleFailure(
        MoodleFailureKind.networkUnavailable,
      );
      final offline = await repo.loadEmbeddedImage(file);
      expect(offline.isOffline, isTrue);
      expect(offline.document.bytes, fresh.document.bytes);
      downloader.failure = const MoodleFailure(
        MoodleFailureKind.permissionDenied,
      );
      await expectLater(
        repo.loadEmbeddedImage(file),
        throwsA(const MoodleFailure(MoodleFailureKind.permissionDenied)),
      );
      await repo.disconnect();
      expect(cache.images, isEmpty);
    },
  );

  test('a forum attachment whose path does not decode is an invalid '
      'response', () async {
    tokens.token = const MoodleToken(value: 'tok', userId: 7);
    repo = MoodleRepositoryImpl(
      apiClient: api,
      tokenStore: tokens,
      cacheStore: cache,
      fileDownloader: _ImageDownloader(),
      clock: clock,
    );
    await expectLater(
      repo.loadForumAttachment(
        const MoodleFile(
          fileName: 'k%F6then.pdf',
          fileUrl: 'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_forum/attachment/13/k%F6then.pdf',
        ),
      ),
      throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
    );
  });

  test(
    'opened forum attachment is available offline but not after access denial',
    () async {
      final downloader = _ImageDownloader();
      tokens.token = const MoodleToken(value: 'tok', userId: 7);
      repo = MoodleRepositoryImpl(
        apiClient: api,
        tokenStore: tokens,
        cacheStore: cache,
        fileDownloader: downloader,
        clock: clock,
      );
      const file = MoodleFile(
        fileName: 'demo.pdf',
        fileUrl: 'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_forum/attachment/13/demo.pdf',
      );
      final fresh = await repo.loadForumAttachment(file);
      expect(fresh.isOffline, isFalse);
      downloader.failure = const MoodleFailure(
        MoodleFailureKind.networkUnavailable,
      );
      expect((await repo.loadForumAttachment(file)).isOffline, isTrue);
      downloader.failure = const MoodleFailure(
        MoodleFailureKind.permissionDenied,
      );
      await expectLater(
        repo.loadForumAttachment(file),
        throwsA(const MoodleFailure(MoodleFailureKind.permissionDenied)),
      );
      await repo.disconnect();
      expect(cache.forumAttachments, isEmpty);
    },
  );

  test(
    'book chapter stays available offline but not after permission denial',
    () async {
      final downloader = _BookDownloader();
      tokens.token = const MoodleToken(value: 'tok', userId: 7);
      repo = MoodleRepositoryImpl(
        apiClient: api,
        tokenStore: tokens,
        cacheStore: cache,
        fileDownloader: downloader,
        clock: clock,
      );
      const chapter = MoodleFile(
        fileName: 'index.html',
        fileUrl: 'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_book/chapter/13/index.html',
        bookChapterId: 13,
        bookChapterTitle: 'Demo Kapitel',
      );
      final fresh = await repo.loadBookChapter(
        courseId: 1,
        moduleId: 2,
        chapter: chapter,
      );
      expect(fresh.html, '<p>Demo Kapitel</p>');
      downloader.failure = const MoodleFailure(
        MoodleFailureKind.networkUnavailable,
      );
      final offline = await repo.loadBookChapter(
        courseId: 1,
        moduleId: 2,
        chapter: chapter,
      );
      expect(offline.isOffline, isTrue);
      downloader.failure = const MoodleFailure(
        MoodleFailureKind.permissionDenied,
      );
      await expectLater(
        repo.loadBookChapter(courseId: 1, moduleId: 2, chapter: chapter),
        throwsA(const MoodleFailure(MoodleFailureKind.permissionDenied)),
      );
    },
  );

  group('offline page content', () {
    setUp(() => tokens.token = const MoodleToken(value: 'tok', userId: 7));

    test(
      'keeps the last successful page when offline or response is empty',
      () async {
        api.pageContent = '<p>Demo</p>';
        final first = await repo.loadPage(
          courseId: 1,
          moduleId: 2,
          instanceId: 3,
        );
        expect(first.html, '<p>Demo</p>');
        expect(first.isOffline, isFalse);
        api.throwOnPage = const MoodleFailure(
          MoodleFailureKind.networkUnavailable,
        );
        final offline = await repo.loadPage(
          courseId: 1,
          moduleId: 2,
          instanceId: 3,
        );
        expect(offline.html, first.html);
        expect(offline.isOffline, isTrue);
        api.throwOnPage = null;
        api.pageContent = '';
        final empty = await repo.loadPage(
          courseId: 1,
          moduleId: 2,
          instanceId: 3,
        );
        expect(empty.html, first.html);
        expect(empty.isOffline, isTrue);
      },
    );

    test('does not show a cached page after permission is denied', () async {
      api.pageContent = '<p>Demo</p>';
      await repo.loadPage(courseId: 1, moduleId: 2, instanceId: 3);
      api.throwOnPage = const MoodleFailure(MoodleFailureKind.permissionDenied);
      await expectLater(
        repo.loadPage(courseId: 1, moduleId: 2, instanceId: 3),
        throwsA(const MoodleFailure(MoodleFailureKind.permissionDenied)),
      );
    });
  });

  group('connect', () {
    test(
      'verifies via site-info, then stores a token and returns account',
      () async {
        api.tokenToReturn = 'tok-abc';
        api.siteInfo = const MoodleSiteInfo(
          userId: 42,
          username: 's123',
          siteName: 'Demo',
        );

        final MoodleAccount account = await repo.connect(
          username: 's123',
          password: 'pw',
        );

        expect(account.userId, 42);
        expect(account.username, 's123');
        expect(tokens.token, isNotNull);
        expect(tokens.token!.value, 'tok-abc');
        expect(tokens.token!.userId, 42);
      },
    );

    test('does not store a token when credentials are rejected', () async {
      api.throwOnRequestToken = const MoodleFailure(
        MoodleFailureKind.invalidCredentials,
      );

      await expectLater(
        repo.connect(username: 'x', password: 'y'),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidCredentials)),
      );
      expect(tokens.token, isNull);
      expect(tokens.writes, 0);
    });

    test('does not store a token when verification fails', () async {
      api.throwOnSiteInfo = const MoodleFailure(
        MoodleFailureKind.tokenRejected,
      );
      await expectLater(
        repo.connect(username: 'x', password: 'y'),
        throwsA(const MoodleFailure(MoodleFailureKind.tokenRejected)),
      );
      expect(tokens.token, isNull);
    });
  });

  group('refreshOverview', () {
    setUp(() {
      tokens.token = const MoodleToken(value: 'tok', userId: 7);
    });

    test('caches courses and deadlines and advances lastSuccess', () async {
      api.courses = <MoodleCourse>[
        const MoodleCourse(id: 1, fullName: 'Beispielkurs Informatik'),
      ];
      api.deadlines = <MoodleDeadline>[deadline(9)];

      final MoodleOverview overview = await repo.refreshOverview();

      expect(overview.courses, hasLength(1));
      expect(cache.courses, hasLength(1));
      expect(cache.deadlines, hasLength(1));
      expect(cache.marks.lastSuccess, clock.now());
      expect(cache.marks.lastAttempt, clock.now());
    });

    test(
      'an empty current-course response removes stale cached courses',
      () async {
        cache.courses = <MoodleCourse>[
          const MoodleCourse(id: 1, fullName: 'Alter Kurs'),
        ];
        cache.deadlines = <MoodleDeadline>[deadline(1)];
        api.courses = <MoodleCourse>[]; // valid: no in-progress courses
        api.deadlines = <MoodleDeadline>[];

        final MoodleOverview overview = await repo.refreshOverview();

        expect(cache.courses, isEmpty);
        expect(cache.deadlines, hasLength(1));
        expect(overview.courses, isEmpty);
      },
    );

    test('an empty deadline response keeps the cache but marks it '
        'unconfirmed', () async {
      // Moodle drops an action event once it is submitted, so "nothing left"
      // arrives as an empty list. The last good list stays (AGENTS.md § 4),
      // but it is no longer what Moodle reports and must not drive reminders.
      cache.deadlines = <MoodleDeadline>[deadline(1)];
      api.courses = <MoodleCourse>[
        const MoodleCourse(id: 1, fullName: 'Beispielkurs Informatik'),
      ];
      api.deadlines = <MoodleDeadline>[];

      final MoodleOverview overview = await repo.refreshOverview();

      expect(cache.deadlines, hasLength(1));
      expect(overview.deadlines, hasLength(1));
      expect(overview.deadlinesConfirmed, isFalse);
      expect(cache.marks.deadlinesConfirmed, isFalse);
    });

    test('a non-empty deadline response confirms the list again', () async {
      cache.marks = const MoodleSyncMarks(deadlinesConfirmed: false);
      api.deadlines = <MoodleDeadline>[deadline(2)];

      final MoodleOverview overview = await repo.refreshOverview();

      expect(overview.deadlinesConfirmed, isTrue);
      expect(cache.marks.deadlinesConfirmed, isTrue);
    });

    test('a failed fetch throws and leaves the cache untouched', () async {
      cache.courses = <MoodleCourse>[
        const MoodleCourse(id: 1, fullName: 'Alter Kurs'),
      ];
      final DateTime before = clock.now();
      cache.marks = MoodleSyncMarks(lastSuccess: before);
      api.throwOnCourses = const MoodleFailure(
        MoodleFailureKind.networkUnavailable,
      );
      clock.advance(const Duration(hours: 1));

      await expectLater(
        repo.refreshOverview(),
        throwsA(const MoodleFailure(MoodleFailureKind.networkUnavailable)),
      );
      expect(cache.courses, hasLength(1));
      expect(cache.marks.lastSuccess, before); // unchanged
    });

    test('throws tokenExpired when there is no token', () async {
      tokens.token = null;
      await expectLater(
        repo.refreshOverview(),
        throwsA(const MoodleFailure(MoodleFailureKind.tokenExpired)),
      );
    });
  });

  group('course detail', () {
    setUp(() {
      tokens.token = const MoodleToken(value: 'tok', userId: 7);
    });

    test('cachedCourseDetail is null before the course is loaded', () async {
      cache.courses = <MoodleCourse>[
        const MoodleCourse(id: 1, fullName: 'Beispielkurs'),
      ];
      expect(await repo.cachedCourseDetail(1), isNull);
    });

    test(
      'refreshCourseDetail loads content, attaches status and flags late',
      () async {
        cache.courses = <MoodleCourse>[
          const MoodleCourse(id: 1, fullName: 'Beispielkurs Informatik'),
        ];
        final DateTime due = DateTime.fromMillisecondsSinceEpoch(
          1704672000 * 1000,
        );
        api.assignments = <MoodleAssignment>[
          MoodleAssignment(id: 50, courseId: 1, name: 'Abgabe', dueDate: due),
        ];
        api.statuses = <int, MoodleSubmissionStatus>{
          50: MoodleSubmissionStatus(
            state: MoodleSubmissionState.submitted,
            submittedAt: due.add(const Duration(days: 1)), // after due -> late
          ),
        };

        final MoodleCourseDetail detail = await repo.refreshCourseDetail(1);

        expect(detail.course.id, 1);
        expect(detail.assignments, hasLength(1));
        expect(api.statusRequestedFor, contains(50));
        expect(detail.assignments.first.status!.isLate, isTrue);
        // Cached for offline re-open.
        expect(await repo.cachedCourseDetail(1), isNotNull);
      },
    );

    test('a draft saved after the due date is not flagged late', () async {
      // "Late" describes a submission. A draft is not one, and the overdue
      // chip already says what is wrong with it.
      cache.courses = <MoodleCourse>[
        const MoodleCourse(id: 1, fullName: 'Beispielkurs Informatik'),
      ];
      final DateTime due = DateTime.fromMillisecondsSinceEpoch(
        1704672000 * 1000,
      );
      api.assignments = <MoodleAssignment>[
        MoodleAssignment(id: 51, courseId: 1, name: 'Entwurf', dueDate: due),
      ];
      api.statuses = <int, MoodleSubmissionStatus>{
        51: MoodleSubmissionStatus(
          state: MoodleSubmissionState.draft,
          submittedAt: due.add(const Duration(days: 1)),
        ),
      };

      final MoodleCourseDetail detail = await repo.refreshCourseDetail(1);

      expect(detail.assignments.single.status!.isLate, isFalse);
    });
  });

  group('request concurrency', () {
    setUp(() {
      tokens.token = const MoodleToken(value: 'tok', userId: 7);
    });

    test('refreshOverview asks for courses and deadlines at once', () async {
      await repo.refreshOverview();

      expect(api.courseCalls, 1);
      expect(api.deadlineCalls, 1);
      // Both in flight together: run one after the other, the peak is 1.
      expect(api.maxConcurrentReads, greaterThanOrEqualTo(2));
    });

    test(
      'refreshOverview still reports the original failure, not a wrapper',
      () async {
        api.throwOnDeadlines = const MoodleFailure(
          MoodleFailureKind.tokenExpired,
        );

        await expectLater(
          repo.refreshOverview(),
          throwsA(const MoodleFailure(MoodleFailureKind.tokenExpired)),
        );
      },
    );

    test('refreshCourseDetail asks for contents, assignments and announcements at once', () async {
      await repo.refreshCourseDetail(1);

      expect(api.maxConcurrentReads, greaterThanOrEqualTo(3));
    });

    test(
      'refreshCourseDetail still reports the original failure, not a wrapper',
      () async {
        api.throwOnContents = const MoodleFailure(
          MoodleFailureKind.networkUnavailable,
        );

        await expectLater(
          repo.refreshCourseDetail(1),
          throwsA(const MoodleFailure(MoodleFailureKind.networkUnavailable)),
        );
        // Nothing was written for a course whose contents never arrived.
        expect(await repo.cachedCourseDetail(1), isNull);
      },
    );
  });

  test('disconnect wipes token and cache', () async {
    tokens.token = const MoodleToken(value: 'tok', userId: 7);
    cache.courses = <MoodleCourse>[const MoodleCourse(id: 1, fullName: 'X')];

    await repo.disconnect();

    expect(tokens.token, isNull);
    expect(tokens.clears, 1);
    expect(cache.clears, 1);
    expect(cache.courses, isNull);
  });
}
