// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer
//
// Security-focused tests for the Moodle HTTP client. No real network, no real
// credentials — a scripted adapter stands in for Moodle. The point of these
// tests is the non-bypassable host/token policy, not Moodle's behaviour.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/features/moodle/data/moodle_http_client.dart';
import 'package:campus_koethen/features/moodle/data/moodle_repository_impl.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_account.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_announcement.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_assignment.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_content.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_course.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_html_adapter.dart';
import '../../support/fake_moodle.dart';
import '../../support/paced_body.dart';

MoodleHttpClient clientWith(FakeHtmlAdapter adapter) {
  final Dio dio = Dio();
  dio.httpClientAdapter = adapter;
  return MoodleHttpClient(dio: dio);
}

void main() {
  test('forum reply sends a single plain-text request to Moodle', () async {
    final adapter = FakeHtmlAdapter(
      (_) => const FakeHtmlResponse(
        '{"postid":91,"post":{"id":91,"parentid":12,"discussionid":7},"warnings":[]}',
      ),
    );
    final postId = await clientWith(adapter).replyToForumPost(
      token: 'demo-token',
      postId: 12,
      discussionId: 7,
      subject: 'Demo',
      message: '<b>Text</b>',
    );
    expect(postId, 91);
    final request = adapter.requests.single;
    final body = request.data as Map<String, dynamic>;
    expect(request.uri.host, 'moodle.hs-anhalt.de');
    expect(request.uri.query, isEmpty);
    expect(body['wsfunction'], 'mod_forum_add_discussion_post');
    expect(body['messageformat'], '2');
    expect(body['message'], '<b>Text</b>');
  });

  test(
    'forum reply rejects a success response for another discussion',
    () async {
      final adapter = FakeHtmlAdapter(
        (_) => const FakeHtmlResponse(
          '{"postid":91,"post":{"id":91,"parentid":12,"discussionid":8},"warnings":[]}',
        ),
      );
      await expectLater(
        clientWith(adapter).replyToForumPost(
          token: 'demo',
          postId: 12,
          discussionId: 7,
          subject: 'Demo',
          message: 'Demo',
        ),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
      expect(adapter.requests, hasLength(1));
    },
  );
  test(
    'requestToken posts form fields to token.php and returns the token',
    () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (RequestOptions o) => const FakeHtmlResponse('{"token":"tok-123"}'),
      );
      final MoodleHttpClient client = clientWith(adapter);

      final String token = await client.requestToken(
        username: 'demo',
        password: 'secret',
      );

      expect(token, 'tok-123');
      final RequestOptions req = adapter.requests.single;
      expect(req.uri.toString(), 'https://moodle.hs-anhalt.de/login/token.php');
      expect(req.method, 'POST');
      // Credentials travel in the body, never in the query string.
      expect(req.uri.query, isEmpty);
      final Map<String, dynamic> data = req.data as Map<String, dynamic>;
      expect(data['username'], 'demo');
      expect(data['password'], 'secret');
      expect(data['service'], 'moodle_mobile_app');
    },
  );

  test('requestToken maps invalidlogin to invalidCredentials', () async {
    final FakeHtmlAdapter adapter = FakeHtmlAdapter(
      (RequestOptions o) => const FakeHtmlResponse(
        '{"error":"Invalid login","errorcode":"invalidlogin"}',
      ),
    );
    await expectLater(
      clientWith(adapter).requestToken(username: 'x', password: 'y'),
      throwsA(const MoodleFailure(MoodleFailureKind.invalidCredentials)),
    );
  });

  test(
    'REST calls send the token in the POST body, not the query string',
    () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (RequestOptions o) => const FakeHtmlResponse(
          '{"userid":7,"username":"demo","sitename":"Demo"}',
        ),
      );
      final MoodleHttpClient client = clientWith(adapter);

      await client.getSiteInfo('tok-xyz');

      final RequestOptions req = adapter.requests.single;
      expect(req.uri.path, '/webservice/rest/server.php');
      expect(req.uri.host, 'moodle.hs-anhalt.de');
      // The token must NOT appear anywhere in the URL.
      expect(req.uri.toString(), isNot(contains('tok-xyz')));
      expect(req.uri.query, isEmpty);
      final Map<String, dynamic> data = req.data as Map<String, dynamic>;
      expect(data['wstoken'], 'tok-xyz');
      expect(data['wsfunction'], 'core_webservice_get_site_info');
      expect(data['moodlewsrestformat'], 'json');
    },
  );

  test('courses use Moodle Web\'s in-progress classification', () async {
    final FakeHtmlAdapter adapter = FakeHtmlAdapter(
      (RequestOptions o) => const FakeHtmlResponse(
        '{"courses":[{"id":1,"fullname":"Current course"}],"nextoffset":1}',
      ),
    );
    final MoodleHttpClient client = clientWith(adapter);

    final courses = await client.getCourses(token: 'tok-current');

    expect(courses.single.fullName, 'Current course');
    final RequestOptions req = adapter.requests.single;
    final Map<String, dynamic> data = req.data as Map<String, dynamic>;
    expect(
      data['wsfunction'],
      'core_course_get_enrolled_courses_by_timeline_classification',
    );
    expect(data['classification'], 'inprogress');
    expect(data, isNot(contains('userid')));
  });

  test('courses whose descriptions take long to read hold up neither the '
      'app nor the sync: reading them stops at its time limit', () async {
    // Each description passes every check before the parse and then spends
    // most of what the parser may: a twentieth of a second, several times
    // that on a phone — for every course a course editor gives one.
    final String summary = '${'<span>' * 500}${'</y<>' * 7900}';
    final String body = jsonEncode(<String, Object?>{
      'courses': <Object?>[
        for (int i = 1; i <= 60; i++)
          <String, Object?>{
            'id': i,
            'fullname': 'Demo-Kurs $i',
            'summary': summary,
          },
      ],
      'nextoffset': 60,
    });
    final Dio dio = Dio()
      ..httpClientAdapter = FakeHtmlAdapter(
        (RequestOptions _) => FakeHtmlResponse(body),
      );
    final MoodleHttpClient client = MoodleHttpClient(
      dio: dio,
      parseTimeLimit: const Duration(milliseconds: 300),
    );
    int ticks = 0;
    final Timer ticker = Timer.periodic(
      const Duration(milliseconds: 20),
      (Timer _) => ticks++,
    );
    final Stopwatch watch = Stopwatch()..start();

    await expectLater(
      client.getCourses(token: 'tok-current'),
      throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
    );
    ticker.cancel();

    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    // The app's own isolate kept running meanwhile.
    expect(ticks, greaterThan(5));
  });

  test('every answer is decoded in the background, within the time limit: '
      'the token, a page, forums and a reply too', () async {
    // A decoded answer of Moodle is a structure of any size anyone in a
    // course can grow. With no time at all, nothing can be read anywhere —
    // and nothing is read on the app's own isolate instead.
    final FakeHtmlAdapter adapter = FakeHtmlAdapter((RequestOptions o) {
      final Map<String, dynamic> data = o.data as Map<String, dynamic>;
      return FakeHtmlResponse(switch (data['wsfunction']) {
        null => '{"token":"tok-123"}',
        'mod_page_get_pages_by_courses' =>
          '{"pages":[{"id":3,"coursemodule":2,"course":1,'
              '"content":"<p>Demo</p>","contentformat":1}]}',
        'mod_forum_get_forums_by_courses' => '[]',
        'mod_forum_add_discussion_post' =>
          '{"postid":91,"post":{"id":91,"parentid":12,"discussionid":7},'
              '"warnings":[]}',
        _ => '{}',
      });
    });
    final MoodleHttpClient client = MoodleHttpClient(
      dio: Dio()..httpClientAdapter = adapter,
      parseTimeLimit: Duration.zero,
    );
    final Matcher unread = throwsA(
      const MoodleFailure(MoodleFailureKind.invalidResponse),
    );

    await expectLater(
      client.requestToken(username: 'demo', password: 'demo'),
      unread,
    );
    await expectLater(
      client.getCoursePage(
        token: 'demo',
        courseId: 1,
        moduleId: 2,
        instanceId: 3,
      ),
      unread,
    );
    await expectLater(
      client.getAnnouncements(token: 'demo', courseId: 1),
      unread,
    );
    await expectLater(
      client.replyToForumPost(
        token: 'demo',
        postId: 12,
        discussionId: 7,
        subject: 'Demo',
        message: 'Demo',
      ),
      unread,
    );

    // Given time, the same answers read as before.
    final MoodleHttpClient timely = clientWith(adapter);
    expect(
      await timely.requestToken(username: 'demo', password: 'demo'),
      'tok-123',
    );
    expect(
      await timely.getCoursePage(
        token: 'demo',
        courseId: 1,
        moduleId: 2,
        instanceId: 3,
      ),
      contains('Demo'),
    );
    expect(await timely.getAnnouncements(token: 'demo', courseId: 1), isEmpty);
  });

  test('courses are read in the background as before', () async {
    final FakeHtmlAdapter adapter = FakeHtmlAdapter(
      (RequestOptions o) => const FakeHtmlResponse(
        '{"courses":[{"id":1,"fullname":"Demo &amp; Kurs",'
        '"summary":"<p>Erste Zeile</p><p>Zweite</p>"}],"nextoffset":1}',
      ),
    );

    final courses = await clientWith(adapter).getCourses(token: 'tok-current');

    expect(courses.single.fullName, 'Demo & Kurs');
    expect(courses.single.summary, 'Erste Zeile\nZweite');
  });

  test(
    'reads pages through the fixed Moodle endpoint with token in body',
    () async {
      final adapter = FakeHtmlAdapter(
        (_) => const FakeHtmlResponse(
          '{"pages":[{"id":23,"coursemodule":42,"course":7,'
          '"content":"<p>Beispiel</p>","contentformat":1}],"warnings":[]}',
        ),
      );
      final content = await clientWith(adapter).getCoursePage(
        token: 'tok-example',
        courseId: 7,
        moduleId: 42,
        instanceId: 23,
      );
      expect(content, '<p>Beispiel</p>');
      final request = adapter.requests.single;
      expect(
        request.uri.toString(),
        'https://moodle.hs-anhalt.de/webservice/rest/server.php',
      );
      expect(request.method, 'POST');
      final data = request.data as Map<String, dynamic>;
      expect(data['wsfunction'], 'mod_page_get_pages_by_courses');
      expect(data['courseids[0]'], '7');
      expect(data['wstoken'], 'tok-example');
      expect(request.followRedirects, isFalse);
    },
  );

  test(
    'forum calls use fixed functions and keep the token in the POST body',
    () async {
      final adapter = FakeHtmlAdapter((request) {
        final data = request.data as Map<String, dynamic>;
        return data['wsfunction'] == 'mod_forum_get_forum_discussions'
            ? const FakeHtmlResponse('{"discussions":[],"warnings":[]}')
            : const FakeHtmlResponse(
                '{"courseid":7,"forumid":6,"posts":[],"warnings":[]}',
              );
      });
      final client = clientWith(adapter);
      await client.getForumDiscussions(token: 'tok-demo', forumId: 6, page: 2);
      await client.getForumPosts(
        token: 'tok-demo',
        courseId: 7,
        forumId: 6,
        discussionId: 12,
      );
      final first = adapter.requests[0];
      final second = adapter.requests[1];
      for (final request in adapter.requests) {
        expect(request.method, 'POST');
        expect(
          request.uri.toString(),
          'https://moodle.hs-anhalt.de/webservice/rest/server.php',
        );
        expect(request.followRedirects, isFalse);
        expect((request.data as Map<String, dynamic>)['wstoken'], 'tok-demo');
      }
      final listData = first.data as Map<String, dynamic>;
      expect(listData['wsfunction'], 'mod_forum_get_forum_discussions');
      expect(listData['page'], '2');
      expect(listData['perpage'], '25');
      final postData = second.data as Map<String, dynamic>;
      expect(postData['wsfunction'], 'mod_forum_get_discussion_posts');
      expect(postData['discussionid'], '12');
    },
  );

  test(
    'a Moodle exception returned as HTTP 200 becomes a classified failure',
    () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (RequestOptions o) => const FakeHtmlResponse(
          '{"exception":"moodle_exception","errorcode":"invalidtoken","message":"x"}',
        ),
      );
      await expectLater(
        clientWith(adapter).getSiteInfo('bad'),
        throwsA(const MoodleFailure(MoodleFailureKind.tokenRejected)),
      );
    },
  );

  test('a redirect is never followed with the token and is rejected', () async {
    final FakeHtmlAdapter adapter = FakeHtmlAdapter(
      (RequestOptions o) =>
          const FakeHtmlResponse.redirect('https://evil.example.com/steal'),
    );
    await expectLater(
      clientWith(adapter).getSiteInfo('tok-should-not-leak'),
      throwsA(const MoodleFailure(MoodleFailureKind.tlsOrHostRejected)),
    );
    // Exactly one request was made — the redirect target was never contacted.
    expect(adapter.requests, hasLength(1));
    expect(adapter.requests.single.uri.host, 'moodle.hs-anhalt.de');
  });

  test('a 5xx becomes serviceUnavailable', () async {
    final FakeHtmlAdapter adapter = FakeHtmlAdapter(
      (RequestOptions o) => const FakeHtmlResponse('', statusCode: 503),
    );
    await expectLater(
      clientWith(adapter).getSiteInfo('tok'),
      throwsA(const MoodleFailure(MoodleFailureKind.serviceUnavailable)),
    );
  });

  group('an empty HTTP 200 body is never an empty result', () {
    // Every whitelisted read function returns a JSON structure. A blank 200
    // is a broken answer, and reading it as "nothing there" used to replace
    // the cached announcements with an empty list (AGENTS §4).
    test('announcements', () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (RequestOptions o) => const FakeHtmlResponse(''),
      );
      await expectLater(
        clientWith(adapter).getAnnouncements(token: 'tok', courseId: 101),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('announcements when only the discussion call is blank', () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter((RequestOptions o) {
        final Map<String, dynamic> data = o.data as Map<String, dynamic>;
        if (data['wsfunction'] == 'mod_forum_get_forums_by_courses') {
          return const FakeHtmlResponse('[{"id":3001,"type":"news"}]');
        }
        return const FakeHtmlResponse('   ');
      });
      await expectLater(
        clientWith(adapter).getAnnouncements(token: 'tok', courseId: 101),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('assignments', () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (RequestOptions o) => const FakeHtmlResponse(''),
      );
      await expectLater(
        clientWith(adapter).getAssignments(token: 'tok', courseIds: <int>[1]),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('deadlines', () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (RequestOptions o) => const FakeHtmlResponse(''),
      );
      await expectLater(
        clientWith(adapter).getUpcomingDeadlines(token: 'tok'),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });
  });

  test(
    'a broken announcement answer keeps the cached course detail intact',
    () async {
      const MoodleAnnouncement cachedAnnouncement = MoodleAnnouncement(
        id: 8001,
        courseId: 1,
        subject: 'Willkommen',
        message: 'Demo-Ankündigung',
      );
      const MoodleAssignment cachedAssignment = MoodleAssignment(
        id: 9001,
        courseId: 1,
        name: 'Übungsblatt 1 Abgabe',
      );
      final InMemoryMoodleCacheStore cache = InMemoryMoodleCacheStore()
        ..courses = <MoodleCourse>[
          const MoodleCourse(id: 1, fullName: 'Beispielkurs Informatik'),
        ];
      cache.sections[1] = const <MoodleSection>[];
      cache.assignments[1] = const <MoodleAssignment>[cachedAssignment];
      cache.announcements[1] = const <MoodleAnnouncement>[cachedAnnouncement];
      final FakeHtmlAdapter adapter = FakeHtmlAdapter((RequestOptions o) {
        final Map<String, dynamic> data = o.data as Map<String, dynamic>;
        return switch (data['wsfunction']) {
          'core_course_get_contents' => const FakeHtmlResponse('[]'),
          'mod_assign_get_assignments' => const FakeHtmlResponse(
            '{"courses":[],"warnings":[]}',
          ),
          // A blank 200 from the forum list.
          _ => const FakeHtmlResponse(''),
        };
      });
      final MoodleRepositoryImpl repo = MoodleRepositoryImpl(
        apiClient: clientWith(adapter),
        tokenStore: InMemoryMoodleTokenStore()
          ..token = const MoodleToken(value: 'tok', userId: 7),
        cacheStore: cache,
      );

      await expectLater(
        repo.refreshCourseDetail(1),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
      expect(cache.announcements[1], <MoodleAnnouncement>[cachedAnnouncement]);
      expect(cache.assignments[1], <MoodleAssignment>[cachedAssignment]);
    },
  );

  test('rejects oversized Moodle REST responses and stops streaming', () async {
    final PacedBody body = PacedBody(chunks: 200); // ~12.5 MiB > 8 MiB cap
    final Dio dio = Dio()
      ..httpClientAdapter = PacedAdapter(
        (_) => body.response(200, 'application/json'),
      );
    final MoodleHttpClient client = MoodleHttpClient(dio: dio);

    await expectLater(
      client.getSiteInfo('tok'),
      throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
    );
    expect(await body.stoppedAfterRefusal(), isTrue);
  });

  test('maps raw mid-stream HttpException and SocketException to MoodleFailure without leaking URIs', () async {
    for (final Object rawError in <Object>[
      HttpException(
        'Connection closed while receiving data',
        uri: Uri.parse('https://moodle.hs-anhalt.de/secret-uri'),
      ),
      const SocketException('Broken pipe'),
    ]) {
      final Dio dio = Dio()
        ..httpClientAdapter = PacedAdapter(
          (_) => ResponseBody(
            Stream<Uint8List>.error(rawError),
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['application/json'],
            },
          ),
        );
      final MoodleHttpClient client = MoodleHttpClient(dio: dio);

      await expectLater(
        client.getSiteInfo('tok'),
        throwsA(const MoodleFailure(MoodleFailureKind.networkUnavailable)),
      );
    }
  });

  test('maps TlsException / HandshakeException to tlsOrHostRejected', () async {
    for (final DioExceptionType type in <DioExceptionType>[
      DioExceptionType.unknown,
      DioExceptionType.connectionError,
    ]) {
      final Dio dio = Dio()
        ..httpClientAdapter = _ThrowingAdapter(
          (RequestOptions options) => DioException(
            requestOptions: options,
            type: type,
            error: const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
          ),
        );
      final MoodleHttpClient client = MoodleHttpClient(dio: dio);

      await expectLater(
        client.getSiteInfo('tok'),
        throwsA(const MoodleFailure(MoodleFailureKind.tlsOrHostRejected)),
      );
    }
  });
}

class _ThrowingAdapter implements HttpClientAdapter {
  _ThrowingAdapter(this.buildError);

  final Object Function(RequestOptions options) buildError;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw buildError(options);

  @override
  void close({bool force = false}) {}
}
