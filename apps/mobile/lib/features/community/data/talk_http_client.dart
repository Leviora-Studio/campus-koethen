// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart';

import '../../../core/documents/app_document.dart';
import '../../../core/text/truncate.dart';
import '../../../core/time/unix_time.dart';
import '../../nextcloud/data/nextcloud_dav_gateway.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import '../../nextcloud/domain/nextcloud_entry.dart';
import '../../nextcloud/domain/nextcloud_failure.dart';
import '../../nextcloud/domain/nextcloud_gateway.dart';
import '../../nextcloud/domain/nextcloud_profile.dart';
import '../domain/community_flags.dart';
import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_message.dart';
import '../domain/talk_poll.dart';
import '../domain/talk_room.dart';
import '../domain/talk_tags.dart';
import '../domain/talk_user_search.dart';
import '../domain/talk_user_status.dart';
import 'talk_parsers.dart';

/// Sent with every request so the app password shows up recognisably under
/// "Devices & sessions" in Nextcloud. Login Flow v2 names the app password
/// after the user agent of the starting request.
///
/// ASCII only: dart:io sends a header's code units as raw bytes, and the
/// university's Nextcloud answers a Latin-1 "ö" with 500.
const String kTalkUserAgent = 'Campi Anhalt (Chats)';

const Duration kTalkConnectTimeout = Duration(seconds: 15);
const Duration kTalkReceiveTimeout = Duration(seconds: 30);

/// Talk long-polls for up to 30 s; the transport waits a little longer.
const Duration kTalkLongPollTimeout = Duration(seconds: 45);
const int kTalkLongPollSeconds = 30;

/// Upper bound of one JSON answer. Talk lists are far smaller.
const int _maxBodyBytes = 8 * 1024 * 1024;

/// Upper bound of an answer the client does not read, such as an error page.
/// Anything longer is cut off rather than taken in.
const int _maxDiscardedBytes = 64 * 1024;

/// Talk scales group pictures down; anything larger is not one.
const int _maxAvatarBytes = 4 * 1024 * 1024;

/// The Dio configuration of every Talk request: no redirects, no throwing
/// on status, the Talk user agent.
Dio talkDio() => Dio(
  BaseOptions(
    connectTimeout: kTalkConnectTimeout,
    sendTimeout: kTalkConnectTimeout,
    receiveTimeout: kTalkReceiveTimeout,
    followRedirects: false,
    maxRedirects: 0,
    validateStatus: (_) => true,
    headers: <String, Object?>{HttpHeaders.userAgentHeader: kTalkUserAgent},
  ),
);

/// Directory prefixes below the instance origin the Talk integration may call
/// (AGENTS.md §2). Every prefix ends with `/` so sibling path names cannot
/// slip past.
const List<String> _allowedPathPrefixes = <String>[
  '/ocs/v2.php/apps/spreed/api/v1/',
  '/ocs/v2.php/apps/spreed/api/v4/',
];

/// Paths allowed either exactly or with a `/` subpath boundary.
const List<String> _allowedSegmentPrefixes = <String>[
  '/ocs/v2.php/apps/notifications/api/v2/notifications',
];

/// Nextcloud `user_status`: the own status and the ready-made messages,
/// exactly — never the list of everyone's statuses or another person's.
const String _userStatus = '/ocs/v2.php/apps/user_status/api/v1';
const Set<String> _allowedExactPaths = <String>{
  // Exact, not prefixes: `cloud/user` would otherwise also admit
  // `cloud/users/{anyone}`, and `files_sharing/api/v1/shares/{id}` would
  // admit modifying or deleting unrelated shares.
  '/ocs/v2.php/cloud/capabilities',
  '/ocs/v2.php/cloud/user',
  '/ocs/v2.php/core/autocomplete/get',
  '/ocs/v2.php/apps/files_sharing/api/v1/shares',
  '$_userStatus/user_status',
  '$_userStatus/user_status/status',
  '$_userStatus/user_status/message',
  '$_userStatus/user_status/message/custom',
  '$_userStatus/user_status/message/predefined',
  '$_userStatus/predefined_statuses',
};

/// Whether [uri] is on the exact Talk origin and an allowed path.
///
/// WebDAV only when [ownUserId] names the connected account, and then only
/// below that account's own files (AGENTS.md §2): never another account's,
/// never the root itself, never another WebDAV tree. A check that names no
/// account, like every OCS call, allows no WebDAV at all.
bool talkAllows(Uri uri, {String? ownUserId}) {
  if (!const NextcloudProfile().allows(uri) || uri.fragment.isNotEmpty) {
    return false;
  }
  final List<String> segments = uri.pathSegments;
  if (segments.any(
    (String s) => s == '..' || s == '.' || s.contains('/') || s.contains('\\'),
  )) {
    return false;
  }
  return _allowedExactPaths.contains(uri.path) ||
      _allowedPathPrefixes.any(uri.path.startsWith) ||
      _allowedSegmentPrefixes.any(
        (String prefix) =>
            uri.path == prefix || uri.path.startsWith('$prefix/'),
      ) ||
      _isOwnFile(segments, ownUserId);
}

