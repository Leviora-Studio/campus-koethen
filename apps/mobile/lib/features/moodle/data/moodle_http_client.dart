// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io' show TlsException;

import 'package:dio/dio.dart';

import '../../../core/isolates/run_isolated.dart';
import '../../../core/network/bounded_response.dart';

import '../domain/moodle_account.dart';
import '../domain/moodle_announcement.dart';
import '../domain/moodle_api_client.dart';
import '../domain/moodle_assignment.dart';
import '../domain/moodle_content.dart';
import '../domain/moodle_course.dart';
import '../domain/moodle_deadline.dart';
import '../domain/moodle_failure.dart';
import '../domain/moodle_forum.dart';
import '../domain/moodle_profile.dart';
import 'moodle_parsers.dart';

/// Transport limits shared by every request to Moodle, file downloads included.
const Duration kMoodleConnectTimeout = Duration(seconds: 20);
const Duration kMoodleSendTimeout = Duration(seconds: 20);

/// The longest silence tolerated while waiting for a response — or, for a
/// streamed download, for its next chunk. Dio treats it as an idle timeout.
const Duration kMoodleReceiveTimeout = Duration(seconds: 30);

/// How long reading one answer into the app's own types may take, in the
/// background. A large course is read in a fraction of a second even on a
/// slow phone.
const Duration kMoodleParseTimeLimit = Duration(seconds: 20);

/// The one component that talks to Moodle over the network.
///
/// The security policy here is central and non-bypassable:
///  * every request goes only to HTTPS on `moodle.hs-anhalt.de` — enforced with
///    [MoodleProfile.allows] before the request leaves;
///  * the token travels in the POST body, never in a query string;
///  * redirects are never followed — a 3xx (which could point at another host)
///    is refused so the token can never be replayed elsewhere;
///  * Moodle errors delivered as HTTP 200 with an `exception` envelope are
///    detected and mapped to a classified failure;
///  * no token, password, full URL or full response body ever reaches a thrown
///    error — only a [MoodleFailure] classification.
class MoodleHttpClient implements MoodleApiClient {
  MoodleHttpClient({
    Dio? dio,
    this.profile = const MoodleProfile(),
    this.parseTimeLimit = kMoodleParseTimeLimit,
  }) : _dio = dio ?? _defaultDio();

  final Dio _dio;
  final MoodleProfile profile;

  /// How long reading one answer may take ([kMoodleParseTimeLimit]).
  final Duration parseTimeLimit;

