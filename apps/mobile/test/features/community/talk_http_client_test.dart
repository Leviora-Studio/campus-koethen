// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/features/community/data/talk_http_client.dart';
import 'package:campus_koethen/features/community/data/talk_parsers.dart'
    show parseCapabilities;
import 'package:campus_koethen/features/community/domain/talk_api.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_poll.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_tags.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/paced_body.dart';

// Synthetic demo credential — never a real account.
const NextcloudCredential _credential = NextcloudCredential(
  server: 'https://cloud.hs-anhalt.de',
  loginName: 'demo-student',
  userId: 'demo-student',
  appPassword: 'demo-app-password-xyz',
);

/// The 8-byte PNG signature plus padding: enough for the type check.
final Uint8List _png = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, //
]);

Map<String, Object?> _ocs(Object? data, {int statuscode = 200}) =>
    <String, Object?>{
      'ocs': <String, Object?>{
        'meta': <String, Object?>{'status': 'ok', 'statuscode': statuscode},
        'data': data,
      },
    };

Map<String, Object?> _roomJson(
  String token,
  String name, {
  int type = 2,
  String description = '',
  int listable = 1,
}) => <String, Object?>{
  'id': 1,
  'token': token,
  'type': type,
  'name': name,
  'displayName': name,
  'description': description,
  'listable': listable,
  'participantType': 3,
  'readOnly': 0,
  'unreadMessages': 2,
  'unreadMention': false,
  'lastActivity': 1764936000,
  'isFavorite': true,
  'notificationLevel': 2,
  'permissions': 254,
};

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final FutureOr<_Reply> Function(RequestOptions request) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final _Reply reply = await handler(options);
    return ResponseBody.fromBytes(
      reply.bytes ?? utf8.encode(reply.body),
      reply.status,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
        ...reply.headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Reply {
  _Reply(Object? json, {this.status = 200, this.headers = const {}})
    : body = json is String ? json : jsonEncode(json),
      bytes = null;

  _Reply.bytes(Uint8List this.bytes, {required String contentType})
    : body = '',
      status = 200,
      headers = <String, List<String>>{
        'content-type': <String>[contentType],
      };

  final String body;
  final Uint8List? bytes;
  final int status;
  final Map<String, List<String>> headers;
}

(TalkHttpClient, _Adapter) _client(
  FutureOr<_Reply> Function(RequestOptions) h,
) {
  final _Adapter adapter = _Adapter(h);
  final Dio dio = talkDio()..httpClientAdapter = adapter;
  return (TalkHttpClient(dio: dio), adapter);
}

void main() {
  group('host policy', () {
    test('allows only HTTPS on the exact instance and Talk paths', () {
      expect(
        talkAllows(
          Uri.parse(
            'https://cloud.hs-anhalt.de/ocs/v2.php/apps/spreed/api/v4/room',
          ),
        ),
        isTrue,
      );
      for (final String bad in <String>[
        'http://cloud.hs-anhalt.de/ocs/v2.php/apps/spreed/api/v4/room',
        'https://cloud.hs-anhalt.de:8443/ocs/v2.php/apps/spreed/api/v4/room',
        'https://evil.example/ocs/v2.php/apps/spreed/api/v4/room',
        'https://cloud.hs-anhalt.de.evil.example/ocs/v2.php/apps/spreed/api/v4/room',
        'https://user@cloud.hs-anhalt.de/ocs/v2.php/apps/spreed/api/v4/room',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/files/api/v1/whatever',
        'https://cloud.hs-anhalt.de/index.php/apps/spreed',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/spreed/api/v4/../../../../settings',
        // Only the own account: never another user's provisioning record.
        'https://cloud.hs-anhalt.de/ocs/v2.php/cloud/users/someone',
        'https://cloud.hs-anhalt.de/ocs/v2.php/cloud/users',
        'https://cloud.hs-anhalt.de/ocs/v2.php/cloud/capabilitiesx',
        // Prefix boundary: sibling path names without a `/` separator stay closed.
        'https://cloud.hs-anhalt.de/ocs/v2.php/core/autocomplete/getx',
        'https://cloud.hs-anhalt.de/ocs/v2.php/core/autocomplete/get/extra',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/notifications/api/v2/notificationsx',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/files_sharing/api/v1/sharesx',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/files_sharing/api/v1/shares/123',
        // Percent-encoded slash or backslash inside a path segment stays closed.
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/spreed/api/v4/room/a%2Fb',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/spreed/api/v4/room/a%5Cb',
      ]) {
        expect(talkAllows(Uri.parse(bad)), isFalse, reason: bad);
      }
      for (final String ok in <String>[
        'https://cloud.hs-anhalt.de/ocs/v2.php/cloud/user?format=json',
        'https://cloud.hs-anhalt.de/ocs/v2.php/cloud/capabilities',
        'https://cloud.hs-anhalt.de/ocs/v2.php/core/autocomplete/get?search=demo',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/notifications/api/v2/notifications',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/notifications/api/v2/notifications/42',
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/files_sharing/api/v1/shares',
      ]) {
        expect(talkAllows(Uri.parse(ok)), isTrue, reason: ok);
      }
    });

    // WebDAV only below the account's own files (AGENTS.md §2), and only for
    // a check that names that account at all.
    test('WebDAV is allowed only below the own files', () {
      const String own = 'demo-student';
      for (final String ok in <String>[
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student/Talk',
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student/Talk/Demo.pdf',
      ]) {
        expect(talkAllows(Uri.parse(ok), ownUserId: own), isTrue, reason: ok);
      }
      for (final String bad in <String>[
        // Another account's files.
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-other/Talk',
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-other/Dokumente/Demo.pdf',
        // Names that only start like the own one.
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student2/Talk',
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student.demo/Talk',
        // The own root itself, and above it.
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student',
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student/',
        'https://cloud.hs-anhalt.de/remote.php/dav/files/',
        'https://cloud.hs-anhalt.de/remote.php/dav/files',
        // Back out of the own files, spelled out or encoded.
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student/../demo-other/Talk',
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student/%2E%2E/demo-other/Talk',
        'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student%2F..%2Fdemo-other/Talk',
        // Other WebDAV trees of the same account.
        'https://cloud.hs-anhalt.de/remote.php/dav/trashbin/demo-student/trash',
        'https://cloud.hs-anhalt.de/remote.php/dav/versions/demo-student/versions',
        'https://cloud.hs-anhalt.de/remote.php/webdav/Talk',
      ]) {
        expect(
          talkAllows(Uri.parse(bad), ownUserId: own),
          isFalse,
          reason: bad,
        );
      }
    });

    test('a check that names no account allows no WebDAV at all', () {
      const String ownTalk =
          'https://cloud.hs-anhalt.de/remote.php/dav/files/demo-student/Talk';
      expect(talkAllows(Uri.parse(ownTalk)), isFalse);
      expect(talkAllows(Uri.parse(ownTalk), ownUserId: ''), isFalse);
    });

    test('a missing Talk folder is created in the own files', () async {
      int puts = 0;
      final (TalkHttpClient client, _Adapter adapter) = _client((
        RequestOptions r,
      ) {
        // The first upload finds no folder; the one after MKCOL succeeds.
        if (r.method == 'PUT') {
          return _Reply('', status: ++puts == 1 ? 409 : 201);
        }
        if (r.method == 'MKCOL') return _Reply('', status: 201);
        return _Reply(_ocs(<String, Object?>{}));
      });

      await client.shareFile(
        _credential,
        'abcd2345',
        TalkUploadFile(
          filename: 'Demo.txt',
          mediaType: 'text/plain',
          length: 4,
          openRead: () =>
              Stream<Uint8List>.value(Uint8List.fromList(utf8.encode('demo'))),
        ),
        folder: '/Talk',
      );

      final RequestOptions mkcol = adapter.requests.singleWhere(
        (RequestOptions r) => r.method == 'MKCOL',
      );
      expect(mkcol.uri.path, '/remote.php/dav/files/demo-student/Talk');
      expect(puts, 2);
    });

    test('uploads stay in the Talk folder whatever the server suggests', () {
      String folderFor(Object? folder) => parseCapabilities(<String, Object?>{
        'capabilities': <String, Object?>{
          'spreed': <String, Object?>{
            'features': <String>['chat-v2'],
            'config': <String, Object?>{
              'attachments': <String, Object?>{'folder': folder},
            },
          },
        },
      }).attachmentsFolder;

      expect(folderFor('/Talk'), '/Talk');
      expect(folderFor('/Talk/Demo-Uploads'), '/Talk/Demo-Uploads');
      for (final String outside in <String>[
        '/Documents',
        '/',
        '/Talkative',
        '/Talk/../Documents',
      ]) {
        expect(folderFor(outside), '/Talk', reason: outside);
      }
    });

    test('sends OCS headers, Basic auth and the Talk user agent', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(<Object?>[_roomJson('abcd2345', 'Schachclub')])),
      );
      final List<TalkRoom> rooms = await client.rooms(_credential);
      expect(rooms.single.displayName, 'Schachclub');
      final RequestOptions request = adapter.requests.single;
      expect(request.uri.host, 'cloud.hs-anhalt.de');
      expect(request.uri.scheme, 'https');
      expect(request.uri.path, '/ocs/v2.php/apps/spreed/api/v4/room');
      expect(request.headers['OCS-APIRequest'], 'true');
      expect(
        request.headers['accept'] ?? request.headers['Accept'],
        'application/json',
      );
      expect(
        request.headers['authorization'] ?? request.headers['Authorization'],
        'Basic ${base64.encode(utf8.encode('demo-student:demo-app-password-xyz'))}',
      );
      expect(
        request.headers['user-agent'] ?? request.headers['User-Agent'],
        kTalkUserAgent,
      );
      expect(request.followRedirects, isFalse);
    });

    test('names the login "Campi Anhalt (Chats)"', () {
      // Login Flow v2 shows this name in the browser and names the app
      // password after it, so it stays short.
      expect(kTalkUserAgent, 'Campi Anhalt (Chats)');
    });

    test('sends a user agent of printable ASCII only', () {
      // dart:io writes each UTF-16 code unit of a header as one byte, so
      // "ö" leaves the device as the Latin-1 byte 0xF6. The university's
      // Nextcloud answers Login Flow v2 with 500 to that, which the app
      // showed as "Talk derzeit nicht verfügbar".
      expect(
        kTalkUserAgent.codeUnits.every((int c) => c >= 0x20 && c <= 0x7E),
        isTrue,
        reason: kTalkUserAgent,
      );
    });

    test('refuses a redirect instead of following it', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          '',
          status: 302,
          headers: <String, List<String>>{
            'location': <String>['https://evil.example/steal'],
          },
        ),
      );
      await expectLater(
        client.rooms(_credential),
        throwsA(const TalkFailure(TalkFailureKind.redirectRejected)),
      );
      expect(adapter.requests, hasLength(1));
    });

    test('refuses an invalid token before any request', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      await expectLater(
        client.join(_credential, '../../x'),
        throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('classified failures', () {
    final Map<int, TalkFailureKind> expected = <int, TalkFailureKind>{
      401: TalkFailureKind.sessionExpired,
      403: TalkFailureKind.permissionDenied,
      404: TalkFailureKind.notFound,
      413: TalkFailureKind.tooLarge,
      429: TalkFailureKind.rateLimited,
      503: TalkFailureKind.serviceUnavailable,
    };
    for (final MapEntry<int, TalkFailureKind> entry in expected.entries) {
      test(
        'HTTP ${entry.key} → ${entry.value.name}, without secrets',
        () async {
          final (TalkHttpClient client, _) = _client(
            (_) => _Reply(<String, Object?>{
              'secret': 'demo-app-password-xyz',
            }, status: entry.key),
          );
          try {
            await client.rooms(_credential);
            fail('expected a failure');
          } on TalkFailure catch (failure) {
            expect(failure.kind, entry.value);
            expect(
              failure.toString(),
              isNot(contains('demo-app-password-xyz')),
            );
            expect(failure.toString(), isNot(contains('cloud.hs-anhalt.de')));
          }
        },
      );
    }

    test('an OCS error inside HTTP 200 is an invalid response', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(null, statuscode: 997)),
      );
      await expectLater(
        client.rooms(_credential),
        throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
      );
    });

    test('non-JSON bodies are invalid responses', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply('<html>login</html>'),
      );
      await expectLater(
        client.rooms(_credential),
        throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
      );
    });

    // Talk answers used to be read in full and only then measured, so a
    // broken or hostile answer filled the memory of a phone, and of the
    // background isolate that fetches chat hints, before it was refused.
    group('an answer larger than any Talk list', () {
      TalkHttpClient pacedClient(PacedBody body, {int status = 200}) {
        final Dio dio = talkDio()
          ..httpClientAdapter = PacedAdapter(
            (_) => body.response(status, 'application/json'),
          );
        return TalkHttpClient(dio: dio);
      }

      test('is refused while it is still arriving', () async {
        final PacedBody body = PacedBody(chunks: 200);

        await expectLater(
          pacedClient(body).rooms(_credential),
          throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
        );
        expect(await body.stoppedAfterRefusal(), isTrue);
      });

      test('is refused unread when it says so up front', () async {
        final PacedBody body = PacedBody(chunks: 200);
        final Dio dio = talkDio()
          ..httpClientAdapter = PacedAdapter(
            (_) =>
                body.response(200, 'application/json', length: 200 * 64 * 1024),
          );

        await expectLater(
          TalkHttpClient(dio: dio).rooms(_credential),
          throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
        );
        expect(await body.stoppedAfterRefusal(), isTrue);
        // Dio may have taken a chunk or two from the network already; a read
        // up to the limit would have taken 128.
        expect(body.sent, lessThan(16));
      });

      test('as a group picture is refused while it is arriving', () async {
        final PacedBody body = PacedBody(chunks: 100);
        final Dio dio = talkDio()
          ..httpClientAdapter = PacedAdapter(
            (_) => body.response(200, 'image/png'),
          );

        await expectLater(
          TalkHttpClient(dio: dio).avatar(_credential, 'abcd2345'),
          throwsA(const TalkFailure(TalkFailureKind.tooLarge)),
        );
        expect(await body.stoppedAfterRefusal(), isTrue);
      });

      test('stops arriving when its status already refuses it', () async {
        final PacedBody body = PacedBody(chunks: 200);

        await expectLater(
          pacedClient(body, status: 503).rooms(_credential),
          throwsA(const TalkFailure(TalkFailureKind.serviceUnavailable)),
        );
        expect(await body.stoppedAfterRefusal(), isTrue);
      });
    });

    test('leaving as the last moderator is classified', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(null), status: 400),
      );
      await expectLater(
        client.leave(_credential, 'abcd2345'),
        throwsA(const TalkFailure(TalkFailureKind.lastModerator)),
      );
    });

    test('transport errors carry no URL', () async {
      final (TalkHttpClient client, _) = _client(
        (RequestOptions r) => throw DioException.connectionError(
          requestOptions: r,
          reason: 'failed for ${r.uri}',
        ),
      );
      try {
        await client.rooms(_credential);
        fail('expected a failure');
      } on TalkFailure catch (failure) {
        expect(failure.kind, TalkFailureKind.networkUnavailable);
        expect('$failure', 'TalkFailure(networkUnavailable)');
      }
    });

    test('TLS exceptions wrapped in connectionError or unknown map to tlsOrHostRejected', () async {
      for (final DioException Function(RequestOptions r) buildError in [
        (RequestOptions r) => DioException.connectionError(
          requestOptions: r,
          reason: 'tls',
          error: const HandshakeException('cert mismatch'),
        ),
        (RequestOptions r) => DioException(
          requestOptions: r,
          type: DioExceptionType.unknown,
          error: const TlsException('certificate expired'),
        ),
      ]) {
        final (TalkHttpClient client, _) = _client(
          (RequestOptions r) => throw buildError(r),
        );
        await expectLater(
          client.rooms(_credential),
          throwsA(const TalkFailure(TalkFailureKind.tlsOrHostRejected)),
        );
      }
    });
  });

  group('endpoints', () {
    test('the person search asks for the whole text and each word and merges '
        'the hits', () async {
      // Some address books match one word at a time: "Lisa Demofinn" alone
      // found nobody stored as "Demofinn, Lisa".
      final (TalkHttpClient client, _Adapter adapter) = _client((
        RequestOptions r,
      ) {
        Map<String, Object?> hit(String id, String label) => <String, Object?>{
          'id': id,
          'label': label,
          'source': 'users',
        };
        return _Reply(
          _ocs(switch (r.uri.queryParameters['search']) {
            'Demofinn' => <Object?>[
              hit('demo-finn', 'Demofinn, Lisa'),
              hit('demo-other', 'Demofinn, Ben'),
            ],
            'Lisa' => <Object?>[
              hit('demo-lisa', 'Demo-Meier, Lisa'),
              hit('demo-finn', 'Demofinn, Lisa'),
            ],
            _ => <Object?>[],
          }),
        );
      });
      final List<TalkUserSuggestion> found = await client.searchUsers(
        _credential,
        'Lisa Demofinn',
      );
      expect(
        adapter.requests.map(
          (RequestOptions r) => r.uri.queryParameters['search'],
        ),
        unorderedEquals(<String>['Lisa Demofinn', 'Demofinn', 'Lisa']),
      );
      expect(found.map((TalkUserSuggestion s) => s.id), <String>[
        'demo-finn',
        'demo-other',
        'demo-lisa',
      ]);
    });

    test(
      'listed rooms send the search term; malformed rooms are dropped',
      () async {
        final (TalkHttpClient client, _Adapter adapter) = _client(
          (_) => _Reply(
            _ocs(<Object?>[
              _roomJson(
                'abcd2345',
                'Linux-AG',
                description: 'Standort: Köthen',
              ),
              <String, Object?>{
                'token': '../evil',
                'type': 2,
                'displayName': 'x',
              },
              'kaputt',
            ]),
          ),
        );
        final List<TalkRoom> rooms = await client.listedRooms(
          _credential,
          searchTerm: 'Linux',
        );
        expect(rooms.map((TalkRoom r) => r.token), <String>['abcd2345']);
        expect(rooms.single.description, 'Standort: Köthen');
        expect(rooms.single.isFavorite, isTrue);
        expect(rooms.single.notificationLevel, TalkNotificationLevel.mention);
        expect(
          adapter.requests.single.uri.path,
          '/ocs/v2.php/apps/spreed/api/v4/listed-room',
        );
        expect(
          adapter.requests.single.uri.queryParameters['searchTerm'],
          'Linux',
        );
      },
    );

    test('rooms read canDeleteConversation, defaulting to false', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              ..._roomJson('abcd2345', 'Eigene Gruppe'),
              'canDeleteConversation': true,
            },
            _roomJson('efgh6789', 'Fremde Gruppe'),
          ]),
        ),
      );
      final List<TalkRoom> rooms = await client.rooms(_credential);
      expect(rooms.map((TalkRoom r) => r.canDeleteConversation), <bool>[
        true,
        false,
      ]);
    });

    test('a direct chat is a POST of roomType 1 inviting the person', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(_roomJson('direct01', 'Demo Person', type: 1)),
          status: 201,
        ),
      );
      final TalkRoom room = await client.createOneToOne(
        _credential,
        'demo-person',
      );
      expect(room.type, TalkRoomType.oneToOne);
      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/ocs/v2.php/apps/spreed/api/v4/room');
      expect(jsonDecode(request.data as String), <String, Object?>{
        'roomType': 1,
        'invite': 'demo-person',
      });
    });

    test('an existing direct chat (200) is returned as well', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(_roomJson('direct01', 'Demo Person', type: 1))),
      );
      final TalkRoom room = await client.createOneToOne(
        _credential,
        'demo-person',
      );
      expect(room.token, 'direct01');
    });

    test('a direct chat with oneself or nobody is refused locally', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      for (final String id in <String>['', 'demo-student']) {
        await expectLater(
          client.createOneToOne(_credential, id),
          throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
        );
      }
      expect(adapter.requests, isEmpty);
    });

    test('default permissions are a PUT with the bitmask', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      await client.setDefaultPermissions(_credential, 'abcd2345', 405);
      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'PUT');
      expect(
        request.uri.path,
        '/ocs/v2.php/apps/spreed/api/v4/room/abcd2345/permissions/default',
      );
      expect(jsonDecode(request.data as String), <String, Object?>{
        'permissions': 405,
      });
    });

    test('rooms read the custom avatar flag and version', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              ..._roomJson('abcd2345', 'Mit Bild'),
              'isCustomAvatar': true,
              'avatarVersion': 'v7demo',
            },
            _roomJson('efgh6789', 'Ohne Bild'),
          ]),
        ),
      );
      final List<TalkRoom> rooms = await client.rooms(_credential);
      expect(rooms.first.isCustomAvatar, isTrue);
      expect(rooms.first.avatarVersion, 'v7demo');
      expect(rooms.last.isCustomAvatar, isFalse);
      expect(rooms.last.avatarVersion, isNull);
    });

    test('a new picture is a multipart POST of one PNG file', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(<String, Object?>{
            ..._roomJson('abcd2345', 'Mit Bild'),
            'isCustomAvatar': true,
            'avatarVersion': 'v8demo',
          }),
        ),
      );
      final TalkRoom room = await client.setAvatar(
        _credential,
        'abcd2345',
        _png,
      );
      expect(room.avatarVersion, 'v8demo');
      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(
        request.uri.path,
        '/ocs/v2.php/apps/spreed/api/v1/room/abcd2345/avatar',
      );
      final FormData form = request.data as FormData;
      expect(form.files.single.key, 'file');
      expect(form.files.single.value.contentType.toString(), 'image/png');
      expect(form.files.single.value.length, _png.length);
    });

    test('a picture Talk refuses is classified', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(<String, Object?>{'message': 'x'}), status: 400),
      );
      await expectLater(
        client.setAvatar(_credential, 'abcd2345', _png),
        throwsA(const TalkFailure(TalkFailureKind.invalidImage)),
      );
    });

    test('removing the picture is a DELETE on the avatar', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(_roomJson('abcd2345', 'Ohne Bild'))),
      );
      final TalkRoom room = await client.deleteAvatar(_credential, 'abcd2345');
      expect(room.isCustomAvatar, isFalse);
      expect(adapter.requests.single.method, 'DELETE');
      expect(
        adapter.requests.single.uri.path,
        '/ocs/v2.php/apps/spreed/api/v1/room/abcd2345/avatar',
      );
    });

    test('the picture is read as PNG or JPEG bytes only', () async {
      final (TalkHttpClient png, _Adapter adapter) = _client(
        (_) => _Reply.bytes(_png, contentType: 'image/png'),
      );
      expect(await png.avatar(_credential, 'abcd2345'), _png);
      expect(
        adapter.requests.single.uri.path,
        '/ocs/v2.php/apps/spreed/api/v1/room/abcd2345/avatar',
      );

      // Emoji avatars are SVG: never rendered from the network.
      final (TalkHttpClient svg, _) = _client(
        (_) => _Reply.bytes(
          Uint8List.fromList(utf8.encode('<svg xmlns="x"></svg>')),
          contentType: 'image/svg+xml',
        ),
      );
      expect(await svg.avatar(_credential, 'abcd2345'), isNull);

      // A PNG content type with other bytes is not trusted either.
      final (TalkHttpClient fake, _) = _client(
        (_) => _Reply.bytes(
          Uint8List.fromList(utf8.encode('<html>')),
          contentType: 'image/png',
        ),
      );
      expect(await fake.avatar(_credential, 'abcd2345'), isNull);
    });

    test('deleting a group sends DELETE on the room itself', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      await client.deleteRoom(_credential, 'abcd2345');
      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'DELETE');
      expect(request.uri.path, '/ocs/v2.php/apps/spreed/api/v4/room/abcd2345');
    });

    test('deleting a group Talk refuses is a permission failure', () async {
      for (final int status in <int>[400, 403]) {
        final (TalkHttpClient client, _) = _client(
          (_) => _Reply(_ocs(null), status: status),
        );
        await expectLater(
          client.deleteRoom(_credential, 'abcd2345'),
          throwsA(const TalkFailure(TalkFailureKind.permissionDenied)),
        );
      }
    });

    test('deleting refuses an invalid token before any request', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      await expectLater(
        client.deleteRoom(_credential, '../../x'),
        throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
      );
      expect(adapter.requests, isEmpty);
    });

    test('creating a group posts roomType 2 and the name', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(_roomJson('newroom1', 'Neue Gruppe')), status: 201),
      );
      final TalkRoom room = await client.createGroup(
        _credential,
        '  Neue Gruppe ',
      );
      expect(room.token, 'newroom1');
      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(jsonDecode(request.data as String), <String, Object?>{
        'roomType': 2,
        'roomName': 'Neue Gruppe',
      });
    });

    test('listable accepts only scopes 0 and 1', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      await client.setListable(_credential, 'abcd2345', 1);
      expect(adapter.requests.single.method, 'PUT');
      expect(
        adapter.requests.single.uri.path,
        '/ocs/v2.php/apps/spreed/api/v4/room/abcd2345/listable',
      );
      expect(
        jsonDecode(adapter.requests.single.data as String),
        <String, Object?>{'scope': 1},
      );
      await expectLater(
        client.setListable(_credential, 'abcd2345', 2),
        throwsA(isA<TalkFailure>()),
      );
    });

    test('an edit or deletion Talk finds too old is classified', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(<String, Object?>{'error': 'age'}), status: 400),
      );
      await expectLater(
        client.edit(_credential, 'abcd2345', 7, 'Demo'),
        throwsA(const TalkFailure(TalkFailureKind.messageTooOld)),
      );
      await expectLater(
        client.delete(_credential, 'abcd2345', 7),
        throwsA(const TalkFailure(TalkFailureKind.messageTooOld)),
      );
    });

    test('a too long description is classified', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(null), status: 400),
      );
      await expectLater(
        client.setDescription(_credential, 'abcd2345', 'x'),
        throwsA(const TalkFailure(TalkFailureKind.descriptionTooLong)),
      );
    });

    test('long poll: 304 is "nothing new"; messages are parsed with mentions and files', () async {
      var call = 0;
      final (TalkHttpClient client, _Adapter adapter) = _client((
        RequestOptions r,
      ) {
        call++;
        if (call == 1) return _Reply('', status: 304);
        return _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              'id': 12,
              'actorType': 'users',
              'actorId': 'demo-other',
              'actorDisplayName': 'Demo Person',
              'timestamp': 1764936000,
              'message': 'Hallo {mention-user1}, siehe {file}',
              'messageType': 'comment',
              'systemMessage': '',
              'isReplyable': true,
              'messageParameters': <String, Object?>{
                'mention-user1': <String, Object?>{
                  'type': 'user',
                  'id': 'demo-student',
                  'name': 'Demo Student',
                },
                'file': <String, Object?>{
                  'type': 'file',
                  'id': '9',
                  'name': 'plan.pdf',
                  'path': 'Talk/plan.pdf',
                  'mimetype': 'application/pdf',
                  'size': 1024,
                },
              },
              'reactions': <String, Object?>{'👍': 2},
              'reactionsSelf': <Object?>['👍'],
              'lastEditTimestamp': 1764936300,
              'lastEditActorDisplayName': 'Demo Moderation',
              'expirationTimestamp': 1765022400,
            },
            <String, Object?>{
              'id': 13,
              'actorType': 'users',
              'actorId': 'demo-other',
              'actorDisplayName': 'Demo Person',
              'timestamp': 1764936060,
              'message': 'Message deleted',
              'messageType': 'system',
              'systemMessage': 'message_deleted',
              'messageParameters': <String, Object?>{},
              'parent': <String, Object?>{
                'id': 11,
                'actorType': 'users',
                'actorId': 'demo-other',
                'actorDisplayName': 'Demo Person',
                'timestamp': 1764935000,
                'message': 'Message deleted by author',
                'messageType': 'comment_deleted',
                'systemMessage': '',
              },
            },
          ]),
          headers: <String, List<String>>{
            'x-chat-last-given': <String>['13'],
          },
        );
      });
      final TalkChatPage empty = await client.messages(
        _credential,
        'abcd2345',
        lastKnownMessageId: 10,
        lookIntoFuture: true,
      );
      expect(empty.messages, isEmpty);
      final Map<String, String> query =
          adapter.requests.first.uri.queryParameters;
      expect(query['lookIntoFuture'], '1');
      expect(query['timeout'], '30');
      expect(query['lastKnownMessageId'], '10');
      expect(query['setReadMarker'], '0');

      final TalkChatPage page = await client.messages(_credential, 'abcd2345');
      final TalkMessage message = page.messages.single;
      expect(message.text, 'Hallo @Demo Student, siehe plan.pdf');
      expect(message.mentionsSelf, isTrue);
      expect(message.isOwn, isFalse);
      expect(message.file?.path, '/Talk/plan.pdf');
      expect(message.reactions, <String, int>{'👍': 2});
      expect(message.ownReactions, <String>{'👍'});
      expect(message.edited, isTrue);
      expect(
        message.editedAt,
        DateTime.fromMillisecondsSinceEpoch(1764936300000, isUtc: true),
      );
      expect(message.editedBy, 'Demo Moderation');
      expect(
        message.expiresAt,
        DateTime.fromMillisecondsSinceEpoch(1765022400000, isUtc: true),
      );
      expect(page.updates.single.id, 11);
      expect(page.updates.single.kind, TalkMessageKind.deleted);
      expect(page.lastGiven, 13);
    });

    test('send posts message, reply target and reference id', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(<String, Object?>{
            'id': 20,
            'actorType': 'users',
            'actorId': 'demo-student',
            'actorDisplayName': 'Demo Student',
            'timestamp': 1764936000,
            'message': 'Hi',
            'messageType': 'comment',
            'systemMessage': '',
            // OCS v2 mirrors the HTTP status: a created message is 201.
          }, statuscode: 201),
          status: 201,
        ),
      );
      final TalkMessage sent = await client.send(
        _credential,
        'abcd2345',
        'Hi',
        replyTo: 12,
        referenceId: 'ref',
      );
      expect(sent.isOwn, isTrue);
      expect(
        jsonDecode(adapter.requests.single.data as String),
        <String, Object?>{'message': 'Hi', 'referenceId': 'ref', 'replyTo': 12},
      );
    });

    test(
      'capabilities: features and limits; missing Talk means unavailable',
      () async {
        final (TalkHttpClient client, _) = _client(
          (_) => _Reply(
            _ocs(<String, Object?>{
              'capabilities': <String, Object?>{
                'notifications': <String, Object?>{
                  'ocs-endpoints': <Object?>['list'],
                },
                'spreed': <String, Object?>{
                  'features': <Object?>[
                    'listable-rooms',
                    'room-description',
                    'reactions',
                    'chat-v2',
                  ],
                  'config': <String, Object?>{
                    'chat': <String, Object?>{'max-length': 32000},
                    'conversations': <String, Object?>{
                      'description-length': 2000,
                      'can-create': true,
                    },
                    'attachments': <String, Object?>{
                      'allowed': true,
                      'folder': '/Talk',
                    },
                  },
                },
              },
            }),
          ),
        );
        final TalkCapabilities capabilities = await client.capabilities(
          _credential,
        );
        expect(capabilities.canCreateGroups, isTrue);
        expect(capabilities.canEditDescription, isTrue);
        expect(capabilities.canEditMessages, isFalse);
        expect(capabilities.descriptionLength, 2000);
        expect(capabilities.notificationsAvailable, isTrue);

        final (TalkHttpClient bare, _) = _client(
          (_) => _Reply(
            _ocs(<String, Object?>{'capabilities': <String, Object?>{}}),
          ),
        );
        expect((await bare.capabilities(_credential)).isAvailable, isFalse);
      },
    );

    test('notifications: only Talk entries, 204 is empty', () async {
      var call = 0;
      final (TalkHttpClient client, _) = _client((_) {
        call++;
        if (call == 1) return _Reply('', status: 204);
        return _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              'notification_id': 5,
              'app': 'spreed',
              'object_type': 'chat',
              'object_id': 'abcd2345',
              'subject': 'Demo Person mentioned you',
              'message': 'Hallo',
            },
            <String, Object?>{
              'notification_id': 6,
              'app': 'files_sharing',
              'object_type': 'share',
              'object_id': '1',
              'subject': 'x',
              'message': '',
            },
            <String, Object?>{
              'notification_id': 7,
              'app': 'spreed',
              'object_type': 'chat',
              'object_id': 'efgh6789/99',
              'subject': 's',
              'message': 'm',
            },
          ]),
        );
      });
      expect(await client.notifications(_credential), isEmpty);
      final List<TalkNotification> items = await client.notifications(
        _credential,
      );
      expect(items.map((TalkNotification n) => n.id), <int>[5, 7]);
      expect(items.last.roomToken, 'efgh6789');
    });
  });

  group('voice messages', () {
    TalkUploadFile recording() => TalkUploadFile(
      filename: 'AUD_20261205_100000.m4a',
      mediaType: 'audio/mp4',
      length: 3,
      openRead: () =>
          Stream<Uint8List>.value(Uint8List.fromList(<int>[1, 2, 3])),
    );

    Future<Map<String, Object?>> shareBody({required bool voice}) async {
      final (TalkHttpClient client, _Adapter adapter) = _client((
        RequestOptions r,
      ) {
        if (r.method == 'PUT') return _Reply('', status: 201);
        return _Reply(_ocs(<String, Object?>{}));
      });
      await client.shareFile(
        _credential,
        'abcd2345',
        recording(),
        folder: '/Talk',
        voiceMessage: voice,
      );
      final RequestOptions share = adapter.requests.last;
      expect(share.uri.path, '/ocs/v2.php/apps/files_sharing/api/v1/shares');
      final Object? data = share.data;
      return data is String
          ? jsonDecode(data) as Map<String, Object?>
          : Map<String, Object?>.from(data! as Map);
    }

    test('a recording is shared as a voice message', () async {
      final Map<String, Object?> body = await shareBody(voice: true);
      expect(jsonDecode(body['talkMetaData']! as String), <String, Object?>{
        'messageType': 'voice-message',
      });
      expect(body['shareType'], 10);
    });

    test('an ordinary file carries no voice marker', () async {
      final Map<String, Object?> body = await shareBody(voice: false);
      expect(body.containsKey('talkMetaData'), isFalse);
    });

    test('a received voice message is a comment with its audio', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              'id': 21,
              'actorType': 'users',
              'actorId': 'demo-other',
              'actorDisplayName': 'Demo Person',
              'timestamp': 1764936000,
              'message': '{file}',
              'messageType': 'voice-message',
              'systemMessage': '',
              'isReplyable': true,
              'messageParameters': <String, Object?>{
                'file': <String, Object?>{
                  'type': 'file',
                  'id': '31',
                  'name': 'AUD_20261205_100000.m4a',
                  'path': 'Talk/AUD_20261205_100000.m4a',
                  'mimetype': 'audio/mp4',
                  'size': 3,
                },
              },
            },
          ]),
        ),
      );
      final TalkChatPage page = await client.messages(_credential, 'abcd2345');
      final TalkMessage message = page.messages.single;
      expect(message.kind, TalkMessageKind.comment);
      expect(message.file?.isVoiceMessage, isTrue);
    });
  });

  group('polls', () {
    // A demo poll as Talk returns it; no real question or person.
    Map<String, Object?> pollJson({
      int status = 0,
      int resultMode = 0,
      Object? votes,
      List<int> votedSelf = const <int>[],
    }) => <String, Object?>{
      'id': 7,
      'question': 'Demo: Wann treffen wir uns?',
      'options': <String>['Montag', 'Dienstag', 'Mittwoch'],
      'votes': ?votes,
      'numVoters': votes == null ? null : 3,
      'actorType': 'users',
      'actorId': 'demo-user',
      'actorDisplayName': 'Demo Person',
      'status': status,
      'resultMode': resultMode,
      'maxVotes': 1,
      'votedSelf': votedSelf,
    };

    Map<String, Object?> body(RequestOptions r) {
      final Object? data = r.data;
      return data is String
          ? jsonDecode(data) as Map<String, Object?>
          : Map<String, Object?>.from(data! as Map);
    }

    test('creating a poll posts question, options and mode', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(pollJson()), status: 201),
      );
      final TalkPoll poll = await client.createPoll(
        _credential,
        'abcd2345',
        question: 'Demo: Wann treffen wir uns?',
        options: <String>['Montag', 'Dienstag', 'Mittwoch'],
        hiddenResults: true,
        multipleChoice: false,
      );
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'POST');
      expect(r.uri.path, '/ocs/v2.php/apps/spreed/api/v1/poll/abcd2345');
      expect(body(r), <String, Object?>{
        'question': 'Demo: Wann treffen wir uns?',
        'options': <String>['Montag', 'Dienstag', 'Mittwoch'],
        'resultMode': 1,
        'maxVotes': 1,
      });
      expect(poll.id, 7);
      expect(poll.options, hasLength(3));
      expect(poll.status, TalkPollStatus.open);
      expect(poll.hasVoted, isFalse);
      expect(poll.votes, isNull);
    });

    test('a vote sends the chosen options and reads the result', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(
            pollJson(
              votes: <String, Object?>{'option-0': 2, 'option-2': 1},
              votedSelf: <int>[2],
            ),
          ),
          status: 201,
        ),
      );
      final TalkPoll poll = await client.votePoll(
        _credential,
        'abcd2345',
        7,
        <int>[2],
      );
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'POST');
      expect(r.uri.path, '/ocs/v2.php/apps/spreed/api/v1/poll/abcd2345/7');
      expect(body(r), <String, Object?>{
        'optionIds': <int>[2],
      });
      expect(poll.votes, <int, int>{0: 2, 2: 1});
      expect(poll.votedSelf, <int>{2});
      expect(poll.numVoters, 3);
    });

    test('closing a poll deletes it on the server side', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(pollJson(status: 1, votes: <String, Object?>{}))),
      );
      final TalkPoll poll = await client.closePoll(_credential, 'abcd2345', 7);
      expect(adapter.requests.single.method, 'DELETE');
      expect(poll.status, TalkPollStatus.closed);
    });

    test('an invalid poll answer is refused', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(<String, Object?>{'id': 7})),
      );
      await expectLater(
        client.poll(_credential, 'abcd2345', 7),
        throwsA(
          isA<TalkFailure>().having(
            (TalkFailure f) => f.kind,
            'kind',
            TalkFailureKind.invalidResponse,
          ),
        ),
      );
    });

    test('a poll in the chat is recognised', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              'id': 22,
              'actorType': 'users',
              'actorId': 'demo-other',
              'actorDisplayName': 'Demo Person',
              'timestamp': 1764936000,
              'message': '{object}',
              'messageType': 'comment',
              'systemMessage': '',
              'isReplyable': true,
              'messageParameters': <String, Object?>{
                'object': <String, Object?>{
                  'type': 'talk-poll',
                  'id': '7',
                  'name': 'Demo: Wann treffen wir uns?',
                },
              },
            },
          ]),
        ),
      );
      final TalkChatPage page = await client.messages(_credential, 'abcd2345');
      expect(
        page.messages.single.poll,
        const TalkPollRef(id: 7, question: 'Demo: Wann treffen wir uns?'),
      );
    });
  });

  group('conversation tags', () {
    // Demo tags as Talk returns them; ids are snowflakes as strings.
    Map<String, Object?> tagJson(
      String id,
      String name, {
      String type = 'custom',
      int sortOrder = 1,
      bool collapsed = false,
    }) => <String, Object?>{
      'id': id,
      'name': name,
      'sortOrder': sortOrder,
      'collapsed': collapsed,
      'type': type,
    };

    Map<String, Object?> body(RequestOptions r) =>
        jsonDecode(r.data as String) as Map<String, Object?>;

    test('the capability is read from the feature list', () {
      expect(
        const TalkCapabilities(features: <String>{'conversation-tags'})
            .canTagConversations,
        isTrue,
      );
      expect(
        const TalkCapabilities(features: <String>{'chat-v2'})
            .canTagConversations,
        isFalse,
      );
    });

    test('lists the tags and drops malformed ones', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(<Object?>[
            tagJson('100', 'Favorites', type: 'favorites', sortOrder: 0),
            tagJson('7300000000000000001', 'Demo Lernen', collapsed: true),
            tagJson('101', 'Other', type: 'other', sortOrder: 2),
            tagJson('not-a-number', 'Kaputt'),
            tagJson('102', 'Unbekannt', type: 'mystery'),
            <String, Object?>{'id': '103'},
          ]),
        ),
      );
      final List<TalkTag> tags = await client.tags(_credential);
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'GET');
      expect(r.uri.path, '/ocs/v2.php/apps/spreed/api/v4/tags');
      expect(tags.map((TalkTag t) => t.id), <String>[
        '100',
        '7300000000000000001',
        '101',
      ]);
      expect(tags[0].kind, TalkTagKind.favorites);
      expect(tags[1].name, 'Demo Lernen');
      expect(tags[1].collapsed, isTrue);
      expect(tags[1].sortOrder, 1);
      expect(tags[2].kind, TalkTagKind.other);
    });

    test('creating posts the trimmed name', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(tagJson('104', 'Demo Sport')), status: 201),
      );
      final TalkTag tag = await client.createTag(_credential, '  Demo Sport ');
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'POST');
      expect(r.uri.path, '/ocs/v2.php/apps/spreed/api/v4/tags');
      expect(body(r), <String, Object?>{'name': 'Demo Sport'});
      expect(tag.id, '104');
    });

    test('an empty or too long name is refused before any request', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      for (final String name in <String>['   ', 'x' * 251]) {
        await expectLater(
          client.createTag(_credential, name),
          throwsA(isA<TalkFailure>()),
        );
      }
      expect(adapter.requests, isEmpty);
    });

    test('a name or limit Talk refuses is a conflict', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(<String, Object?>{'error': 'name'}), status: 400),
      );
      await expectLater(
        client.createTag(_credential, 'Demo'),
        throwsA(
          isA<TalkFailure>().having(
            (TalkFailure f) => f.kind,
            'kind',
            TalkFailureKind.conflict,
          ),
        ),
      );
    });

    test('renaming, deleting and collapsing address the tag', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (RequestOptions r) => _Reply(
          _ocs(r.method == 'DELETE' ? null : tagJson('104', 'Demo Neu')),
        ),
      );
      await client.renameTag(_credential, '104', 'Demo Neu');
      await client.deleteTag(_credential, '104');
      final TalkTag collapsed = await client.setTagCollapsed(
        _credential,
        '104',
        true,
      );
      final List<RequestOptions> r = adapter.requests;
      expect(r[0].method, 'PUT');
      expect(r[0].uri.path, '/ocs/v2.php/apps/spreed/api/v4/tags/104');
      expect(body(r[0]), <String, Object?>{'name': 'Demo Neu'});
      expect(r[1].method, 'DELETE');
      expect(r[1].uri.path, '/ocs/v2.php/apps/spreed/api/v4/tags/104');
      expect(r[2].method, 'PUT');
      expect(
        r[2].uri.path,
        '/ocs/v2.php/apps/spreed/api/v4/tags/104/collapsed',
      );
      expect(body(r[2]), <String, Object?>{'collapsed': true});
      expect(collapsed.name, 'Demo Neu');
    });

    test('an invalid tag id is refused before any request', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      await expectLater(
        client.deleteTag(_credential, '../1'),
        throwsA(isA<TalkFailure>()),
      );
      await expectLater(
        client.setRoomTags(_credential, 'abcd2345', <String>['1', 'x']),
        throwsA(isA<TalkFailure>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('reordering sends every id and reads the new order', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(<Object?>[
            tagJson('101', 'Other', type: 'other', sortOrder: 0),
            tagJson('104', 'Demo', sortOrder: 1),
          ]),
        ),
      );
      final List<TalkTag> tags = await client.reorderTags(_credential, <String>[
        '101',
        '104',
      ]);
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'PUT');
      expect(r.uri.path, '/ocs/v2.php/apps/spreed/api/v4/tags/reorder');
      expect(body(r), <String, Object?>{
        'orderedIds': <String>['101', '104'],
      });
      expect(tags.first.kind, TalkTagKind.other);
    });

    test('a chat gets exactly the given tags back from Talk', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(<String, Object?>{
            ..._roomJson('abcd2345', 'Demo Gruppe'),
            'tagIds': <Object?>['104', 105],
          }),
        ),
      );
      final TalkRoom room = await client.setRoomTags(
        _credential,
        'abcd2345',
        <String>['104', '105'],
      );
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'POST');
      expect(r.uri.path, '/ocs/v2.php/apps/spreed/api/v4/room/abcd2345/tags');
      expect(body(r), <String, Object?>{
        'tagIds': <String>['104', '105'],
      });
      expect(room.tagIds, <String>['104', '105']);
    });

    test('more than 20 tags on one chat are refused locally', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(null)),
      );
      await expectLater(
        client.setRoomTags(_credential, 'abcd2345', <String>[
          for (int i = 1; i <= 21; i++) '$i',
        ]),
        throwsA(isA<TalkFailure>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('rooms read their tag ids and drop invalid ones', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              ..._roomJson('abcd2345', 'Mit Schlagworten'),
              'tagIds': <Object?>['104', 'x', 105, null],
            },
            _roomJson('efgh6789', 'Ohne'),
          ]),
        ),
      );
      final List<TalkRoom> rooms = await client.rooms(_credential);
      expect(rooms.first.tagIds, <String>['104', '105']);
      expect(rooms.last.tagIds, isEmpty);
    });
  });

  group('messenger extras', () {
    Map<String, Object?> body(RequestOptions r) =>
        jsonDecode(r.data as String) as Map<String, Object?>;

    Map<String, Object?> sentJson() => <String, Object?>{
      'id': 21,
      'actorType': 'users',
      'actorId': 'demo-student',
      'actorDisplayName': 'Demo Student',
      'timestamp': 1764936000,
      'message': 'Leise',
      'messageType': 'comment',
      'systemMessage': '',
    };

    test('a silent send asks Talk not to notify', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(sentJson(), statuscode: 201), status: 201),
      );
      await client.send(
        _credential,
        'abcd2345',
        'Leise',
        referenceId: 'ref',
        silent: true,
      );
      expect(body(adapter.requests.single), <String, Object?>{
        'message': 'Leise',
        'referenceId': 'ref',
        'silent': true,
      });
    });

    test('the chat page carries how far everyone has read', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(
          _ocs(<Object?>[]),
          headers: <String, List<String>>{
            'x-chat-last-common-read': <String>['42'],
          },
        ),
      );
      final TalkChatPage page = await client.messages(_credential, 'abcd2345');
      expect(page.lastCommonRead, 42);
    });

    test('a reminder is set, read and removed on the message', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client((
        RequestOptions r,
      ) {
        if (r.method == 'GET') {
          return _Reply(
            _ocs(<String, Object?>{
              'userId': 'demo-student',
              'token': 'abcd2345',
              'messageId': 7,
              'timestamp': 1765000800,
            }),
          );
        }
        return _Reply(_ocs(<String, Object?>{}), status: 201);
      });
      final DateTime at = DateTime.fromMillisecondsSinceEpoch(
        1765000800 * 1000,
        isUtc: true,
      );
      await client.setReminder(_credential, 'abcd2345', 7, at);
      final DateTime? read = await client.reminder(_credential, 'abcd2345', 7);
      await client.deleteReminder(_credential, 'abcd2345', 7);

      final List<RequestOptions> r = adapter.requests;
      expect(r.map((RequestOptions x) => x.method), <String>[
        'POST',
        'GET',
        'DELETE',
      ]);
      for (final RequestOptions x in r) {
        expect(
          x.uri.path,
          '/ocs/v2.php/apps/spreed/api/v1/chat/abcd2345/7/reminder',
        );
      }
      expect(body(r.first), <String, Object?>{'timestamp': 1765000800});
      expect(read, at);
    });

    test('no reminder is a 404, read as none', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(null, statuscode: 404), status: 404),
      );
      expect(await client.reminder(_credential, 'abcd2345', 7), isNull);
    });

    test('who reacted, by emoji; malformed entries are dropped', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(
          _ocs(<String, Object?>{
            '👍': <Object?>[
              <String, Object?>{
                'actorType': 'users',
                'actorId': 'demo-student',
                'actorDisplayName': 'Demo Student',
                'timestamp': 1764936000,
              },
              <String, Object?>{
                'actorType': 'users',
                'actorId': 'demo-other',
                'actorDisplayName': 'Demo Person',
                'timestamp': 1764936100,
              },
              'kaputt',
            ],
            '🎉': <Object?>[
              <String, Object?>{
                'actorType': 'guests',
                'actorId': 'abc',
                'actorDisplayName': '',
                'timestamp': 1764936200,
              },
            ],
            '': <Object?>[],
          }),
        ),
      );
      final Map<String, List<TalkReactor>> who = await client.reactionDetails(
        _credential,
        'abcd2345',
        7,
      );
      expect(
        adapter.requests.single.uri.path,
        '/ocs/v2.php/apps/spreed/api/v1/reaction/abcd2345/7',
      );
      expect(who.keys, <String>['👍', '🎉']);
      expect(who['👍']!.map((TalkReactor r) => r.displayName), <String>[
        'Demo Student',
        'Demo Person',
      ]);
      expect(who['👍']!.first.isSelf, isTrue);
      expect(who['👍']!.last.isSelf, isFalse);
      expect(who['🎉']!.single.isGuest, isTrue);
    });

    test('reaction details that are no map are refused', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(<Object?>['x'])),
      );
      await expectLater(
        client.reactionDetails(_credential, 'abcd2345', 7),
        throwsA(isA<TalkFailure>()),
      );
    });
  });

  group('user status', () {
    const String base =
        'https://cloud.hs-anhalt.de/ocs/v2.php/apps/user_status/api/v1';

    Map<String, Object?> body(RequestOptions r) =>
        jsonDecode(r.data as String) as Map<String, Object?>;

    Map<String, Object?> statusJson({
      String status = 'online',
      String? message = 'Demo: Lerngruppe',
      String? icon = '📚',
      int? clearAt = 1765000800,
      String? messageId,
    }) => <String, Object?>{
      'userId': 'demo-student',
      'message': message,
      'messageId': messageId,
      'messageIsPredefined': messageId != null,
      'icon': icon,
      'clearAt': clearAt,
      'status': status,
      'statusIsUserDefined': true,
    };

    test('only the own status and the ready-made messages are allowed', () {
      for (final String ok in <String>[
        '$base/user_status',
        '$base/user_status/status',
        '$base/user_status/message',
        '$base/user_status/message/custom',
        '$base/user_status/message/predefined',
        '$base/predefined_statuses',
      ]) {
        expect(talkAllows(Uri.parse(ok)), isTrue, reason: ok);
      }
      for (final String bad in <String>[
        // Everyone's statuses, someone else's status, heartbeats.
        '$base/statuses',
        '$base/statuses/someone',
        '$base/heartbeat',
        '$base/user_statuses',
        '$base/user_status/../statuses',
        '$base/user_status/revert/abc',
      ]) {
        expect(talkAllows(Uri.parse(bad)), isFalse, reason: bad);
      }
    });

    test('the capability is read with emoji and busy support', () {
      final TalkCapabilities caps = parseCapabilities(<String, Object?>{
        'capabilities': <String, Object?>{
          'spreed': <String, Object?>{
            'features': <String>['chat-v2'],
          },
          'user_status': <String, Object?>{
            'enabled': true,
            'restore': true,
            'supports_emoji': true,
            'supports_busy': true,
          },
        },
      });
      expect(caps.hasUserStatus, isTrue);
      expect(caps.userStatusEmoji, isTrue);
      expect(caps.userStatusBusy, isTrue);

      final TalkCapabilities off = parseCapabilities(<String, Object?>{
        'capabilities': <String, Object?>{
          'spreed': <String, Object?>{
            'features': <String>['chat-v2'],
          },
          'user_status': <String, Object?>{'enabled': false},
        },
      });
      expect(off.hasUserStatus, isFalse);
      expect(
        parseCapabilities(<String, Object?>{
          'capabilities': <String, Object?>{
            'spreed': <String, Object?>{
              'features': <String>['chat-v2'],
            },
          },
        }).hasUserStatus,
        isFalse,
      );
    });

    test('the own status is read; none set yet is a 404', () async {
      int calls = 0;
      final (TalkHttpClient client, _Adapter adapter) = _client((_) {
        calls++;
        return calls == 1
            ? _Reply(_ocs(statusJson(status: 'dnd')))
            : _Reply(_ocs(null, statuscode: 404), status: 404);
      });
      final TalkUserStatus status = await client.ownStatus(_credential);
      expect(
        status,
        TalkUserStatus(
          presence: TalkPresence.dnd,
          icon: '📚',
          message: 'Demo: Lerngruppe',
          clearAt: DateTime.fromMillisecondsSinceEpoch(
            1765000800 * 1000,
            isUtc: true,
          ),
        ),
      );
      expect(adapter.requests.single.method, 'GET');
      expect(
        adapter.requests.single.uri.path,
        '/ocs/v2.php/apps/user_status/api/v1/user_status',
      );
      expect(await client.ownStatus(_credential), TalkUserStatus.none);
    });

    test('an unknown state or a malformed status is refused', () async {
      final (TalkHttpClient client, _) = _client(
        (_) => _Reply(_ocs(statusJson(status: 'hacking'))),
      );
      await expectLater(
        client.ownStatus(_credential),
        throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
      );
    });

    test('the state is a PUT of statusType', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(statusJson(status: 'away'))),
      );
      final TalkUserStatus s = await client.setPresence(
        _credential,
        TalkPresence.away,
      );
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'PUT');
      expect(
        r.uri.path,
        '/ocs/v2.php/apps/user_status/api/v1/user_status/status',
      );
      expect(body(r), <String, Object?>{'statusType': 'away'});
      expect(s.presence, TalkPresence.away);
    });

    test('offline cannot be chosen', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(statusJson())),
      );
      await expectLater(
        client.setPresence(_credential, TalkPresence.offline),
        throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
      );
      expect(adapter.requests, isEmpty);
    });

    test('an own message is a PUT of emoji, text and clear time', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(statusJson())),
      );
      await client.setStatusMessage(
        _credential,
        message: '  Demo: Lerngruppe ',
        icon: '📚',
        clearAt: DateTime.fromMillisecondsSinceEpoch(
          1765000800 * 1000,
          isUtc: true,
        ),
      );
      await client.setStatusMessage(_credential, message: 'Demo: Ohne Ende');
      final List<RequestOptions> r = adapter.requests;
      expect(
        r.first.uri.path,
        '/ocs/v2.php/apps/user_status/api/v1/user_status/message/custom',
      );
      expect(r.first.method, 'PUT');
      expect(body(r.first), <String, Object?>{
        'statusIcon': '📚',
        'message': 'Demo: Lerngruppe',
        'clearAt': 1765000800,
      });
      expect(body(r.last), <String, Object?>{
        'statusIcon': null,
        'message': 'Demo: Ohne Ende',
        'clearAt': null,
      });
    });

    test(
      'a too long message or a letter as emoji is refused locally',
      () async {
        final (TalkHttpClient client, _Adapter adapter) = _client(
          (_) => _Reply(_ocs(statusJson())),
        );
        await expectLater(
          client.setStatusMessage(_credential, message: 'x' * 81),
          throwsA(const TalkFailure(TalkFailureKind.descriptionTooLong)),
        );
        await expectLater(
          client.setStatusMessage(_credential, message: 'Hi', icon: 'A'),
          throwsA(const TalkFailure(TalkFailureKind.invalidResponse)),
        );
        expect(adapter.requests, isEmpty);
      },
    );

    test('a ready-made message is a PUT of its id and clear time', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(statusJson(messageId: 'meeting'))),
      );
      final TalkUserStatus s = await client.setPredefinedStatus(
        _credential,
        'meeting',
        clearAt: DateTime.fromMillisecondsSinceEpoch(
          1765000800 * 1000,
          isUtc: true,
        ),
      );
      final RequestOptions r = adapter.requests.single;
      expect(
        r.uri.path,
        '/ocs/v2.php/apps/user_status/api/v1/user_status/message/predefined',
      );
      expect(body(r), <String, Object?>{
        'messageId': 'meeting',
        'clearAt': 1765000800,
      });
      expect(s.predefinedId, 'meeting');
    });

    test('clearing the message is a DELETE', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(<Object?>[])),
      );
      await client.clearStatusMessage(_credential);
      final RequestOptions r = adapter.requests.single;
      expect(r.method, 'DELETE');
      expect(
        r.uri.path,
        '/ocs/v2.php/apps/user_status/api/v1/user_status/message',
      );
    });

    test(
      'ready-made messages: hidden and malformed ones are dropped',
      () async {
        final (TalkHttpClient client, _) = _client(
          (_) => _Reply(
            _ocs(<Object?>[
              <String, Object?>{
                'id': 'meeting',
                'icon': '📅',
                'message': 'In einer Besprechung',
                'clearAt': <String, Object?>{'type': 'period', 'time': 3600},
                'visible': true,
              },
              <String, Object?>{
                'id': 'remote-work',
                'icon': '🏡',
                'message': 'Im Homeoffice',
                'clearAt': <String, Object?>{'type': 'end-of', 'time': 'day'},
              },
              <String, Object?>{
                'id': 'vacationing',
                'icon': '🌴',
                'message': 'Im Urlaub',
                'clearAt': null,
              },
              <String, Object?>{
                'id': 'call',
                'icon': '💬',
                'message': 'In einem Anruf',
                'clearAt': null,
                'visible': false,
              },
              <String, Object?>{'id': 'broken'},
            ]),
          ),
        );
        expect(
          await client.predefinedStatuses(_credential),
          const <TalkPredefinedStatus>[
            TalkPredefinedStatus(
              id: 'meeting',
              icon: '📅',
              message: 'In einer Besprechung',
              clear: TalkStatusClear.oneHour,
            ),
            TalkPredefinedStatus(
              id: 'remote-work',
              icon: '🏡',
              message: 'Im Homeoffice',
              clear: TalkStatusClear.today,
            ),
            TalkPredefinedStatus(
              id: 'vacationing',
              icon: '🌴',
              message: 'Im Urlaub',
            ),
          ],
        );
      },
    );

    test(
      'rooms ask for the status of the other person in direct chats',
      () async {
        final (TalkHttpClient client, _Adapter adapter) = _client(
          (_) => _Reply(
            _ocs(<Object?>[
              <String, Object?>{
                ..._roomJson('abcd2345', 'Demo Person', type: 1),
                'status': 'dnd',
                'statusIcon': '🎧',
                'statusMessage': 'Demo: Konzentriert',
                'statusClearAt': null,
              },
              <String, Object?>{
                ..._roomJson('efgh6789', 'Demo Gruppe'),
                'status': 'online',
              },
            ]),
          ),
        );
        final List<TalkRoom> rooms = await client.rooms(_credential);
        expect(
          adapter.requests.single.uri.queryParameters['includeStatus'],
          'true',
        );
        expect(
          rooms.first.peerStatus,
          const TalkUserStatus(
            presence: TalkPresence.dnd,
            icon: '🎧',
            message: 'Demo: Konzentriert',
          ),
        );
        // Groups have no one status.
        expect(rooms.last.peerStatus, isNull);
      },
    );

    test('shareFile refuses any upload folder outside /Talk without contacting the server', () async {
      final (TalkHttpClient client, _Adapter adapter) = _client(
        (_) => _Reply(_ocs(<String, Object?>{})),
      );
      final TalkUploadFile upload = TalkUploadFile(
        filename: 'demo.txt',
        mediaType: 'text/plain',
        length: 4,
        openRead: () =>
            Stream<Uint8List>.value(Uint8List.fromList(<int>[1, 2, 3, 4])),
      );
      for (final String bad in <String>[
        '/Documents',
        '/Talk/../Secret',
        'Talk',
      ]) {
        await expectLater(
          client.shareFile(_credential, 'abcd2345', upload, folder: bad),
          throwsA(const TalkFailure(TalkFailureKind.tlsOrHostRejected)),
          reason: bad,
        );
      }
      expect(adapter.requests, isEmpty);
    });

    test('searchUsers keeps partial results when one term fails transiently and excludes self case-insensitively', () async {
      final (TalkHttpClient client, _Adapter _) = _client((RequestOptions r) {
        final String? search = r.uri.queryParameters['search'];
        if (search == 'Lisa Meier') {
          return _Reply('', status: 503);
        }
        return _Reply(
          _ocs(<Object?>[
            <String, Object?>{
              'id': 'DEMO-STUDENT',
              'label': 'Demo Self',
              'source': 'users',
            },
            <String, Object?>{
              'id': 'demo-lisa',
              'label': 'Meier, Lisa',
              'source': 'users',
            },
          ]),
        );
      });

      final List<TalkUserSuggestion> results = await client.searchUsers(
        _credential,
        'Lisa Meier',
      );
      expect(results.map((TalkUserSuggestion s) => s.id), <String>[
        'demo-lisa',
      ]);
    });
  });
}