/// `/remote.php/dav/files/{ownUserId}/…`, compared segment by segment after
/// decoding: neither a longer name nor an encoded slash passes for the own.
bool _isOwnFile(List<String> segments, String? ownUserId) =>
    ownUserId != null &&
    ownUserId.isNotEmpty &&
    segments.length > 4 &&
    segments[0] == 'remote.php' &&
    segments[1] == 'dav' &&
    segments[2] == 'files' &&
    segments[3] == ownUserId &&
    segments.skip(4).every((String s) => s.isNotEmpty);

/// The one component that talks to Nextcloud Talk.
///
/// The policy is central and cannot be bypassed:
///  * only HTTPS on `cloud.hs-anhalt.de`, only allowed paths, checked before
///    every request;
///  * redirects are never followed — a `3xx` is refused, so the Basic
///    credentials can never be replayed elsewhere;
///  * `OCS-APIRequest: true`, `Accept: application/json`, a recognisable
///    user agent;
///  * no app password, poll token, full URL or response body ever reaches a
///    thrown error — only a [TalkFailure] classification.
class TalkHttpClient implements TalkApi {
  TalkHttpClient({Dio? dio, NextcloudGateway? files})
    : _dio = dio ?? talkDio() {
    _files =
        files ??
        NextcloudDavGateway(profile: const NextcloudProfile(), dio: _dio);
  }

  final Dio _dio;
  late final NextcloudGateway _files;

  static final Uri _base = NextcloudProfile.server;
  static const String _v1 = '/ocs/v2.php/apps/spreed/api/v1';
  static const String _v4 = '/ocs/v2.php/apps/spreed/api/v4';

  Uri _uri(String path, [Map<String, Object?> query = const {}]) {
    final Map<String, Object?> all = <String, Object?>{
      'format': 'json',
      ...query,
    };
    return _base.replace(
      path: path,
      queryParameters: <String, Object?>{
        for (final MapEntry<String, Object?> e in all.entries)
          if (e.value != null)
            e.key: e.value is List
                ? (e.value! as List<Object?>).map((Object? v) => '$v').toList()
                : '${e.value}',
      },
    );
  }

  static String _room(String token) {
    if (!isValidTalkToken(token)) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    return token;
  }

  Map<String, String> _headers(NextcloudCredential credential) {
    final String basic = base64.encode(
      utf8.encode('${credential.loginName}:${credential.appPassword}'),
    );
    return <String, String>{
      'OCS-APIRequest': 'true',
      HttpHeaders.acceptHeader: 'application/json',
      HttpHeaders.authorizationHeader: 'Basic $basic',
    };
  }

  /// Performs one OCS request and returns its `ocs.data`.
  Future<({Object? data, Headers headers, int status})> _ocs(
    NextcloudCredential credential,
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    FormData? form,
    Map<int, TalkFailureKind> statusFailures = const <int, TalkFailureKind>{},
    Set<int> emptyStatuses = const <int>{},
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) async {
    if (!talkAllows(uri)) {
      throw const TalkFailure(TalkFailureKind.tlsOrHostRejected);
    }
    _checkCredential(credential);
    final (Response<ResponseBody> response, CancelToken transfer) = await _send(
      uri,
      Options(
        method: method,
        contentType: body == null ? null : Headers.jsonContentType,
        receiveTimeout: receiveTimeout,
        headers: _headers(credential),
      ),
      data: form ?? (body == null ? null : jsonEncode(body)),
      cancelToken: cancelToken,
    );
    final int status = response.statusCode ?? 0;
    if (emptyStatuses.contains(status)) {
      await _discard(response, transfer);
      return (data: null, headers: response.headers, status: status);
    }
    final TalkFailureKind? special = statusFailures[status];
    if (special != null || status < 200 || status >= 300) {
      await _discard(response, transfer);
      if (special != null) throw TalkFailure(special);
      _checkStatus(status);
    }
    final Uint8List bytes = await _readCapped(
      response,
      transfer,
      _maxBodyBytes,
      const TalkFailure(TalkFailureKind.invalidResponse),
    );
    try {
      return (
        data: ocsData(jsonDecode(utf8.decode(bytes))),
        headers: response.headers,
        status: status,
      );
    } on TalkFailure {
      rethrow;
    } catch (_) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
  }

  /// Sends one request whose answer arrives as a stream.
  ///
  /// The answer is read by [_readCapped] or [_discard], never in full by Dio:
  /// a broken or hostile answer would otherwise fill the memory of the phone,
  /// or of the background isolate that fetches chat hints, before anything
  /// could measure it. The returned token stops the transfer; it follows
  /// [cancelToken], so the caller can still cancel.
  Future<(Response<ResponseBody>, CancelToken)> _send(
    Uri uri,
    Options options, {
    Object? data,
    CancelToken? cancelToken,
  }) async {
    final CancelToken transfer = CancelToken();
    if (cancelToken != null) {
      if (cancelToken.isCancelled) transfer.cancel();
      unawaited(
        cancelToken.whenCancel.then((_) {
          if (!transfer.isCancelled) transfer.cancel();
        }),
      );
    }
    try {
      final Response<ResponseBody> response = await _dio
          .requestUri<ResponseBody>(
            uri,
            data: data,
            cancelToken: transfer,
            options: options.copyWith(
              responseType: ResponseType.stream,
              followRedirects: false,
            ),
          );
      return (response, transfer);
    } on DioException catch (error) {
      throw _mapDio(error);
    }
  }