  @override
  Future<int> replyToForumPost({
    required String token,
    required int postId,
    required int discussionId,
    required String subject,
    required String message,
  }) async {
    if (postId <= 0 ||
        discussionId <= 0 ||
        subject.trim().isEmpty ||
        subject.length > 255 ||
        message.trim().isEmpty ||
        message.length > 50000) {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
    final Object? answer = await _rest(token, 'mod_forum_add_discussion_post', {
      'postid': '$postId',
      'subject': subject.trim(),
      'message': message,
      'messageformat': '2',
      'options[0][name]': 'discussionsubscribe',
      'options[0][value]': '0',
    });
    return _readWith(answer, (
      postId: postId,
      discussionId: discussionId,
    ), _replyPostIdOf);
  }

  @override
  Future<List<MoodleForumDiscussion>> getForumDiscussions({
    required String token,
    required int forumId,
    required int page,
  }) async {
    if (forumId <= 0 || page < 0) {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
    final Object? answer = await _rest(
      token,
      'mod_forum_get_forum_discussions',
      {'forumid': '$forumId', 'page': '$page', 'perpage': '25'},
    );
    return _read(answer, parseForumDiscussions);
  }

  @override
  Future<List<MoodleForumPost>> getForumPosts({
    required String token,
    required int courseId,
    required int forumId,
    required int discussionId,
  }) async {
    if (courseId <= 0 || forumId <= 0 || discussionId <= 0) {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
    final Object? answer = await _rest(
      token,
      'mod_forum_get_discussion_posts',
      {
        'discussionid': '$discussionId',
        'sortby': 'created',
        'sortdirection': 'ASC',
        'includeinlineattachments': '0',
      },
    );
    return _readWith(answer, (
      courseId: courseId,
      forumId: forumId,
      discussionId: discussionId,
    ), _forumPostsOf);
  }

  static const int _maxResponseBytes = 8 * 1024 * 1024;

  static Dio _defaultDio() {
    return Dio(
      BaseOptions(
        // Everything is handled manually so the token can never be replayed to
        // a redirect target and non-2xx never throws before we classify it.
        followRedirects: false,
        validateStatus: (_) => true,
        connectTimeout: kMoodleConnectTimeout,
        receiveTimeout: kMoodleReceiveTimeout,
        sendTimeout: kMoodleSendTimeout,
        responseType: ResponseType.stream,
      ),
    );
  }

  @override
  Future<String> requestToken({
    required String username,
    required String password,
  }) async {
    final Object? answer = await _postForm(profile.tokenUrl, <String, String>{
      'username': username,
      'password': password,
      'service': profile.service,
    });
    return _read(answer, parseToken);
  }

  @override
  Future<MoodleSiteInfo> getSiteInfo(String token) async {
    final Object? answer = await _rest(token, 'core_webservice_get_site_info');
    return _read(answer, parseSiteInfo);
  }

  @override
  Future<List<MoodleCourse>> getCourses({required String token}) async {
    final Object? answer = await _rest(
      token,
      'core_course_get_enrolled_courses_by_timeline_classification',
      <String, String>{'classification': 'inprogress'},
    );
    return _read(answer, parseCourses);
  }

  @override
  Future<List<MoodleSection>> getCourseContents({
    required String token,
    required int courseId,
  }) async {
    final Object? answer = await _rest(
      token,
      'core_course_get_contents',
      <String, String>{'courseid': '$courseId'},
    );
    return _read(answer, parseSections);
  }

  @override
  Future<String> getCoursePage({
    required String token,
    required int courseId,
    required int moduleId,
    required int instanceId,
  }) async {
    if (courseId <= 0 || moduleId <= 0 || instanceId <= 0) {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
    final Object? answer = await _rest(
      token,
      'mod_page_get_pages_by_courses',
      <String, String>{'courseids[0]': '$courseId'},
    );
    return _readWith(answer, (
      courseId: courseId,
      moduleId: moduleId,
      instanceId: instanceId,
    ), _coursePageOf);
  }

  @override
  Future<List<MoodleAssignment>> getAssignments({
    required String token,
    required List<int> courseIds,
  }) async {
    final Map<String, String> params = <String, String>{};
    for (int i = 0; i < courseIds.length; i++) {
      params['courseids[$i]'] = '${courseIds[i]}';
    }
    final Object? answer = await _rest(
      token,
      'mod_assign_get_assignments',
      params,
    );
    return _read(answer, parseAssignments);
  }

  @override
  Future<MoodleSubmissionStatus> getSubmissionStatus({
    required String token,
    required int assignmentId,
  }) async {
    final Object? answer = await _rest(
      token,
      'mod_assign_get_submission_status',
      <String, String>{'assignid': '$assignmentId'},
    );
    return _read(answer, parseSubmissionStatus);
  }

  @override
  Future<List<MoodleAnnouncement>> getAnnouncements({
    required String token,
    required int courseId,
  }) async {
    final Object? forums = await _rest(
      token,
      'mod_forum_get_forums_by_courses',
      <String, String>{'courseids[0]': '$courseId'},
    );
    final List<int> newsForumIds = await _read(forums, parseNewsForumIds);
    final List<MoodleAnnouncement> out = <MoodleAnnouncement>[];
    for (final int forumId in newsForumIds) {
      final Object? discussions = await _rest(
        token,
        'mod_forum_get_forum_discussions',
        <String, String>{'forumid': '$forumId'},
      );
      out.addAll(await _readWith(discussions, courseId, _discussionsOf));
    }
    return out;
  }

  @override
  Future<List<MoodleDeadline>> getUpcomingDeadlines({
    required String token,
    DateTime? from,
    int limit = 50,
  }) async {
    final int fromSeconds =
        (from ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final Object? answer = await _rest(
      token,
      'core_calendar_get_action_events_by_timesort',
      <String, String>{
        'timesortfrom': '$fromSeconds',
        'limitnum': '$limit',
        'limittononsuspendedevents': '1',
      },
    );
    return _read(answer, parseDeadlines);
  }

  /// [answer] — the body of a response from Moodle, as it arrived — decoded
  /// and read by [parse] in a background isolate ([runIsolated]), or a
  /// [MoodleFailure] when that takes longer than [parseTimeLimit].
  ///
  /// Everything about an answer is read there, from the JSON on: anyone in
  /// a course can grow an answer, and course editors write the HTML in
  /// descriptions, intros and posts, every field of which is reduced to text
  /// while it is read — at worst a twentieth of a second each, several times
  /// that on a phone, for as many fields as a course has. On the app's own
  /// isolate that froze it for the whole sync. A failure Moodle reports in
  /// the answer is thrown here as it was classified there.
  Future<R> _read<R>(Object? answer, R Function(Object? json) parse) =>
      _inBackground(_decodeThen<R>, (answer: answer, parse: parse));

  /// [_read] for a [parse] that also needs what the request asked for.
  Future<R> _readWith<A, R>(
    Object? answer,
    A request,
    R Function(Object? json, A request) parse,
  ) => _inBackground(_decodeThenWith<A, R>, (
    answer: answer,
    request: request,
    parse: parse,
  ));

  Future<R> _inBackground<A, R>(R Function(A) work, A argument) async {
    try {
      return await runIsolated(work, argument, timeLimit: parseTimeLimit);
    } on IsolatedWorkFailed {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
  }

  // -------------------------------------------------------------------------
  // Transport
  // -------------------------------------------------------------------------

  Future<Object?> _rest(
    String token,
    String wsFunction, [
    Map<String, String> params = const <String, String>{},
  ]) {
    final Map<String, String> body = <String, String>{
      'wstoken': token,
      'wsfunction': wsFunction,
      'moodlewsrestformat': 'json',
      ...params,
    };
    return _postForm(profile.restUrl, body);
  }

  Future<Object?> _postForm(String url, Map<String, String> body) async {
    final Uri uri = Uri.parse(url);
    // Defence in depth: never send anything anywhere but the pinned host.
    if (!profile.allows(uri)) {
      throw const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
    }

    final CancelToken cancelToken = CancelToken();
    late final Response<ResponseBody> response;
    try {
      response = await _dio.postUri<ResponseBody>(
        uri,
        data: body,
        // The policy is pinned per-request so it holds even if the injected
        // Dio was built without our base options: never auto-follow a redirect
        // (it could carry the token to another host) and classify every status
        // ourselves instead of letting Dio throw first.
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      throw _mapDioException(e);
    }

    final int status = response.statusCode ?? 0;

    // A redirect could point at another host — never follow it with the token.
    if (status >= 300 && status < 400) {
      cancelToken.cancel('redirect');
      throw const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
    }
    if (status == 401 || status == 403) {
      cancelToken.cancel('refused');
      throw const MoodleFailure(MoodleFailureKind.permissionDenied);
    }
    if (status >= 500) {
      cancelToken.cancel('refused');
      throw const MoodleFailure(MoodleFailureKind.serviceUnavailable);
    }
    if (status < 200 || status >= 300) {
      cancelToken.cancel('refused');
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }

    // Read up to [_maxResponseBytes] before handing off to background JSON decode.
    try {
      return await readBoundedTextResponse(
        response,
        cancelToken,
        maxBytes: _maxResponseBytes,
      );
    } on ResponseTooLargeException {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    } on DioException catch (e) {
      throw _mapDioException(e);
    } catch (_) {
      throw const MoodleFailure(MoodleFailureKind.networkUnavailable);
    }
  }

  MoodleFailure _mapDioException(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const MoodleFailure(MoodleFailureKind.timeout);
      case DioExceptionType.badCertificate:
        return const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
      case DioExceptionType.connectionError:
        if (e.error is TlsException) {
          return const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
        }
        return const MoodleFailure(MoodleFailureKind.networkUnavailable);
      case DioExceptionType.cancel:
        return const MoodleFailure(MoodleFailureKind.downloadFailed);
      case DioExceptionType.badResponse:
        return const MoodleFailure(MoodleFailureKind.invalidResponse);
      case DioExceptionType.unknown:
        if (e.error is TlsException) {
          return const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
        }
        return const MoodleFailure(MoodleFailureKind.networkUnavailable);
    }
  }
}

// Top-level, so that nothing but the answer goes to the isolate with them.

R _decodeThen<R>(({Object? answer, R Function(Object? json) parse}) work) =>
    work.parse(_decodedAnswer(work.answer));

R _decodeThenWith<A, R>(
  ({Object? answer, A request, R Function(Object? json, A request) parse}) work,
) => work.parse(_decodedAnswer(work.answer), work.request);

/// The JSON of an answer, or the [MoodleFailure] it stands for.
Object? _decodedAnswer(Object? data) {
  // Every whitelisted function answers with a JSON structure. A missing or
  // blank 200 body is therefore a broken answer, never an empty result —
  // reading it as one let it replace good cached data (AGENTS §4).
  if (data == null) {
    throw const MoodleFailure(MoodleFailureKind.invalidResponse);
  }
  Object? json = data;
  if (data is String) {
    if (data.trim().isEmpty) {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
    try {
      json = jsonDecode(data);
    } on FormatException {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
  }
  // Moodle delivers many errors as HTTP 200 with an exception envelope.
  final MoodleFailure? exception = moodleExceptionOf(json);
  if (exception != null) throw exception;
  return json;
}

List<MoodleForumPost> _forumPostsOf(
  Object? json,
  ({int courseId, int forumId, int discussionId}) request,
) => parseForumPosts(
  json,
  courseId: request.courseId,
  forumId: request.forumId,
  discussionId: request.discussionId,
);

List<MoodleAnnouncement> _discussionsOf(Object? json, int courseId) =>
    parseDiscussions(json, courseId: courseId);

String _coursePageOf(
  Object? json,
  ({int courseId, int moduleId, int instanceId}) request,
) => parseCoursePage(
  json,
  courseId: request.courseId,
  moduleId: request.moduleId,
  instanceId: request.instanceId,
);

/// The id of the post Moodle created as a reply to `postId` in
/// `discussionId` — any other answer is refused.
int _replyPostIdOf(Object? json, ({int postId, int discussionId}) request) {
  if (json is! Map ||
      json['postid'] is! int ||
      (json['postid'] as int) <= 0 ||
      json['warnings'] is! List ||
      (json['warnings'] as List).isNotEmpty ||
      json['post'] is! Map) {
    throw const MoodleFailure(MoodleFailureKind.invalidResponse);
  }
  final Map<Object?, Object?> post = json['post'] as Map;
  if (post['id'] != json['postid'] ||
      post['parentid'] != request.postId ||
      post['discussionid'] != request.discussionId) {
    throw const MoodleFailure(MoodleFailureKind.invalidResponse);
  }
  return json['postid'] as int;
}
