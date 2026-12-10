// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/features/grades/data/his_in_one_session.dart';
import 'package:campus_koethen/features/grades/domain/grade_portal_profile.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_html_adapter.dart';
import '../../support/obfuscated_tls_failure.dart';
import '../../support/paced_body.dart';

const String _baseUrl = 'https://sscportal.ssc.hs-anhalt.de';

bool _allows(Uri uri) =>
    gradePortalAllows(uri, scheme: 'https', host: 'sscportal.ssc.hs-anhalt.de');

void main() {
  test(
    'resolves a relative redirect against the current request URI',
    () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter((RequestOptions options) {
        if (options.uri.path == '/qisserver/flow/start') {
          return const FakeHtmlResponse.redirect('next?step=2');
        }
        if (options.uri.path == '/qisserver/flow/next' &&
            options.uri.queryParameters['step'] == '2') {
          return const FakeHtmlResponse('<html>done</html>');
        }
        return const FakeHtmlResponse('wrong target', statusCode: 404);
      });
      final HisInOneSession session = HisInOneSession(
        baseUrl: _baseUrl,
        allows: _allows,
        adapter: adapter,
      );
      addTearDown(() => session.close('$_baseUrl/qisserver/logout'));

      final HisInOnePage page = await session.fetchPage(
        '$_baseUrl/qisserver/flow/start',
      );

      expect(page.url, '$_baseUrl/qisserver/flow/next?step=2');
      expect(page.html, '<html>done</html>');
    },
  );

  test(
    'postFormStream follows the POST result through further GET redirects',
    () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter((RequestOptions options) {
        if (options.uri.path == '/qisserver/report' &&
            options.method == 'POST') {
          return const FakeHtmlResponse.redirect(
            '$_baseUrl/qisserver/rds?state=docdownload&docId=abc',
          );
        }
        if (options.uri.path == '/qisserver/rds' &&
            options.uri.queryParameters['docName'] == 'x.pdf') {
          return const FakeHtmlResponse(
            '%PDF-1.7\nfixture',
            contentType: 'application/pdf',
          );
        }
        if (options.uri.path == '/qisserver/rds' &&
            options.uri.queryParameters['state'] == 'docdownload' &&
            options.uri.queryParameters['docId'] == 'abc') {
          return const FakeHtmlResponse.redirect(
            '$_baseUrl/qisserver/rds?state=docdownload&docId=abc&docName=x.pdf',
          );
        }
        return const FakeHtmlResponse('wrong target', statusCode: 404);
      });
      final HisInOneSession session = HisInOneSession(
        baseUrl: _baseUrl,
        allows: _allows,
        adapter: adapter,
      );
      addTearDown(() => session.close('$_baseUrl/qisserver/logout'));

      final Response<ResponseBody> response = await session.postFormStream(
        '$_baseUrl/qisserver/report',
        <String, String>{'examsReadonly:printReport_0': ''},
        allowsTarget: _allows,
      );

      expect(response.statusCode, 200);
      expect(
        response.headers.value('content-type'),
        contains('application/pdf'),
      );
    },
  );

  test('fetchPage rejects oversized HTML bodies and stops streaming', () async {
    final PacedBody body = PacedBody(chunks: 128); // 8 MiB > 4 MiB cap
    final HisInOneSession session = HisInOneSession(
      baseUrl: _baseUrl,
      allows: _allows,
      adapter: PacedAdapter((_) => body.response(200, 'text/html')),
    );
    addTearDown(() => session.close('$_baseUrl/qisserver/logout'));

    await expectLater(
      session.fetchPage('$_baseUrl/qisserver/flow/start'),
      throwsA(
        isA<HisInOneSessionFailure>().having(
          (HisInOneSessionFailure e) => e.kind,
          'kind',
          HisInOneSessionFailureKind.unavailable,
        ),
      ),
    );
    expect(await body.stoppedAfterRefusal(), isTrue);
  });

  test(
    'wraps mid-stream SocketException into DioException connectionError',
    () async {
      final HisInOneSession session = HisInOneSession(
        baseUrl: _baseUrl,
        allows: _allows,
        adapter: PacedAdapter(
          (_) => ResponseBody(
            Stream<Uint8List>.error(const SocketException('Connection reset')),
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['text/html; charset=utf-8'],
            },
          ),
        ),
      );
      addTearDown(() => session.close('$_baseUrl/qisserver/logout'));

      await expectLater(
        session.fetchPage('$_baseUrl/qisserver/flow/start'),
        throwsA(
          isA<DioException>().having(
            (DioException e) => e.type,
            'type',
            DioExceptionType.connectionError,
          ),
        ),
      );
    },
  );

  test('a rejected TLS handshake is told apart by its type, not its name', () {
    // Release builds are obfuscated: the type name no longer says "Handshake".
    final HisInOneSessionFailure failure = HisInOneSession.mapDioException(
      DioException(
        requestOptions: RequestOptions(path: '$_baseUrl/qisserver/flow/start'),
        error: const ObfuscatedFailure(),
      ),
    );

    expect(failure.kind, HisInOneSessionFailureKind.hostRejected);
  });

  test('a TLS failure while a page arrives is a certificate failure', () async {
    final HisInOneSession session = HisInOneSession(
      baseUrl: _baseUrl,
      allows: _allows,
      adapter: PacedAdapter(
        (_) => ResponseBody(
          Stream<Uint8List>.error(const ObfuscatedFailure()),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['text/html; charset=utf-8'],
          },
        ),
      ),
    );
    addTearDown(() => session.close('$_baseUrl/qisserver/logout'));

    await expectLater(
      session.fetchPage('$_baseUrl/qisserver/flow/start'),
      throwsA(
        isA<DioException>().having(
          (DioException e) => e.type,
          'type',
          DioExceptionType.badCertificate,
        ),
      ),
    );
  });

  test('classifies a malformed Location redirect header as hostRejected without throwing FormatException', () async {
    final FakeHtmlAdapter adapter = FakeHtmlAdapter(
      (_) => const FakeHtmlResponse.redirect('https://[::1/malformed'),
    );
    final HisInOneSession session = HisInOneSession(
      baseUrl: _baseUrl,
      allows: _allows,
      adapter: adapter,
    );
    addTearDown(() => session.close('$_baseUrl/qisserver/logout'));

    await expectLater(
      session.fetchPage('$_baseUrl/qisserver/flow/start'),
      throwsA(
        isA<HisInOneSessionFailure>().having(
          (HisInOneSessionFailure e) => e.kind,
          'kind',
          HisInOneSessionFailureKind.hostRejected,
        ),
      ),
    );
  });
}