  /// Reads at most [max] bytes of [response]. A longer answer is refused
  /// with [tooLarge] while it is still arriving: Dio keeps reading a body it
  /// handed out until its request is canceled, so [transfer] is what stops
  /// the transfer.
  static Future<Uint8List> _readCapped(
    Response<ResponseBody> response,
    CancelToken transfer,
    int max,
    TalkFailure tooLarge,
  ) async {
    final ResponseBody? body = response.data;
    if (body == null) return Uint8List(0);
    final int? declared = int.tryParse(
      response.headers.value(Headers.contentLengthHeader)?.trim() ?? '',
    );
    final BytesBuilder bytes = BytesBuilder(copy: false);
    try {
      if (declared != null && declared > max) throw tooLarge;
      await for (final Uint8List chunk in body.stream) {
        if (bytes.length + chunk.length > max) throw tooLarge;
        bytes.add(chunk);
      }
    } on TalkFailure {
      transfer.cancel('refused');
      rethrow;
    } on DioException catch (error) {
      transfer.cancel('refused');
      throw _mapDio(error);
    } catch (error) {
      transfer.cancel('refused');
      throw TalkFailure(
        error is SocketException || error is HttpException
            ? TalkFailureKind.networkUnavailable
            : TalkFailureKind.unknown,
      );
    }
    return bytes.takeBytes();
  }

  /// Lets a short unread answer finish, so its connection can be used again,
  /// and cuts off a long one.
  static Future<void> _discard(
    Response<ResponseBody> response,
    CancelToken transfer,
  ) async {
    try {
      await _readCapped(
        response,
        transfer,
        _maxDiscardedBytes,
        const TalkFailure(TalkFailureKind.invalidResponse),
      );
    } on TalkFailure {
      // Nothing of it was needed.
    }
  }

  static void _checkCredential(NextcloudCredential credential) {
    if (credential.loginName.isEmpty || credential.appPassword.isEmpty) {
      throw const TalkFailure(TalkFailureKind.notConnected);
    }
  }

  static void _checkStatus(int status) {
    if (status >= 200 && status < 300) return;
    if (status >= 300 && status < 400) {
      throw const TalkFailure(TalkFailureKind.redirectRejected);
    }
    throw TalkFailure(switch (status) {
      401 => TalkFailureKind.sessionExpired,
      403 || 412 => TalkFailureKind.permissionDenied,
      404 => TalkFailureKind.notFound,
      409 => TalkFailureKind.conflict,
      413 => TalkFailureKind.tooLarge,
      429 => TalkFailureKind.rateLimited,
      >= 500 => TalkFailureKind.serviceUnavailable,
      _ => TalkFailureKind.invalidResponse,
    });
  }

  static TalkFailure _mapDio(DioException error) {
    if (error.error is TlsException) {
      return const TalkFailure(TalkFailureKind.tlsOrHostRejected);
    }
    return TalkFailure(switch (error.type) {
      DioExceptionType.cancel => TalkFailureKind.canceled,
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => TalkFailureKind.timeout,
      DioExceptionType.badCertificate => TalkFailureKind.tlsOrHostRejected,
      DioExceptionType.connectionError => TalkFailureKind.networkUnavailable,
      _ =>
        error.error is SocketException
            ? TalkFailureKind.networkUnavailable
            : TalkFailureKind.unknown,
    });
  }

