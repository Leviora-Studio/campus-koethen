// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/features/nextcloud/data/nextcloud_dav_gateway.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_entry.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_contact_image.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_gateway.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_profile.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const NextcloudCredential _credential = NextcloudCredential(
  server: 'https://cloud.hs-anhalt.de',
  loginName: 'student',
  userId: 'student-id',
  appPassword: 'app-password',
);

void main() {
  group('user agent', () {
    // Login Flow v2 names the app password after the user agent of the
    // starting request; without one Nextcloud listed a cryptic
    // "Dart/… (dart:io)" under "Geräte & Sitzungen".
    test('the default client names the app', () {
      final Dio dio = NextcloudDavGateway.defaultDio();
      expect(
        dio.options.headers[HttpHeaders.userAgentHeader],
        kNextcloudUserAgent,
      );
      expect(kNextcloudUserAgent, startsWith('Campi Anhalt'));
    });

    test('is printable ASCII only', () {
      // dart:io sends a header's code units as raw bytes; the university's
      // Nextcloud answers a Latin-1 "ö" with 500.
      expect(
        kNextcloudUserAgent.codeUnits.every((int c) => c >= 0x20 && c <= 0x7E),
        isTrue,
        reason: kNextcloudUserAgent,
      );
    });
  });

  test('login flow pins both returned URLs to the configured origin', () async {
    final _Adapter adapter = _Adapter((RequestOptions request) {
      return _Response.json(<String, Object?>{
        'poll': <String, Object?>{
          'token': 'poll-secret',
          'endpoint': 'https://attacker.test/login/v2/poll',
        },
        'login': 'https://cloud.hs-anhalt.de/login/v2/flow/abc',
      });
    });

    await expectLater(
      _gateway(adapter).startLogin(),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test(
    'polls login, resolves DAV uid through OCS and never leaks auth early',
    () async {
      var polls = 0;
      final _Adapter adapter = _Adapter((RequestOptions request) {
        if (request.uri.path == '/index.php/login/v2') {
          expect(request.headers['authorization'], isNull);
          return _Response.json(<String, Object?>{
            'poll': <String, Object?>{
              'token': 'poll-secret',
              'endpoint': 'https://cloud.hs-anhalt.de/login/v2/poll',
            },
            'login': 'https://cloud.hs-anhalt.de/login/v2/flow/abc',
          });
        }
        if (request.uri.path == '/login/v2/poll') {
          expect(request.headers['authorization'], isNull);
          polls++;
          if (polls == 1) return const _Response('', 404);
          return _Response.json(<String, Object?>{
            'server': 'https://cloud.hs-anhalt.de',
            'loginName': 'student-login',
            'appPassword': 'issued-secret',
          });
        }
        if (request.uri.path == '/ocs/v2.php/cloud/user') {
          expect(request.headers['authorization'], startsWith('Basic '));
          expect(request.headers['OCS-APIRequest'], 'true');
          return _Response.json(<String, Object?>{
            'ocs': <String, Object?>{
              'meta': <String, Object?>{'statuscode': 100},
              'data': <String, Object?>{'id': 'actual-dav-uid'},
            },
          });
        }
        throw StateError('Unexpected ${request.method} ${request.path}');
      });
      final NextcloudDavGateway gateway = _gateway(adapter);

      final start = await gateway.startLogin();
      final NextcloudCredential credential = await gateway.completeLogin(
        start,
        canceled: Completer<void>().future,
      );

      expect(credential.loginName, 'student-login');
      expect(credential.userId, 'actual-dav-uid');
      expect(credential.appPassword, 'issued-secret');
      expect(polls, 2);
    },
  );

  group(
    'a poll that cannot reach the server while the browser is in front',
    () {
      // Android 15+ blocks the network of an app in the background. While the
      // student signs in in the browser, every poll fails with a socket error;
      // once they come back, the next poll collects the app password.
      final NextcloudLoginStart start = NextcloudLoginStart(
        loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/id'),
        pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
        pollToken: 'poll-secret',
      );

      for (final (String name, DioException Function(RequestOptions) blocked)
          in <(String, DioException Function(RequestOptions))>[
            (
              'blocked socket',
              (RequestOptions request) => DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
                error: const SocketException('Operation not permitted'),
              ),
            ),
            (
              'failed host lookup',
              (RequestOptions request) => DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
                error: const SocketException('Failed host lookup'),
              ),
            ),
            (
              'connect timeout',
              (RequestOptions request) => DioException(
                requestOptions: request,
                type: DioExceptionType.connectionTimeout,
              ),
            ),
          ]) {
        test('keeps polling after a $name', () async {
          var polls = 0;
          final _Adapter adapter = _Adapter((RequestOptions request) {
            if (request.uri.path == '/login/v2/poll') {
              polls++;
              if (polls <= 2) throw blocked(request);
              return _Response.json(<String, Object?>{
                'server': 'https://cloud.hs-anhalt.de',
                'loginName': 'student-login',
                'appPassword': 'issued-secret',
              });
            }
            if (request.uri.path == '/ocs/v2.php/cloud/user') {
              return _Response.json(<String, Object?>{
                'ocs': <String, Object?>{
                  'meta': <String, Object?>{'statuscode': 100},
                  'data': <String, Object?>{'id': 'actual-dav-uid'},
                },
              });
            }
            throw StateError('Unexpected ${request.method} ${request.path}');
          });

          final NextcloudCredential credential = await _gateway(adapter)
              .completeLogin(start, canceled: Completer<void>().future);

          expect(credential.userId, 'actual-dav-uid');
          expect(credential.appPassword, 'issued-secret');
          expect(polls, 3);
        });
      }

      test('still stops at once on a rejected TLS handshake', () async {
        var polls = 0;
        final _Adapter adapter = _Adapter((RequestOptions request) {
          polls++;
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionError,
            error: const HandshakeException('certificate rejected'),
          );
        });

        await expectLater(
          _gateway(adapter)
              .completeLogin(start, canceled: Completer<void>().future),
          throwsA(
            const NextcloudFailure(NextcloudFailureKind.tlsOrHostRejected),
          ),
        );
        expect(polls, 1);
      });

      test(
        'times out instead of failing when the network never returns',
        () async {
          final _Adapter adapter = _Adapter((RequestOptions request) {
            throw DioException(
              requestOptions: request,
              type: DioExceptionType.connectionError,
              error: const SocketException('Operation not permitted'),
            );
          });

          await expectLater(
            _gateway(adapter)
                .completeLogin(start, canceled: Completer<void>().future),
            throwsA(const NextcloudFailure(NextcloudFailureKind.loginTimedOut)),
          );
        },
      );

      test('a cancel during the blocked phase stops the polling', () async {
        final Completer<void> canceled = Completer<void>();
        var polls = 0;
        final _Adapter adapter = _Adapter((RequestOptions request) {
          polls++;
          if (polls == 2) canceled.complete();
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionError,
            error: const SocketException('Operation not permitted'),
          );
        });

        await expectLater(
          _gateway(adapter).completeLogin(start, canceled: canceled.future),
          throwsA(const NextcloudFailure(NextcloudFailureKind.canceled)),
        );
        expect(polls, 2);
      });
    },
  );

  test('revokes an issued app password when uid resolution fails', () async {
    var revocations = 0;
    final _Adapter adapter = _Adapter((RequestOptions request) {
      if (request.uri.path == '/login/v2/poll') {
        return _Response.json(<String, Object?>{
          'server': 'https://cloud.hs-anhalt.de',
          'loginName': 'student-login',
          'appPassword': 'issued-secret',
        });
      }
      if (request.uri.path == '/ocs/v2.php/cloud/user') {
        return const _Response('', 503);
      }
      if (request.uri.path == '/ocs/v2.php/core/apppassword') {
        revocations++;
        expect(request.method, 'DELETE');
        expect(request.headers['authorization'], startsWith('Basic '));
        return _Response.json(<String, Object?>{
          'ocs': <String, Object?>{
            'meta': <String, Object?>{'statuscode': 100},
            'data': <String, Object?>{},
          },
        });
      }
      throw StateError('Unexpected ${request.method} ${request.path}');
    });
    final NextcloudDavGateway gateway = _gateway(adapter);

    await expectLater(
      gateway.completeLogin(
        NextcloudLoginStart(
          loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/id'),
          pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
          pollToken: 'poll-secret',
        ),
        canceled: Completer<void>().future,
      ),
      throwsA(const NextcloudFailure(NextcloudFailureKind.serviceUnavailable)),
    );
    expect(revocations, 1);
  });

  test('revokes an issued app password when the server field drifts', () async {
    var revocations = 0;
    final _Adapter adapter = _Adapter((RequestOptions request) {
      if (request.uri.path == '/login/v2/poll') {
        return _Response.json(<String, Object?>{
          'server': 'https://unexpected.example',
          'loginName': 'student-login',
          'appPassword': 'issued-secret',
        });
      }
      if (request.uri.path == '/ocs/v2.php/core/apppassword') {
        revocations++;
        return _Response.json(<String, Object?>{
          'ocs': <String, Object?>{
            'meta': <String, Object?>{'statuscode': 100},
            'data': <String, Object?>{},
          },
        });
      }
      throw StateError('Unexpected ${request.method} ${request.path}');
    });

    await expectLater(
      _gateway(adapter).completeLogin(
        NextcloudLoginStart(
          loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/id'),
          pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
          pollToken: 'poll-secret',
        ),
        canceled: Completer<void>().future,
      ),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
    expect(revocations, 1);
  });

  test(
    'revokes an issued app password when the server field is missing',
    () async {
      // The poll answer hands out the app password exactly once. An answer
      // that lacks `server` is refused, and the password must not stay behind.
      var revocations = 0;
      final _Adapter adapter = _Adapter((RequestOptions request) {
        if (request.uri.path == '/login/v2/poll') {
          return _Response.json(<String, Object?>{
            'loginName': 'student-login',
            'appPassword': 'issued-secret',
          });
        }
        if (request.uri.path == '/ocs/v2.php/core/apppassword') {
          revocations++;
          expect(request.method, 'DELETE');
          return _Response.json(<String, Object?>{
            'ocs': <String, Object?>{
              'meta': <String, Object?>{'statuscode': 100},
              'data': <String, Object?>{},
            },
          });
        }
        throw StateError('Unexpected ${request.method} ${request.path}');
      });

      await expectLater(
        _gateway(adapter).completeLogin(
          NextcloudLoginStart(
            loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/id'),
            pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
            pollToken: 'poll-secret',
          ),
          canceled: Completer<void>().future,
        ),
        throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
      );
      expect(revocations, 1);
    },
  );

  group('cancelling while a poll is in flight', () {
    final NextcloudLoginStart start = NextcloudLoginStart(
      loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/id'),
      pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
      pollToken: 'poll-secret',
    );

    test(
      'revokes an app password whose 200 arrives after the cancel',
      () async {
        final Completer<void> pollStarted = Completer<void>();
        final Completer<_Response> pollAnswer = Completer<_Response>();
        final List<Object?> revocations = <Object?>[];
        final _Adapter adapter = _Adapter((RequestOptions request) {
          if (request.uri.path == '/login/v2/poll') {
            pollStarted.complete();
            return pollAnswer.future;
          }
          if (request.uri.path == '/ocs/v2.php/core/apppassword') {
            expect(request.method, 'DELETE');
            revocations.add(request.headers['authorization']);
            return _Response.json(<String, Object?>{
              'ocs': <String, Object?>{
                'meta': <String, Object?>{'statuscode': 100},
                'data': <String, Object?>{},
              },
            });
          }
          throw StateError('Unexpected ${request.method} ${request.path}');
        });
        final Completer<void> canceled = Completer<void>();

        final Future<NextcloudCredential> login = _gateway(adapter)
            .completeLogin(start, canceled: canceled.future);
        await pollStarted.future;
        canceled.complete();
        // Nextcloud answers this one poll with the freshly issued password and
        // forgets the flow: nobody can fetch it again.
        pollAnswer.complete(
          _Response.json(<String, Object?>{
            'server': 'https://cloud.hs-anhalt.de',
            'loginName': 'student-login',
            'appPassword': 'issued-secret',
          }),
        );

        await expectLater(
          login,
          throwsA(const NextcloudFailure(NextcloudFailureKind.canceled)),
        );
        expect(revocations, <Object?>[
          'Basic ${base64Encode(utf8.encode('student-login:issued-secret'))}',
        ]);
      },
    );

    test('stops after a pending 404 without revoking anything', () async {
      final Completer<void> pollStarted = Completer<void>();
      final Completer<_Response> pollAnswer = Completer<_Response>();
      var polls = 0;
      final _Adapter adapter = _Adapter((RequestOptions request) {
        if (request.uri.path == '/login/v2/poll') {
          polls++;
          pollStarted.complete();
          return pollAnswer.future;
        }
        throw StateError('Unexpected ${request.method} ${request.path}');
      });
      final Completer<void> canceled = Completer<void>();

      final Future<NextcloudCredential> login = _gateway(adapter)
          .completeLogin(start, canceled: canceled.future);
      await pollStarted.future;
      canceled.complete();
      pollAnswer.complete(const _Response('', 404));

      await expectLater(
        login,
        throwsA(const NextcloudFailure(NextcloudFailureKind.canceled)),
      );
      expect(polls, 1);
    });
  });

  test('lists one folder and file through a Depth 1 PROPFIND', () async {
    final _Adapter adapter = _Adapter((RequestOptions request) {
      expect(request.method, 'PROPFIND');
      expect(request.headers['Depth'], '1');
      expect(request.headers['authorization'], startsWith('Basic '));
      return const _Response(_multistatus, 207, <String, List<String>>{
        'content-type': <String>['application/xml'],
      });
    });

    final entries = await _gateway(adapter)
        .listFolder(_credential, '/Documents');

    expect(entries, hasLength(2));
    expect(entries.first.isDirectory, isTrue);
    expect(entries.first.path, '/Documents/Notes');
    expect(entries.last.name, 'Übung 1.pdf');
    expect(entries.last.sizeBytes, 42);
    expect(entries.last.modifiedAt, DateTime.utc(2026, 10, 4, 10));
  });

  test('does not consume properties from a failed DAV propstat', () async {
    final String body = _multistatus.replaceFirst(
      '<d:status>HTTP/1.1 200 OK</d:status></d:propstat>\n  </d:response>\n</d:multistatus>',
      '<d:status>HTTP/1.1 404 Not Found</d:status></d:propstat>\n  </d:response>\n</d:multistatus>',
    );
    final _Adapter adapter = _Adapter(
      (_) => _Response(body, 207, const <String, List<String>>{
        'content-type': <String>['application/xml'],
      }),
    );

    await expectLater(
      _gateway(adapter).listFolder(_credential, '/Documents'),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test('rejects malformed numeric DAV metadata instead of hiding it', () async {
    final String body = _multistatus.replaceFirst(
      '<d:getcontentlength>42</d:getcontentlength>',
      '<d:getcontentlength>not-a-number</d:getcontentlength>',
    );
    final _Adapter adapter = _Adapter(
      (_) => _Response(body, 207, const <String, List<String>>{
        'content-type': <String>['application/xml'],
      }),
    );

    await expectLater(
      _gateway(adapter).listFolder(_credential, '/Documents'),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test('rejects malformed DAV timestamps instead of hiding them', () async {
    final String body = _multistatus.replaceFirst(
      'Sun, 04 Oct 2026 10:00:00 GMT',
      'definitely-not-a-date',
    );
    final _Adapter adapter = _Adapter(
      (_) => _Response(body, 207, const <String, List<String>>{
        'content-type': <String>['application/xml'],
      }),
    );

    await expectLater(
      _gateway(adapter).listFolder(_credential, '/Documents'),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test('rejects a DAV response that escapes the user root', () async {
    final String body = _multistatus.replaceFirst(
      '/remote.php/dav/files/student-id/Documents/Notes/',
      '/remote.php/dav/files/another-user/private/',
    );
    final _Adapter adapter = _Adapter(
      (_) => _Response(body, 207, const <String, List<String>>{
        'content-type': <String>['application/xml'],
      }),
    );

    await expectLater(
      _gateway(adapter).listFolder(_credential, '/Documents'),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test('rejects a multistatus body with a non-XML media type', () async {
    final _Adapter adapter = _Adapter(
      (_) => const _Response(_multistatus, 207, <String, List<String>>{
        'content-type': <String>['text/html'],
      }),
    );

    await expectLater(
      _gateway(adapter).listFolder(_credential, '/Documents'),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test('rejects XML declarations that can expand custom entities', () async {
    final String body = _multistatus.replaceFirst(
      '<d:multistatus',
      '<!DOCTYPE d:multistatus [<!ENTITY x "content">]><d:multistatus',
    );
    final _Adapter adapter = _Adapter(
      (_) => _Response(body, 207, const <String, List<String>>{
        'content-type': <String>['application/xml'],
      }),
    );

    await expectLater(
      _gateway(adapter).listFolder(_credential, '/Documents'),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test(
    'enforces the Login Flow lifetime independently of poll count',
    () async {
      var requests = 0;
      final _Adapter adapter = _Adapter((_) {
        requests++;
        return const _Response('', 404);
      });
      final Dio dio = Dio(
        BaseOptions(validateStatus: (_) => true, followRedirects: false),
      )..httpClientAdapter = adapter;
      final NextcloudDavGateway gateway = NextcloudDavGateway(
        dio: dio,
        profile: const NextcloudProfile(),
        pollInterval: Duration.zero,
        loginTimeout: Duration.zero,
      );

      await expectLater(
        gateway.completeLogin(
          NextcloudLoginStart(
            loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/id'),
            pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
            pollToken: 'poll-secret',
          ),
          canceled: Completer<void>().future,
        ),
        throwsA(const NextcloudFailure(NextcloudFailureKind.loginTimedOut)),
      );
      expect(requests, 0);
    },
  );

  test(
    'classifies TLS handshake failures separately from offline errors',
    () async {
      final _Adapter adapter = _Adapter((RequestOptions request) {
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
          error: const HandshakeException('certificate rejected'),
        );
      });

      await expectLater(
        _gateway(adapter).startLogin(),
        throwsA(const NextcloudFailure(NextcloudFailureKind.tlsOrHostRejected)),
      );
    },
  );

  test('rejects a declared download above the in-memory limit', () async {
    final _Adapter adapter = _Adapter(
      (_) => const _Response('ignored', 200, <String, List<String>>{
        'content-length': <String>['26214401'],
        'content-type': <String>['application/pdf'],
      }),
    );

    await expectLater(
      _gateway(adapter).downloadFile(
        _credential,
        const NextcloudEntry(
          path: '/large.pdf',
          name: 'large.pdf',
          isDirectory: false,
        ),
      ),
      throwsA(const NextcloudFailure(NextcloudFailureKind.fileTooLarge)),
    );
  });

  test('rejects a malformed declared download length', () async {
    final _Adapter adapter = _Adapter(
      (_) => const _Response('ignored', 200, <String, List<String>>{
        'content-length': <String>['not-a-number'],
        'content-type': <String>['application/pdf'],
      }),
    );

    await expectLater(
      _gateway(adapter).downloadFile(
        _credential,
        const NextcloudEntry(
          path: '/document.pdf',
          name: 'document.pdf',
          isDirectory: false,
        ),
      ),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
  });

  test('uploads a stream to the selected folder without overwriting', () async {
    late RequestOptions captured;
    final _Adapter adapter = _Adapter((RequestOptions request) {
      captured = request;
      return const _Response('', 201);
    });

    await _gateway(adapter).uploadFile(
      _credential,
      directoryPath: '/Documents',
      file: NextcloudUploadFile(
        filename: 'notes.txt',
        mediaType: 'text/plain',
        length: 5,
        openRead: () =>
            Stream<Uint8List>.value(Uint8List.fromList(utf8.encode('hello'))),
      ),
    );

    expect(captured.method, 'PUT');
    expect(
      captured.uri,
      Uri.parse(
        'https://cloud.hs-anhalt.de/remote.php/dav/files/student-id/Documents/notes.txt',
      ),
    );
    expect(captured.headers['If-None-Match'], '*');
    expect(captured.headers[Headers.contentLengthHeader], 5);
    expect(adapter.requestBytes, utf8.encode('hello'));
  });

  test(
    'classifies an existing upload destination without overwriting',
    () async {
      final _Adapter adapter = _Adapter((_) => const _Response('', 412));

      await expectLater(
        _gateway(adapter).uploadFile(
          _credential,
          directoryPath: '/',
          file: NextcloudUploadFile(
            filename: 'existing.txt',
            mediaType: 'text/plain',
            length: 0,
            openRead: () => const Stream<Uint8List>.empty(),
          ),
        ),
        throwsA(const NextcloudFailure(NextcloudFailureKind.alreadyExists)),
      );
    },
  );

  test('rejects an upload filename containing a path separator', () async {
    var requests = 0;
    final _Adapter adapter = _Adapter((_) {
      requests++;
      return const _Response('', 201);
    });

    await expectLater(
      _gateway(adapter).uploadFile(
        _credential,
        directoryPath: '/',
        file: NextcloudUploadFile(
          filename: '../private.txt',
          mediaType: 'text/plain',
          length: 0,
          openRead: () => const Stream<Uint8List>.empty(),
        ),
      ),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidFileName)),
    );
    expect(requests, 0);
  });

  test('deletes exactly the selected DAV entry', () async {
    late RequestOptions captured;
    final _Adapter adapter = _Adapter((RequestOptions request) {
      captured = request;
      return const _Response('', 204);
    });

    await _gateway(adapter).deleteEntry(
      _credential,
      const NextcloudEntry(
        path: '/Documents/old.txt',
        name: 'old.txt',
        isDirectory: false,
      ),
    );

    expect(captured.method, 'DELETE');
    expect(
      captured.uri,
      Uri.parse(
        'https://cloud.hs-anhalt.de/remote.php/dav/files/student-id/Documents/old.txt',
      ),
    );
  });

  test('the listing carries each entry\'s ETag and asks for it', () async {
    late RequestOptions captured;
    final String body = _multistatus.replaceFirst(
      '<d:displayname>Übung 1.pdf</d:displayname>',
      '<d:displayname>Übung 1.pdf</d:displayname><d:getetag>"demo-etag-1"</d:getetag>',
    );
    final _Adapter adapter = _Adapter((RequestOptions request) {
      captured = request;
      return _Response(body, 207, const <String, List<String>>{
        'content-type': <String>['application/xml'],
      });
    });

    final entries = await _gateway(adapter)
        .listFolder(_credential, '/Documents');

    expect(utf8.decode(adapter.requestBytes), contains('<d:getetag/>'));
    expect(captured.method, 'PROPFIND');
    expect(entries.last.etag, '"demo-etag-1"');
    expect(entries.first.etag, isNull, reason: 'none listed, none invented');
  });

  test('a malformed ETag is dropped, not trusted', () async {
    final String body = _multistatus.replaceFirst(
      '<d:displayname>Übung 1.pdf</d:displayname>',
      '<d:displayname>Übung 1.pdf</d:displayname><d:getetag>no quotes</d:getetag>',
    );
    final _Adapter adapter = _Adapter(
      (_) => _Response(body, 207, const <String, List<String>>{
        'content-type': <String>['application/xml'],
      }),
    );

    final entries = await _gateway(adapter)
        .listFolder(_credential, '/Documents');

    expect(entries.last.etag, isNull);
  });

  test('a file delete is bound to the listed version of the file', () async {
    late RequestOptions captured;
    final _Adapter adapter = _Adapter((RequestOptions request) {
      captured = request;
      return const _Response('', 204);
    });

    await _gateway(adapter).deleteEntry(
      _credential,
      const NextcloudEntry(
        path: '/Documents/old.txt',
        name: 'old.txt',
        isDirectory: false,
        etag: '"demo-etag-old"',
      ),
    );

    expect(captured.method, 'DELETE');
    expect(captured.headers['If-Match'], '"demo-etag-old"');
  });

  group('a folder delete', () {
    // WebDAV servers compare If-Match only for files, so the folder's own
    // ETag, which changes with its content, is looked up right before.
    String folderStatus(String etag) =>
        '''<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
    <d:href>/remote.php/dav/files/student-id/Documents/Notes/</d:href>
    <d:propstat>
      <d:prop><d:getetag>$etag</d:getetag><d:resourcetype><d:collection/></d:resourcetype></d:prop>
      <d:status>HTTP/1.1 200 OK</d:status>
    </d:propstat>
  </d:response>
</d:multistatus>''';
    const NextcloudEntry folder = NextcloudEntry(
      path: '/Documents/Notes',
      name: 'Notes',
      isDirectory: true,
      etag: '"demo-folder-etag"',
    );

    test('goes ahead while the folder is as listed', () async {
      final List<RequestOptions> requests = <RequestOptions>[];
      final _Adapter adapter = _Adapter((RequestOptions request) {
        requests.add(request);
        if (request.method == 'PROPFIND') {
          return _Response(
            folderStatus('"demo-folder-etag"'),
            207,
            const <String, List<String>>{
              'content-type': <String>['application/xml'],
            },
          );
        }
        return const _Response('', 204);
      });

      await _gateway(adapter).deleteEntry(_credential, folder);

      expect(requests.map((r) => r.method), <String>['PROPFIND', 'DELETE']);
      expect(requests.first.headers['Depth'], '0');
      expect(requests.first.uri, requests.last.uri);
      expect(requests.last.headers.containsKey('If-Match'), isFalse);
    });

    test('stops when something in the folder changed', () async {
      final List<String> methods = <String>[];
      final _Adapter adapter = _Adapter((RequestOptions request) {
        methods.add(request.method);
        return _Response(
          folderStatus('"demo-folder-etag-2"'),
          207,
          const <String, List<String>>{
            'content-type': <String>['application/xml'],
          },
        );
      });

      await expectLater(
        _gateway(adapter).deleteEntry(_credential, folder),
        throwsA(const NextcloudFailure(NextcloudFailureKind.changedOnServer)),
      );
      expect(methods, <String>['PROPFIND']);
    });

    test('stops when the folder is gone', () async {
      final List<String> methods = <String>[];
      final _Adapter adapter = _Adapter((RequestOptions request) {
        methods.add(request.method);
        return const _Response('', 404);
      });

      await expectLater(
        _gateway(adapter).deleteEntry(_credential, folder),
        throwsA(const NextcloudFailure(NextcloudFailureKind.changedOnServer)),
      );
      expect(methods, <String>['PROPFIND']);
    });
  });

  test('an entry changed since the listing is not deleted', () async {
    final _Adapter adapter = _Adapter((_) => const _Response('', 412));

    await expectLater(
      _gateway(adapter).deleteEntry(
        _credential,
        const NextcloudEntry(
          path: '/Documents/old.txt',
          name: 'old.txt',
          isDirectory: false,
          etag: '"demo-etag-old"',
        ),
      ),
      throwsA(const NextcloudFailure(NextcloudFailureKind.changedOnServer)),
    );
  });

  test('an oversized listing is refused while it is still arriving', () async {
    var chunksSent = 0;
    Stream<Uint8List> endless() async* {
      final Uint8List chunk = Uint8List.fromList(
        List<int>.filled(64 * 1024, 0x20),
      );
      yield Uint8List.fromList(utf8.encode('<?xml version="1.0"?>'));
      for (var i = 0; i < 1024; i++) {
        // One chunk per turn of the event loop, as a network delivers them.
        await Future<void>.delayed(Duration.zero);
        chunksSent++;
        yield chunk;
      }
    }

    final _StreamAdapter adapter = _StreamAdapter(
      (_) => ResponseBody(
        endless(),
        207,
        headers: <String, List<String>>{
          'content-type': <String>['application/xml'],
        },
      ),
    );

    await expectLater(
      _gateway(adapter).listFolder(_credential, '/Documents'),
      throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
    );
    // 64 MiB on offer; the transfer stops a little past the 4 MiB limit and
    // does not run on in the background after the refusal.
    final int atRefusal = chunksSent;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(atRefusal, lessThan(80));
    expect(chunksSent - atRefusal, lessThanOrEqualTo(1));
  });

  group('an answer that is refused stops arriving', () {
    // Dio keeps reading a streamed body it handed out until its request is
    // canceled. An answer turned away before or while it is read must not
    // run on in the background.
    Future<void> expectStopped(
      _PacedBody body,
      Future<Object?> call,
      NextcloudFailureKind kind,
    ) async {
      await expectLater(call, throwsA(NextcloudFailure(kind)));
      final int atRefusal = body.sent;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(body.sent - atRefusal, lessThanOrEqualTo(1));
      expect(body.sent, lessThan(body.chunks));
    }

    const NextcloudEntry file = NextcloudEntry(
      path: '/large.pdf',
      name: 'large.pdf',
      isDirectory: false,
    );

    for (final (int status, String type, NextcloudFailureKind kind)
        in <(int, String, NextcloudFailureKind)>[
          (403, 'text/html', NextcloudFailureKind.permissionDenied),
          (500, 'text/html', NextcloudFailureKind.serviceUnavailable),
          (207, 'text/html', NextcloudFailureKind.invalidResponse),
        ]) {
      test('a listing answered $status $type', () async {
        final _PacedBody body = _PacedBody();
        final _StreamAdapter adapter = _StreamAdapter(
          (_) => body.response(status, type),
        );

        await expectStopped(
          body,
          _gateway(adapter).listFolder(_credential, '/Documents'),
          kind,
        );
      });
    }

    test('a download that is not allowed', () async {
      final _PacedBody body = _PacedBody();
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(403, 'text/html'),
      );

      await expectStopped(
        body,
        _gateway(adapter).downloadFile(_credential, file),
        NextcloudFailureKind.permissionDenied,
      );
    });

    test('a download that declares too many bytes', () async {
      final _PacedBody body = _PacedBody();
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(
          200,
          'application/pdf',
          length: kMaxInMemoryPreviewBytes + 1,
        ),
      );

      await expectStopped(
        body,
        _gateway(adapter).downloadFile(_credential, file),
        NextcloudFailureKind.fileTooLarge,
      );
    });

    test('a download that grows past the limit while it arrives', () async {
      // 32 MiB on offer without a declared length: refused at 25 MiB.
      final _PacedBody body = _PacedBody(chunks: 512);
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(200, 'application/pdf'),
      );

      await expectStopped(
        body,
        _gateway(adapter).downloadFile(_credential, file),
        NextcloudFailureKind.fileTooLarge,
      );
    });

    test('the folder check before a delete', () async {
      final _PacedBody body = _PacedBody();
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(500, 'text/html'),
      );

      await expectStopped(
        body,
        _gateway(adapter).deleteEntry(
          _credential,
          const NextcloudEntry(
            path: '/Documents/Notes',
            name: 'Notes',
            isDirectory: true,
            etag: '"demo-folder-etag"',
          ),
        ),
        NextcloudFailureKind.deleteFailed,
      );
    });

    test('the ownership check of the contact image folder', () async {
      final _PacedBody body = _PacedBody();
      final _StreamAdapter adapter = _StreamAdapter(
        (RequestOptions request) => request.method == 'MKCOL'
            ? ResponseBody.fromBytes(const <int>[], 405)
            : body.response(500, 'text/html'),
      );

      await expectStopped(
        body,
        _gateway(adapter).uploadContactImage(
          _credential,
          'contact-card-00000000000000000000000000000000.png',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a+YQAAAAASUVORK5CYII=',
          ),
        ),
        NextcloudFailureKind.uploadFailed,
      );
    });

    test('a login start response that grows past the JSON limit', () async {
      final _PacedBody body = _PacedBody(chunks: 64);
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(200, 'application/json'),
      );

      await expectStopped(
        body,
        _gateway(adapter).startLogin(),
        NextcloudFailureKind.invalidResponse,
      );
    });

    test('a login poll response that grows past the JSON limit', () async {
      final _PacedBody body = _PacedBody(chunks: 64);
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(200, 'application/json'),
      );
      final NextcloudLoginStart start = NextcloudLoginStart(
        loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/id'),
        pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
        pollToken: 'poll-secret',
      );

      await expectStopped(
        body,
        _gateway(adapter)
            .completeLogin(start, canceled: Completer<void>().future),
        NextcloudFailureKind.invalidResponse,
      );
    });

    test('a contact share response that grows past the JSON limit', () async {
      final _PacedBody body = _PacedBody(chunks: 64);
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(200, 'application/json'),
      );

      await expectStopped(
        body,
        _gateway(adapter).shareContactImage(
          _credential,
          'contact-card-00000000000000000000000000000000.png',
          ContactImageExpiry.afterCreation(DateTime(2026, 12, 31)),
        ),
        NextcloudFailureKind.invalidResponse,
      );
    });

    test('a delete response whose unread error body is huge', () async {
      final _PacedBody body = _PacedBody(chunks: 64);
      final _StreamAdapter adapter = _StreamAdapter(
        (_) => body.response(500, 'text/html'),
      );

      await expectStopped(
        body,
        _gateway(adapter).deleteEntry(_credential, file),
        NextcloudFailureKind.deleteFailed,
      );
    });
  });

  test('contact image shares require an exact confirmed expiry and read-only access', () async {
    const filename = 'contact-card-00000000000000000000000000000000.png';
    final expiry = ContactImageExpiry.afterCreation(DateTime(2026, 12, 31));
    for (final (expiration, permissions, accepted) in [
      ('2027-01-03 00:00:00', 1, true),
      ('2027-01-03 23:59:59', 1, true),
      ('2027-01-03 23:59:59', 17, true),
      ('2027-01-03 23:59:59', 19, false),
      ('2027-01-03 23:59:59', 16, false),
      ('2027-01-04 23:59:59', 1, false),
      (null, 1, false),
      ('2027-01-03 23:59:59', 3, false),
    ]) {
      final revoked = <String>[];
      final gateway = _gateway(
        _Adapter((request) {
          if (request.method == 'DELETE') {
            revoked.add(request.uri.pathSegments.last);
            return _Response.json({
              'ocs': {
                'meta': {'statuscode': 200},
                'data': <String, Object?>{},
              },
            });
          }
          expect(request.data, {
            'path': '$contactImageDirectory/$filename',
            'shareType': '3',
            'permissions': '1',
            'expireDate': '2027-01-03',
          });
          return _Response.json({
            'ocs': {
              'meta': {'statuscode': 200},
              'data': {
                'id': 42,
                'url': 'https://cloud.hs-anhalt.de/s/DemoToken',
                'share_type': 3,
                'uid_file_owner': _credential.userId,
                'item_type': 'file',
                'permissions': permissions,
                'path': '$contactImageDirectory/$filename',
                'expiration': expiration,
              },
            },
          });
        }),
      );
      final result = gateway.shareContactImage(_credential, filename, expiry);
      if (accepted) {
        final share = await result;
        expect(share.shareId, 42);
        expect(share.expiry.value, '2027-01-03');
        expect(
          share.expiry.isDue(DateTime(2027, 1, 3, 12)),
          expiration == '2027-01-03 00:00:00',
        );
        expect(share.expiry.isDue(DateTime(2027, 1, 4)), isTrue);
        expect(revoked, isEmpty);
      } else {
        await expectLater(result, throwsA(isA<NextcloudFailure>()));
        // A link the server did create must not outlive the refusal.
        expect(revoked, ['42']);
      }
    }
  });

  test(
    'contact image retrieval rejects expiry, wrong type and redirect targets',
    () async {
      final link = Uri.parse('https://cloud.hs-anhalt.de/s/DemoToken');
      for (final response in [
        const _Response('', 404),
        const _Response('<html>', 200, {
          'content-type': ['text/html'],
        }),
        const _Response('not an image', 200, {
          'content-type': ['image/png'],
        }),
        const _Response('', 200, {
          'content-type': ['image/png'],
          'content-length': ['2097153'],
        }),
        const _Response('', 302, {
          'location': ['https://example.org/public.php/dav/files/DemoToken'],
        }),
        const _Response('', 302, {
          'location': ['/public.php/dav/files/OtherToken'],
        }),
      ]) {
        var calls = 0;
        final gateway = _gateway(
          _Adapter((request) {
            calls++;
            expect(request.uri.path, '/s/DemoToken/download');
            expect(request.headers['authorization'], isNull);
            return response;
          }),
        );
        await expectLater(
          gateway.downloadContactImage(link),
          throwsA(isA<NextcloudFailure>()),
        );
        expect(calls, 1);
      }
    },
  );

  test(
    'contact image download follows only public DAV on the same origin',
    () async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a+YQAAAAASUVORK5CYII=',
      );
      final calls = <String>[];
      final gateway = _gateway(
        _Adapter((request) {
          expect(request.headers['authorization'], isNull);
          expect(request.headers['cookie'], isNull);
          expect(request.followRedirects, isFalse);
          calls.add(request.uri.path);
          if (calls.length == 1) {
            return const _Response('', 302, {
              'location': [
                'https://cloud.hs-anhalt.de/public.php/dav/files/DemoToken',
              ],
            });
          }
          return _Response.bytes(png, 200, {
            'content-type': ['image/png'],
            'content-length': ['${png.length}'],
          });
        }),
      );
      expect(
        await gateway.downloadContactImage(
          Uri.parse('https://cloud.hs-anhalt.de/index.php/s/DemoToken'),
        ),
        png,
      );
      expect(calls, [
        '/index.php/s/DemoToken/download',
        '/public.php/dav/files/DemoToken',
      ]);
    },
  );

  test(
    'contact upload creates both dedicated folders and never overwrites',
    () async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a+YQAAAAASUVORK5CYII=',
      );
      const filename = 'contact-card-00000000000000000000000000000000.png';
      final methods = <String>[];
      final adapter = _Adapter((request) {
        expect(request.headers['authorization'], startsWith('Basic '));
        expect(request.followRedirects, isFalse);
        methods.add(request.method);
        final path = request.uri.pathSegments.skip(4).toList();
        if (methods.length == 1) {
          expect(path, ['ZZ-Campi Anhalt']);
          return const _Response('', 405);
        }
        if (methods.length == 2) {
          expect(request.headers['Depth'], '0');
          expect(path, ['ZZ-Campi Anhalt']);
          return _folderOwnership('ZZ-Campi%20Anhalt');
        }
        if (methods.length == 3) {
          expect(path, ['ZZ-Campi Anhalt', 'Freigegebene Bilder']);
          return const _Response('', 201);
        }
        if (methods.length == 4) {
          expect(path, ['ZZ-Campi Anhalt', 'Freigegebene Bilder']);
          return _folderOwnership('ZZ-Campi%20Anhalt/Freigegebene%20Bilder');
        }
        expect(request.headers['If-None-Match'], '*');
        expect(path, ['ZZ-Campi Anhalt', 'Freigegebene Bilder', filename]);
        return const _Response('', 201);
      });
      await _gateway(adapter).uploadContactImage(_credential, filename, png);
      expect(methods, ['MKCOL', 'PROPFIND', 'MKCOL', 'PROPFIND', 'PUT']);
      expect(adapter.requestBytes, png);
    },
  );

  test('contact upload refuses a folder of the same name that is not the '
      'account\'s own, before anything is written into it', () async {
    // Another account can share a folder named like the app's and
    // Nextcloud mounts it in the root, where MKCOL then answers 405 as
    // for an own folder: the picture would land in their storage.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a+YQAAAAASUVORK5CYII=',
    );
    const filename = 'contact-card-00000000000000000000000000000000.png';
    for (final (owner, permissions) in <(String?, String)>[
      ('someone-else', 'SRGDNVCK'),
      ('student-id', 'SRGDNVCK'),
      ('student-id', 'MRGDNVCK'),
      (null, 'RGDNVCK'),
    ]) {
      final methods = <String>[];
      final gateway = _gateway(
        _Adapter((request) {
          methods.add(request.method);
          if (request.method == 'MKCOL') return const _Response('', 405);
          return _folderOwnership(
            'ZZ-Campi%20Anhalt',
            owner: owner,
            permissions: permissions,
          );
        }),
      );
      await expectLater(
        gateway.uploadContactImage(_credential, filename, png),
        throwsA(isA<NextcloudFailure>()),
        reason: '$owner $permissions',
      );
      expect(methods, ['MKCOL', 'PROPFIND'], reason: '$owner $permissions');
    }
  });

  test(
    'contact upload refuses an ownership answer without any element',
    () async {
      // Well-formed for the parser, but there is no root element to read.
      final gateway = _gateway(
        _Adapter((request) {
          if (request.method == 'MKCOL') return const _Response('', 405);
          return const _Response(
            '<?xml version="1.0"?>',
            207,
            <String, List<String>>{
              'content-type': <String>['application/xml; charset=utf-8'],
            },
          );
        }),
      );

      await expectLater(
        gateway.uploadContactImage(
          _credential,
          'contact-card-00000000000000000000000000000000.png',
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a+YQAAAAASUVORK5CYII=',
          ),
        ),
        throwsA(const NextcloudFailure(NextcloudFailureKind.uploadFailed)),
      );
    },
  );

  test('contact cleanup treats an absent copy as success and never deletes a folder', () async {
    var calls = 0;
    final gateway = _gateway(
      _Adapter((request) {
        calls++;
        expect(request.method, 'HEAD');
        expect(request.uri.pathSegments, [
          'remote.php',
          'dav',
          'files',
          'student-id',
          'ZZ-Campi Anhalt',
          'Freigegebene Bilder',
          'contact-card-00000000000000000000000000000000.png',
        ]);
        return const _Response('', 404);
      }),
    );
    await gateway.deleteContactImage(
      _credential,
      'contact-card-00000000000000000000000000000000.png',
    );
    await expectLater(
      gateway.deleteContactImage(_credential, '../Documents'),
      throwsA(isA<NextcloudFailure>()),
    );
    expect(calls, 1);
  });
  test(
    'contact cleanup skips a replaced file or folder and pins the delete ETag',
    () async {
      const filename = 'contact-card-00000000000000000000000000000000.png';
      for (final (contentType, etag, remove) in [
        ('httpd/unix-directory', '"demo-etag"', false),
        ('image/png', '"replacement"', false),
        ('image/png', '"demo-etag"', true),
      ]) {
        final methods = <String>[];
        final gateway = _gateway(
          _Adapter((request) {
            methods.add(request.method);
            if (request.method == 'HEAD') {
              return _Response('', 200, {
                'content-type': [contentType],
                'etag': [etag],
              });
            }
            expect(request.method, 'DELETE');
            expect(request.headers['If-Match'], '"demo-etag"');
            return const _Response('', 204);
          }),
        );
        await gateway.deleteContactImage(
          _credential,
          filename,
          expectedEtag: '"demo-etag"',
        );
        expect(methods, ['HEAD', if (remove) 'DELETE']);
      }
    },
  );
}

NextcloudDavGateway _gateway(HttpClientAdapter adapter) {
  final Dio dio = Dio(
    BaseOptions(validateStatus: (_) => true, followRedirects: false),
  )..httpClientAdapter = adapter;
  return NextcloudDavGateway(
    dio: dio,
    profile: const NextcloudProfile(),
    pollInterval: Duration.zero,
    maxPollAttempts: 3,
  );
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final FutureOr<_Response> Function(RequestOptions request) handler;
  List<int> requestBytes = const <int>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final BytesBuilder bytes = BytesBuilder(copy: false);
    if (requestStream != null) {
      await for (final Uint8List chunk in requestStream) {
        bytes.add(chunk);
      }
    }
    requestBytes = bytes.takeBytes();
    final _Response response = await handler(options);
    return ResponseBody.fromBytes(
      response.bytes ?? utf8.encode(response.body),
      response.status,
      headers: response.headers,
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Hands out a streamed body, so a test can see how much of it was read.
class _StreamAdapter implements HttpClientAdapter {
  _StreamAdapter(this.body);

  final ResponseBody Function(RequestOptions request) body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) await requestStream.drain<void>();
    return body(options);
  }

  @override
  void close({bool force = false}) {}
}

/// A long body of 64 KiB chunks, one per turn of the event loop as a network
/// delivers them, that counts how many chunks it handed out.
class _PacedBody {
  _PacedBody({this.chunks = 1024});

  final int chunks;
  int sent = 0;

  ResponseBody response(int status, String mediaType, {int? length}) =>
      ResponseBody(
        _stream(),
        status,
        headers: <String, List<String>>{
          'content-type': <String>[mediaType],
          'content-length': ?(length == null ? null : <String>['$length']),
        },
      );

  Stream<Uint8List> _stream() async* {
    final Uint8List chunk = Uint8List(64 * 1024);
    for (var i = 0; i < chunks; i++) {
      await Future<void>.delayed(Duration.zero);
      sent++;
      yield chunk;
    }
  }
}

class _Response {
  const _Response(
    this.body,
    this.status, [
    this.headers = const <String, List<String>>{},
  ]) : bytes = null;

  const _Response.bytes(this.bytes, this.status, this.headers) : body = '';

  factory _Response.json(Object body, {int status = 200}) =>
      _Response(jsonEncode(body), status, const <String, List<String>>{
        'content-type': <String>['application/json'],
      });

  final String body;
  final List<int>? bytes;
  final int status;
  final Map<String, List<String>> headers;
}

const String _multistatus = '''<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
    <d:href>/remote.php/dav/files/student-id/Documents/</d:href>
    <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
  </d:response>
  <d:response>
    <d:href>/remote.php/dav/files/student-id/Documents/Notes/</d:href>
    <d:propstat><d:prop><d:displayname>Notes</d:displayname><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
  </d:response>
  <d:response>
    <d:href>/remote.php/dav/files/student-id/Documents/%C3%9Cbung%201.pdf</d:href>
    <d:propstat><d:prop><d:displayname>Übung 1.pdf</d:displayname><d:getcontentlength>42</d:getcontentlength><d:getcontenttype>application/pdf</d:getcontenttype><d:getlastmodified>Sun, 04 Oct 2026 10:00:00 GMT</d:getlastmodified><d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
  </d:response>
</d:multistatus>''';

/// A Depth-0 PROPFIND answer for a contact-card folder at [encodedPath].
_Response _folderOwnership(
  String encodedPath, {
  String? owner = 'student-id',
  String permissions = 'RGDNVCK',
}) => _Response(
  '''<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
  <d:response>
    <d:href>/remote.php/dav/files/student-id/$encodedPath/</d:href>
    <d:propstat><d:prop>${owner == null ? '' : '<oc:owner-id>$owner</oc:owner-id>'}<oc:permissions>$permissions</oc:permissions></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
  </d:response>
</d:multistatus>''',
  207,
  const <String, List<String>>{
    'content-type': <String>['application/xml; charset=utf-8'],
  },
);
