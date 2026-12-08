// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/network/api_client.dart';
import 'package:campus_koethen/core/network/api_failure.dart';
import 'package:campus_koethen/features/mail/data/ews_exchange_calendar_gateway.dart';
import 'package:campus_koethen/features/mail/data/ews_session.dart';
import 'package:campus_koethen/features/mail/data/exchange_directory_gateway.dart';
import 'package:campus_koethen/features/mail/domain/exchange_calendar_gateway.dart';
import 'package:campus_koethen/features/mail/domain/hsa_mail_profile.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_failure.dart';
import 'package:campus_koethen/features/moodle/data/moodle_http_client.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_failure.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_profile.dart';
import 'package:campus_koethen/features/nextcloud/data/nextcloud_dav_gateway.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_profile.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_html_adapter.dart';
import '../../support/fake_http_adapter.dart';

// Demo credentials only.
const MailCredentials _mail = MailCredentials(
  emailAddress: 'demo@hs-anhalt.de',
  password: 'demo-password',
);

/// The platforms' cleartext rules (iOS ATS, Android's
/// `usesCleartextTraffic=false`) apply to their own network stacks. dio and
/// enough_mail talk through `dart:io` sockets, which neither rule reaches, so
/// each client has to refuse plain HTTP itself, before anything is sent.
///
/// The clients not listed here have their refusal tested next to them:
/// Talk (`talk_http_client_test`), Moodle files (`moodle_file_downloader_test`),
/// both grade portals (`legacy_qis_gateway_test`,
/// `his_in_one_grades_gateway_test`), requests (`gremio_gateway_test`,
/// `status_gateway_test`), editorial images (`media_images_test`) and mail
/// (`enough_mail_gateway_connect_test`, `enough_mail_gateway_starttls_test`).
void main() {
  group('Campus API', () {
    ApiClient clientAt(String baseUrl, FakeHttpAdapter adapter) {
      final Dio dio = Dio(BaseOptions(baseUrl: baseUrl))
        ..httpClientAdapter = adapter;
      return ApiClient(dio: dio);
    }

    FakeHttpAdapter answering() =>
        FakeHttpAdapter((_) => FakeHttpResponse(envelope(<Object>[])));

    test('sends nothing in the clear to another machine', () async {
      final FakeHttpAdapter adapter = answering();
      final ApiClient client = clientAt('http://campus.example/v1', adapter);

      await expectLater(
        client.get<Object?>('/posts', parse: (Object? data) => data),
        throwsA(
          isA<ApiFailure>().having(
            (ApiFailure f) => f.kind,
            'kind',
            ApiFailureKind.network,
          ),
        ),
      );
      // Reactions and votes are sent through the same Dio.
      await expectLater(
        client.dio.post<Object?>('/posts/demo/reactions'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('reaches a development API on this device', () async {
      final FakeHttpAdapter adapter = answering();
      final ApiClient client = clientAt('http://127.0.0.1:3000/v1', adapter);

      await client.get<Object?>('/posts', parse: (Object? data) => data);

      expect(adapter.requests, hasLength(1));
    });
  });

  group('Exchange', () {
    FakeHtmlAdapter neverAnswered() =>
        FakeHtmlAdapter((_) => const FakeHtmlResponse('not reached'));

    test('the name lookup never sends the password in the clear', () async {
      final FakeHtmlAdapter adapter = neverAnswered();
      final ExchangeDirectoryGateway gateway = ExchangeDirectoryGateway(
        const _CleartextMailProfile(),
        dio: Dio()..httpClientAdapter = adapter,
      );

      await expectLater(
        gateway.search(_mail, 'Demo'),
        throwsA(const MailFailure(MailFailureKind.tls)),
      );
      expect(adapter.requests, isEmpty);
    });

    test('the calendar never sends the password in the clear', () async {
      final FakeHtmlAdapter adapter = neverAnswered();
      final EwsExchangeCalendarGateway gateway = EwsExchangeCalendarGateway(
        dio: Dio()..httpClientAdapter = adapter,
        profile: const _CleartextMailProfile(),
      );

      await expectLater(
        gateway.fetchEvents(
          _mail,
          from: DateTime.utc(2026, 12),
          to: DateTime.utc(2027),
        ),
        throwsA(
          const ExchangeCalendarFailure(
            ExchangeCalendarFailureKind.tlsOrHostRejected,
          ),
        ),
      );
      expect(adapter.requests, isEmpty);
    });

    // The one place the Basic header is built: whatever a caller passes.
    test('the session attaches the password to HTTPS only', () async {
      final FakeHtmlAdapter adapter = neverAnswered();

      await expectLater(
        EwsSession().post(
          Dio()..httpClientAdapter = adapter,
          Uri.parse('http://mail.hs-anhalt.de/EWS/Exchange.asmx'),
          _mail,
          soapAction: 'demo',
          body: '<demo/>',
          maxBytes: 1024,
          deadline: const Duration(seconds: 5),
        ),
        throwsA(isA<EwsEndpointRefused>()),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('Moodle', () {
    test('sends neither password nor token in the clear', () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (_) => const FakeHtmlResponse('not reached'),
      );
      final MoodleHttpClient client = MoodleHttpClient(
        dio: Dio()..httpClientAdapter = adapter,
        profile: const _CleartextMoodleProfile(),
      );

      await expectLater(
        client.requestToken(username: 'demo', password: 'demo-password'),
        throwsA(const MoodleFailure(MoodleFailureKind.tlsOrHostRejected)),
      );
      await expectLater(
        client.getSiteInfo('demo-token'),
        throwsA(const MoodleFailure(MoodleFailureKind.tlsOrHostRejected)),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('Nextcloud', () {
    // The login flow answers with the URL its poll token goes to. On the
    // right host but in the clear, the token would be readable on the way.
    test('does not poll a login flow that answered in the clear', () async {
      final FakeHtmlAdapter adapter = FakeHtmlAdapter(
        (_) => const FakeHtmlResponse(
          '{"poll":{"token":"demo-poll-token",'
          '"endpoint":"http://cloud.hs-anhalt.de/login/v2/poll"},'
          '"login":"https://cloud.hs-anhalt.de/login/v2/flow/demo"}',
          contentType: 'application/json',
        ),
      );
      final NextcloudDavGateway gateway = NextcloudDavGateway(
        profile: const NextcloudProfile(),
        dio: Dio()..httpClientAdapter = adapter,
      );

      await expectLater(
        gateway.startLogin(),
        throwsA(const NextcloudFailure(NextcloudFailureKind.invalidResponse)),
      );
      expect(adapter.urls, <String>[
        'https://cloud.hs-anhalt.de/index.php/login/v2',
      ]);
    });
  });
}

/// The pinned mail profile with its Exchange endpoint downgraded.
class _CleartextMailProfile extends HsaMailProfile {
  const _CleartextMailProfile();

  @override
  Uri get exchangeCalendarUri =>
      Uri.parse('http://mail.hs-anhalt.de/EWS/Exchange.asmx');

  @override
  Uri get ewsUri => Uri.parse('http://mail.hs-anhalt.de/EWS/Exchange.asmx');
}

/// The pinned Moodle profile with its endpoints downgraded.
class _CleartextMoodleProfile extends MoodleProfile {
  const _CleartextMoodleProfile();

  @override
  String get tokenUrl => 'http://moodle.hs-anhalt.de/login/token.php';

  @override
  String get restUrl => 'http://moodle.hs-anhalt.de/webservice/rest/server.php';
}