  @override
  Future<TalkCapabilities> capabilities(NextcloudCredential credential) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('/ocs/v2.php/cloud/capabilities'),
    );
    return parseCapabilities(r.data);
  }

  @override
  Future<List<TalkRoom>> rooms(NextcloudCredential credential) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_v4/room', <String, Object?>{
        'noStatusUpdate': 1,
        // The other person's status in direct chats (user_status app).
        'includeStatus': true,
      }),
    );
    return parseRooms(r.data, selfUserId: credential.userId);
  }

  @override
  Future<List<TalkRoom>> listedRooms(
    NextcloudCredential credential, {
    String searchTerm = '',
  }) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_v4/listed-room', <String, Object?>{
        'searchTerm': truncateText(searchTerm, 200),
      }),
    );
    return parseRooms(r.data, selfUserId: credential.userId);
  }

  @override
  Future<TalkRoom> room(NextcloudCredential credential, String token) async {
    final r = await _ocs(credential, 'GET', _uri('$_v4/room/${_room(token)}'));
    return parseRoom(r.data, selfUserId: credential.userId);
  }

  @override
  Future<TalkRoom> join(NextcloudCredential credential, String token) async {
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v4/room/${_room(token)}/participants/active'),
      body: <String, Object?>{'force': true},
    );
    return parseRoom(r.data, selfUserId: credential.userId);
  }

  @override
  Future<void> leave(NextcloudCredential credential, String token) async {
    await _ocs(
      credential,
      'DELETE',
      _uri('$_v4/room/${_room(token)}/participants/self'),
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.lastModerator,
      },
    );
  }

  @override
  Future<TalkRoom> createOneToOne(
    NextcloudCredential credential,
    String userId,
  ) async {
    if (userId.isEmpty ||
        userId.length > 512 ||
        userId.toLowerCase() == credential.userId.toLowerCase()) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v4/room'),
      body: <String, Object?>{'roomType': 1, 'invite': userId},
    );
    if (r.status != 201 && r.status != 200) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    return parseRoom(r.data, selfUserId: credential.userId);
  }

  @override
  Future<void> setDefaultPermissions(
    NextcloudCredential credential,
    String token,
    int permissions,
  ) async {
    await _ocs(
      credential,
      'PUT',
      _uri('$_v4/room/${_room(token)}/permissions/default'),
      body: <String, Object?>{'permissions': permissions},
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.featureUnavailable,
      },
    );
  }

  @override
  Future<TalkRoom> setAvatar(
    NextcloudCredential credential,
    String token,
    Uint8List png,
  ) async {
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v1/room/${_room(token)}/avatar'),
      form: FormData.fromMap(<String, Object?>{
        'file': MultipartFile.fromBytes(
          png,
          filename: 'avatar.png',
          contentType: MediaType('image', 'png'),
        ),
      }),
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.invalidImage,
      },
    );
    return parseRoom(r.data, selfUserId: credential.userId);
  }

  @override
  Future<TalkRoom> deleteAvatar(
    NextcloudCredential credential,
    String token,
  ) async {
    final r = await _ocs(
      credential,
      'DELETE',
      _uri('$_v1/room/${_room(token)}/avatar'),
    );
    return parseRoom(r.data, selfUserId: credential.userId);
  }

  @override
  Future<Uint8List?> avatar(
    NextcloudCredential credential,
    String token,
  ) async {
    final Uri uri = _uri('$_v1/room/${_room(token)}/avatar');
    if (!talkAllows(uri)) {
      throw const TalkFailure(TalkFailureKind.tlsOrHostRejected);
    }
    _checkCredential(credential);
    final (Response<ResponseBody> response, CancelToken transfer) = await _send(
      uri,
      Options(
        method: 'GET',
        headers: <String, String>{
          ..._headers(credential),
          HttpHeaders.acceptHeader: 'image/png, image/jpeg',
        },
      ),
    );
    final int status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      await _discard(response, transfer);
      _checkStatus(status);
    }
    final Uint8List bytes = await _readCapped(
      response,
      transfer,
      _maxAvatarBytes,
      const TalkFailure(TalkFailureKind.tooLarge),
    );
    return _isRasterImage(bytes) ? bytes : null;
  }

  /// PNG or JPEG by signature; the declared content type is not trusted.
  static bool _isRasterImage(List<int> b) {
    const List<int> png = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    if (b.length >= png.length) {
      var isPng = true;
      for (var i = 0; i < png.length; i++) {
        if (b[i] != png[i]) {
          isPng = false;
          break;
        }
      }
      if (isPng) return true;
    }
    return b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;
  }

  @override
  Future<void> deleteRoom(NextcloudCredential credential, String token) async {
    await _ocs(
      credential,
      'DELETE',
      _uri('$_v4/room/${_room(token)}'),
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.permissionDenied,
      },
    );
  }

  @override
  Future<TalkRoom> createGroup(
    NextcloudCredential credential,
    String name,
  ) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 255) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v4/room'),
      body: <String, Object?>{'roomType': 2, 'roomName': trimmed},
    );
    if (r.status != 201 && r.status != 200) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    return parseRoom(r.data, selfUserId: credential.userId);
  }

  @override
  Future<void> setDescription(
    NextcloudCredential credential,
    String token,
    String description,
  ) async {
    await _ocs(
      credential,
      'PUT',
      _uri('$_v4/room/${_room(token)}/description'),
      body: <String, Object?>{'description': description},
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.descriptionTooLong,
      },
    );
  }

  @override
  Future<void> setListable(
    NextcloudCredential credential,
    String token,
    int scope,
  ) async {
    if (scope != 0 && scope != 1) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    await _ocs(
      credential,
      'PUT',
      _uri('$_v4/room/${_room(token)}/listable'),
      body: <String, Object?>{'scope': scope},
    );
  }

  @override
  Future<List<TalkParticipant>> participants(
    NextcloudCredential credential,
    String token,
  ) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_v4/room/${_room(token)}/participants'),
    );
    return parseParticipants(r.data);
  }

  @override
  Future<void> addParticipant(
    NextcloudCredential credential,
    String token,
    String userId,
  ) async {
    if (userId.isEmpty || userId.length > 512) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    await _ocs(
      credential,
      'POST',
      _uri('$_v4/room/${_room(token)}/participants'),
      body: <String, Object?>{'newParticipant': userId, 'source': 'users'},
    );
  }

  @override
  Future<void> promoteModerator(
    NextcloudCredential credential,
    String token,
    int attendeeId,
  ) async {
    await _ocs(
      credential,
      'POST',
      _uri('$_v4/room/${_room(token)}/moderators'),
      body: <String, Object?>{'attendeeId': attendeeId},
    );
  }

  @override
  Future<void> setNotificationLevel(
    NextcloudCredential credential,
    String token,
    TalkNotificationLevel level,
  ) async {
    await _ocs(
      credential,
      'POST',
      _uri('$_v4/room/${_room(token)}/notify'),
      body: <String, Object?>{'level': level.value},
    );
  }

  @override
  Future<void> setFavorite(
    NextcloudCredential credential,
    String token,
    bool favorite,
  ) async {
    await _ocs(
      credential,
      favorite ? 'POST' : 'DELETE',
      _uri('$_v4/room/${_room(token)}/favorite'),
    );
  }

  @override
  Future<void> setArchived(
    NextcloudCredential credential,
    String token,
    bool archived,
  ) async {
    await _ocs(
      credential,
      archived ? 'POST' : 'DELETE',
      _uri('$_v4/room/${_room(token)}/archive'),
    );
  }

  static String _tag(String id) => isValidTalkTagId(id)
      ? id
      : throw const TalkFailure(TalkFailureKind.invalidResponse);

  static String _tagName(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > kMaxTalkTagNameLength) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    return trimmed;
  }

  /// Talk answers 400 for a taken or invalid name and for the tag limit;
  /// the app checks both first, so this means its state was out of date.
  static const Map<int, TalkFailureKind> _tagFailures = <int, TalkFailureKind>{
    400: TalkFailureKind.conflict,
  };

  @override
  Future<List<TalkTag>> tags(NextcloudCredential credential) async {
    final r = await _ocs(credential, 'GET', _uri('$_v4/tags'));
    return parseTags(r.data);
  }

  @override
  Future<TalkTag> createTag(NextcloudCredential credential, String name) async {
    final String checked = _tagName(name);
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v4/tags'),
      body: <String, Object?>{'name': checked},
      statusFailures: _tagFailures,
    );
    return parseTag(r.data);
  }

  @override
  Future<TalkTag> renameTag(
    NextcloudCredential credential,
    String id,
    String name,
  ) async {
    final String checked = _tagName(name);
    final r = await _ocs(
      credential,
      'PUT',
      _uri('$_v4/tags/${_tag(id)}'),
      body: <String, Object?>{'name': checked},
      statusFailures: _tagFailures,
    );
    return parseTag(r.data);
  }

  @override
  Future<void> deleteTag(NextcloudCredential credential, String id) async {
    await _ocs(
      credential,
      'DELETE',
      _uri('$_v4/tags/${_tag(id)}'),
      statusFailures: _tagFailures,
    );
  }

  @override
  Future<List<TalkTag>> reorderTags(
    NextcloudCredential credential,
    List<String> orderedIds,
  ) async {
    final r = await _ocs(
      credential,
      'PUT',
      _uri('$_v4/tags/reorder'),
      body: <String, Object?>{
        'orderedIds': <String>[for (final String id in orderedIds) _tag(id)],
      },
    );
    return parseTags(r.data);
  }

  @override
  Future<TalkTag> setTagCollapsed(
    NextcloudCredential credential,
    String id,
    bool collapsed,
  ) async {
    final r = await _ocs(
      credential,
      'PUT',
      _uri('$_v4/tags/${_tag(id)}/collapsed'),
      body: <String, Object?>{'collapsed': collapsed},
    );
    return parseTag(r.data);
  }

  @override
  Future<TalkRoom> setRoomTags(
    NextcloudCredential credential,
    String token,
    List<String> tagIds,
  ) async {
    final List<String> ids = <String>[for (final String id in tagIds) _tag(id)];
    if (ids.length > kMaxTalkTagsPerConversation) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v4/room/${_room(token)}/tags'),
      body: <String, Object?>{'tagIds': ids},
    );
    return parseRoom(r.data, selfUserId: credential.userId);
  }

  @override
  Future<TalkChatPage> messages(
    NextcloudCredential credential,
    String token, {
    int? lastKnownMessageId,
    bool lookIntoFuture = false,
    int limit = 100,
    Future<void>? canceled,
  }) async {
    final CancelToken cancelToken = CancelToken();
    unawaited(canceled?.then((_) => cancelToken.cancel()));
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_v1/chat/${_room(token)}', <String, Object?>{
        'lookIntoFuture': lookIntoFuture ? 1 : 0,
        'limit': limit.clamp(1, 200),
        'lastKnownMessageId': lastKnownMessageId,
        'timeout': lookIntoFuture ? kTalkLongPollSeconds : null,
        'setReadMarker': 0,
        'markNotificationsAsRead': 0,
        'noStatusUpdate': 1,
      }),
      emptyStatuses: const <int>{304},
      receiveTimeout: lookIntoFuture ? kTalkLongPollTimeout : null,
      cancelToken: cancelToken,
    );
    if (r.status == 304) return TalkChatPage.empty;
    final ParsedChat parsed = parseChat(r.data, selfUserId: credential.userId);
    return TalkChatPage(
      messages: parsed.messages,
      updates: parsed.updates,
      entryCount: parsed.received,
      clearedBefore: parsed.clearedBefore,
      lastGiven: int.tryParse(r.headers.value('x-chat-last-given') ?? ''),
      lastCommonRead: int.tryParse(
        r.headers.value('x-chat-last-common-read') ?? '',
      ),
    );
  }

  @override
  Future<TalkMessage> send(
    NextcloudCredential credential,
    String token,
    String message, {
    int? replyTo,
    required String referenceId,
    bool silent = false,
  }) async {
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v1/chat/${_room(token)}'),
      body: <String, Object?>{
        'message': message,
        'referenceId': referenceId,
        'replyTo': ?replyTo,
        if (silent) 'silent': true,
      },
      statusFailures: const <int, TalkFailureKind>{
        403: TalkFailureKind.readOnly,
      },
    );
    return tryParseMessage(r.data, selfUserId: credential.userId) ??
        (throw const TalkFailure(TalkFailureKind.invalidResponse));
  }

  @override
  Future<TalkMessage> edit(
    NextcloudCredential credential,
    String token,
    int messageId,
    String message,
  ) async {
    final r = await _ocs(
      credential,
      'PUT',
      _uri('$_v1/chat/${_room(token)}/$messageId'),
      body: <String, Object?>{'message': message},
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.messageTooOld,
        405: TalkFailureKind.permissionDenied,
      },
    );
    return tryParseMessage(r.data, selfUserId: credential.userId) ??
        (throw const TalkFailure(TalkFailureKind.invalidResponse));
  }

  @override
  Future<void> delete(
    NextcloudCredential credential,
    String token,
    int messageId,
  ) async {
    await _ocs(
      credential,
      'DELETE',
      _uri('$_v1/chat/${_room(token)}/$messageId'),
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.messageTooOld,
        405: TalkFailureKind.permissionDenied,
      },
    );
  }

  @override
  Future<void> setReadMarker(
    NextcloudCredential credential,
    String token,
    int messageId,
  ) async {
    await _ocs(
      credential,
      'POST',
      _uri('$_v1/chat/${_room(token)}/read'),
      body: <String, Object?>{'lastReadMessage': messageId},
    );
  }

  @override
  Future<List<TalkUserSuggestion>> mentionSuggestions(
    NextcloudCredential credential,
    String token,
    String search,
  ) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_v1/chat/${_room(token)}/mentions', <String, Object?>{
        'search': search,
        'limit': 10,
      }),
    );
    return parseSuggestions(r.data);
  }

  @override
  Future<List<TalkUserSuggestion>> searchUsers(
    NextcloudCredential credential,
    String search,
  ) async {
    final List<String> terms = userSearchTerms(search);
    if (terms.isEmpty) return const <TalkUserSuggestion>[];
    // The whole text and each word: some address books match one word at a
    // time, so "Lisa Meier" alone finds nobody stored as "Meier, Lisa". Keep
    // successful term lookups if another fails transiently, but never hide
    // authentication/TLS failures or total failure.
    final List<({List<TalkUserSuggestion>? hits, Object? error})> outcomes =
        await Future.wait(
          terms.map((String term) async {
            try {
              final r = await _ocs(
                credential,
                'GET',
                _uri('/ocs/v2.php/core/autocomplete/get', <String, Object?>{
                  'search': truncateText(term, 100),
                  'itemType': 'call',
                  'itemId': 'new',
                  'shareTypes[]': <int>[0],
                  // Nextcloud sorts its hits alphabetically and cuts them off
                  // there; asking for more lets the ranking below find the
                  // names that match.
                  'limit': 30,
                }),
              );
              return (hits: parseSuggestions(r.data), error: null);
            } catch (error) {
              return (hits: null, error: error);
            }
          }),
        );
    for (final outcome in outcomes) {
      final Object? error = outcome.error;
      if (error is TalkFailure &&
          (error.kind == TalkFailureKind.notConnected ||
              error.kind == TalkFailureKind.sessionExpired ||
              error.kind == TalkFailureKind.tlsOrHostRejected)) {
        throw error;
      }
    }
    final List<List<TalkUserSuggestion>> pages = <List<TalkUserSuggestion>>[
      for (final outcome in outcomes) ?outcome.hits,
    ];
    if (pages.isEmpty) {
      throw outcomes.first.error!;
    }
    final Set<String> seen = <String>{credential.userId.toLowerCase()};
    return rankUserSuggestions(terms.first, <TalkUserSuggestion>[
      for (final List<TalkUserSuggestion> page in pages)
        for (final TalkUserSuggestion s in page)
          if (seen.add(s.id.toLowerCase())) s,
    ]);
  }

  static TalkPoll _pollOf(Object? data, NextcloudCredential credential) =>
      tryParsePoll(data, selfUserId: credential.userId) ??
      (throw const TalkFailure(TalkFailureKind.invalidResponse));

  @override
  Future<TalkPoll> createPoll(
    NextcloudCredential credential,
    String token, {
    required String question,
    required List<String> options,
    required bool hiddenResults,
    required bool multipleChoice,
  }) async {
    final String q = question.trim();
    final List<String> answers = <String>[
      for (final String o in options)
        if (o.trim().isNotEmpty) o.trim(),
    ];
    if (q.isEmpty ||
        q.length > kMaxPollQuestionLength ||
        answers.length < 2 ||
        answers.length > kMaxPollOptions ||
        answers.any((String a) => a.length > kMaxPollOptionLength)) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v1/poll/${_room(token)}'),
      body: <String, Object?>{
        'question': q,
        'options': answers,
        'resultMode': hiddenResults ? 1 : 0,
        'maxVotes': multipleChoice ? 0 : 1,
      },
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.featureUnavailable,
        403: TalkFailureKind.readOnly,
      },
    );
    return _pollOf(r.data, credential);
  }

  @override
  Future<TalkPoll> poll(
    NextcloudCredential credential,
    String token,
    int id,
  ) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_v1/poll/${_room(token)}/${_pollId(id)}'),
    );
    return _pollOf(r.data, credential);
  }

  @override
  Future<TalkPoll> votePoll(
    NextcloudCredential credential,
    String token,
    int id,
    List<int> optionIds,
  ) async {
    if (optionIds.isEmpty || optionIds.any((int o) => o < 0)) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'POST',
      _uri('$_v1/poll/${_room(token)}/${_pollId(id)}'),
      body: <String, Object?>{'optionIds': optionIds},
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.conflict,
      },
    );
    return _pollOf(r.data, credential);
  }

  @override
  Future<TalkPoll> closePoll(
    NextcloudCredential credential,
    String token,
    int id,
  ) async {
    final r = await _ocs(
      credential,
      'DELETE',
      _uri('$_v1/poll/${_room(token)}/${_pollId(id)}'),
      statusFailures: const <int, TalkFailureKind>{
        400: TalkFailureKind.conflict,
      },
    );
    return _pollOf(r.data, credential);
  }

  static int _pollId(int id) =>
      id > 0 ? id : throw const TalkFailure(TalkFailureKind.invalidResponse);

  @override
  Future<void> react(
    NextcloudCredential credential,
    String token,
    int messageId,
    String reaction, {
    required bool add,
  }) async {
    if (reaction.isEmpty || reaction.length > 32) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    await _ocs(
      credential,
      add ? 'POST' : 'DELETE',
      _uri('$_v1/reaction/${_room(token)}/$messageId'),
      body: <String, Object?>{'reaction': reaction},
    );
  }

  Uri _reminderUri(String token, int messageId) =>
      _uri('$_v1/chat/${_room(token)}/$messageId/reminder');

  @override
  Future<DateTime?> reminder(
    NextcloudCredential credential,
    String token,
    int messageId,
  ) async {
    final r = await _ocs(
      credential,
      'GET',
      _reminderUri(token, messageId),
      emptyStatuses: const <int>{404},
    );
    if (r.status == 404) return null;
    final Object? data = r.data;
    final Object? seconds = data is Map<String, Object?>
        ? data['timestamp']
        : null;
    final DateTime? remindAt = seconds is int && seconds > 0
        ? dateTimeFromUnixSeconds(seconds, isUtc: true)
        : null;
    if (remindAt == null) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    return remindAt;
  }

  @override
  Future<void> setReminder(
    NextcloudCredential credential,
    String token,
    int messageId,
    DateTime at,
  ) async {
    await _ocs(
      credential,
      'POST',
      _reminderUri(token, messageId),
      body: <String, Object?>{
        'timestamp': at.toUtc().millisecondsSinceEpoch ~/ 1000,
      },
    );
  }

  @override
  Future<void> deleteReminder(
    NextcloudCredential credential,
    String token,
    int messageId,
  ) async {
    await _ocs(credential, 'DELETE', _reminderUri(token, messageId));
  }

  @override
  Future<Map<String, List<TalkReactor>>> reactionDetails(
    NextcloudCredential credential,
    String token,
    int messageId,
  ) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_v1/reaction/${_room(token)}/$messageId'),
    );
    return parseReactionDetails(r.data, selfUserId: credential.userId) ??
        (throw const TalkFailure(TalkFailureKind.invalidResponse));
  }

  @override
  Future<void> shareFile(
    NextcloudCredential credential,
    String token,
    TalkUploadFile file, {
    required String folder,
    bool voiceMessage = false,
  }) async {
    _room(token);
    if (!isValidTalkAttachmentsFolder(folder)) {
      throw const TalkFailure(TalkFailureKind.tlsOrHostRejected);
    }
    final String name = file.filename;
    String? uploaded;
    for (var attempt = 0; attempt < 5 && uploaded == null; attempt++) {
      final String candidate = attempt == 0
          ? name
          : _numbered(name, attempt + 1);
      try {
        await _upload(credential, folder, candidate, file);
        uploaded = candidate;
      } on NextcloudFailure catch (failure) {
        if (failure.kind != NextcloudFailureKind.alreadyExists) {
          throw _fromFiles(failure);
        }
      }
    }
    if (uploaded == null) throw const TalkFailure(TalkFailureKind.conflict);
    await _ocs(
      credential,
      'POST',
      _uri('/ocs/v2.php/apps/files_sharing/api/v1/shares'),
      body: <String, Object?>{
        'shareType': 10,
        'shareWith': token,
        'path': '$folder/$uploaded',
        'referenceId': _referenceId(),
        if (voiceMessage)
          'talkMetaData': jsonEncode(<String, String>{
            'messageType': 'voice-message',
          }),
      },
    );
  }

  Future<void> _upload(
    NextcloudCredential credential,
    String folder,
    String filename,
    TalkUploadFile file,
  ) async {
    final NextcloudUploadFile upload = NextcloudUploadFile(
      filename: filename,
      mediaType: file.mediaType,
      length: file.length,
      openRead: file.openRead,
    );
    try {
      await _files.uploadFile(credential, directoryPath: folder, file: upload);
    } on NextcloudFailure catch (failure) {
      if (failure.kind != NextcloudFailureKind.uploadFailed) rethrow;
      // A missing attachment folder answers 409; create it once and retry.
      await _createFolder(credential, folder);
      await _files.uploadFile(credential, directoryPath: folder, file: upload);
    }
  }

  Future<void> _createFolder(
    NextcloudCredential credential,
    String folder,
  ) async {
    final Uri uri;
    try {
      uri = const NextcloudProfile().davUri(
        userId: credential.userId,
        path: folder,
      );
    } on ArgumentError {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    if (!talkAllows(uri, ownUserId: credential.userId)) {
      throw const TalkFailure(TalkFailureKind.tlsOrHostRejected);
    }
    final (Response<ResponseBody> response, CancelToken transfer) = await _send(
      uri,
      Options(method: 'MKCOL', headers: _headers(credential)),
    );
    await _discard(response, transfer);
    final int status = response.statusCode ?? 0;
    // 405: the folder exists already.
    if (status != 201 && status != 405) _checkStatus(status);
  }

  static String _numbered(String name, int n) {
    final int dot = name.lastIndexOf('.');
    return dot > 0
        ? '${name.substring(0, dot)} ($n)${name.substring(dot)}'
        : '$name ($n)';
  }

  @override
  Future<AppDocument> downloadFile(
    NextcloudCredential credential,
    TalkSharedFile file,
  ) async {
    try {
      return await _files.downloadFile(
        credential,
        NextcloudEntry(
          path: file.path,
          name: file.name,
          isDirectory: false,
          sizeBytes: file.sizeBytes,
          mediaType: file.mediaType,
        ),
      );
    } on NextcloudFailure catch (failure) {
      throw _fromFiles(failure);
    }
  }

  static TalkFailure _fromFiles(
    NextcloudFailure failure,
  ) => TalkFailure(switch (failure.kind) {
    NextcloudFailureKind.fileTooLarge => TalkFailureKind.tooLarge,
    NextcloudFailureKind.networkUnavailable =>
      TalkFailureKind.networkUnavailable,
    NextcloudFailureKind.timeout => TalkFailureKind.timeout,
    NextcloudFailureKind.tlsOrHostRejected => TalkFailureKind.tlsOrHostRejected,
    NextcloudFailureKind.permissionDenied => TalkFailureKind.permissionDenied,
    NextcloudFailureKind.alreadyExists => TalkFailureKind.conflict,
    NextcloudFailureKind.invalidFileName ||
    NextcloudFailureKind.invalidResponse => TalkFailureKind.invalidResponse,
    NextcloudFailureKind.canceled => TalkFailureKind.canceled,
    _ => TalkFailureKind.serviceUnavailable,
  });

  @override
  Future<List<TalkNotification>> notifications(
    NextcloudCredential credential,
  ) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('/ocs/v2.php/apps/notifications/api/v2/notifications'),
      emptyStatuses: const <int>{204},
    );
    if (r.status == 204) return const <TalkNotification>[];
    return parseNotifications(r.data);
  }

  @override
  Future<TalkUserStatus> ownStatus(NextcloudCredential credential) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_userStatus/user_status'),
      emptyStatuses: const <int>{404},
    );
    if (r.status == 404) return TalkUserStatus.none;
    return parseUserStatus(r.data);
  }

  @override
  Future<TalkUserStatus> setPresence(
    NextcloudCredential credential,
    TalkPresence presence,
  ) async {
    if (!presence.isChoosable) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'PUT',
      _uri('$_userStatus/user_status/status'),
      body: <String, Object?>{'statusType': presence.value},
    );
    return parseUserStatus(r.data);
  }

  @override
  Future<TalkUserStatus> setStatusMessage(
    NextcloudCredential credential, {
    required String message,
    String icon = '',
    DateTime? clearAt,
  }) async {
    final String text = message.trim();
    if (!isValidStatusMessage(text)) {
      throw const TalkFailure(TalkFailureKind.descriptionTooLong);
    }
    if (!isValidStatusIcon(icon)) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'PUT',
      _uri('$_userStatus/user_status/message/custom'),
      body: <String, Object?>{
        'statusIcon': icon.isEmpty ? null : icon,
        'message': text,
        'clearAt': _seconds(clearAt),
      },
    );
    return parseUserStatus(r.data);
  }

  @override
  Future<TalkUserStatus> setPredefinedStatus(
    NextcloudCredential credential,
    String id, {
    DateTime? clearAt,
  }) async {
    if (!isValidPredefinedStatusId(id)) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final r = await _ocs(
      credential,
      'PUT',
      _uri('$_userStatus/user_status/message/predefined'),
      body: <String, Object?>{'messageId': id, 'clearAt': _seconds(clearAt)},
    );
    return parseUserStatus(r.data);
  }

  @override
  Future<void> clearStatusMessage(NextcloudCredential credential) async {
    await _ocs(credential, 'DELETE', _uri('$_userStatus/user_status/message'));
  }

  @override
  Future<List<TalkPredefinedStatus>> predefinedStatuses(
    NextcloudCredential credential,
  ) async {
    final r = await _ocs(
      credential,
      'GET',
      _uri('$_userStatus/predefined_statuses'),
    );
    return parsePredefinedStatuses(r.data);
  }

  static int? _seconds(DateTime? at) =>
      at == null ? null : at.toUtc().millisecondsSinceEpoch ~/ 1000;
}

String _referenceId() {
  final Random random = Random.secure();
  return List<String>.generate(
    32,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// A random 64-hex-character reference id, as Talk recommends.
String newTalkReferenceId() => _referenceId();
