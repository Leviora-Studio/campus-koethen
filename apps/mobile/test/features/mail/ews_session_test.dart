// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException;
import 'dart:typed_data';

import 'package:campus_koethen/features/mail/data/ews_exchange_calendar_gateway.dart';
import 'package:campus_koethen/features/mail/data/ews_session.dart';
import 'package:campus_koethen/features/mail/data/exchange_directory_gateway.dart';
import 'package:campus_koethen/features/mail/domain/exchange_calendar_gateway.dart';
import 'package:campus_koethen/features/mail/domain/hsa_mail_profile.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo credentials only.
const MailCredentials _stale = MailCredentials(
  emailAddress: 'demo@hs-anhalt.de',
  password: 'demo-old-password',
);
const MailCredentials _renewed = MailCredentials(
  emailAddress: 'demo@hs-anhalt.de',
  password: 'demo-new-password',
);

const ExchangeCalendarFailure _refusedCalendar = ExchangeCalendarFailure(
  ExchangeCalendarFailureKind.invalidCredentials,
);

void main() {
  group('a stale password', () {
    // The university account locks after a few failed logins; every EWS
    // request with a stale password is one.
    test(
      'costs one failed login, however many requests start at once',
      () async {
        final _Adapter adapter = _Adapter((_) => _Reply.status(401));
        final EwsSession session = EwsSession();
        final EwsExchangeCalendarGateway calendar = EwsExchangeCalendarGateway(
          dio: adapter.dio(),
          session: session,
        );
        final ExchangeDirectoryGateway directory = ExchangeDirectoryGateway(
          const HsaMailProfile(),
          dio: adapter.dio(),
          session: session,
        );

        // A cold start: the calendar asks for several windows, the composer
        // looks up a name.
        final List<Future<Object?>> started = <Future<Object?>>[
          for (int month = 1; month <= 3; month++)
            _failureOf(
              calendar.fetchEvents(
                _stale,
                from: DateTime.utc(2026, month),
                to: DateTime.utc(2026, month + 1),
              ),
            ),
          _failureOf(directory.search(_stale, 'Demo')),
        ];
        final List<Object?> failures = await Future.wait(started);

        expect(adapter.requests, hasLength(1));
        expect(adapter.mostAtOnce, 1);
        expect(failures.take(3), everyElement(_refusedCalendar));
        expect(
          failures.last,
          const MailFailure(MailFailureKind.invalidCredentials),
        );
      },
    );

    test('is tried again once it was changed, or after a while', () async {
      DateTime now = DateTime.utc(2026, 12, 7, 9);
      final _Adapter adapter = _Adapter(
        (RequestOptions request) =>
            request.headers['Authorization'] == _basic(_renewed)
            ? _Reply.ok(_emptyCalendar)
            : _Reply.status(401),
      );
      final EwsExchangeCalendarGateway calendar = EwsExchangeCalendarGateway(
        dio: adapter.dio(),
        session: EwsSession(now: () => now),
      );
      Future<Object?> fetch(MailCredentials credentials) => _failureOf(
        calendar.fetchEvents(
          credentials,
          from: DateTime.utc(2026, 12),
          to: DateTime.utc(2027),
        ),
      );

      expect(await fetch(_stale), _refusedCalendar);
      now = now.add(const Duration(minutes: 14));
      expect(await fetch(_stale), _refusedCalendar);
      expect(adapter.requests, hasLength(1));

      expect(await fetch(_renewed), isNull);
      expect(adapter.requests, hasLength(2));

      now = now.add(const Duration(minutes: 2));
      expect(await fetch(_stale), _refusedCalendar);
      expect(adapter.requests, hasLength(3));
    });
  });

  test('requests run one after the other', () async {
    final Completer<void> release = Completer<void>();
    final _Adapter adapter = _Adapter((_) async {
      await release.future;
      return _Reply.ok(_emptyCalendar);
    });
    final EwsExchangeCalendarGateway calendar = EwsExchangeCalendarGateway(
      dio: adapter.dio(),
      session: EwsSession(),
    );

    final Future<void> both = Future.wait(<Future<void>>[
      for (int month = 1; month <= 2; month++)
        calendar.fetchEvents(
          _renewed,
          from: DateTime.utc(2026, month),
          to: DateTime.utc(2026, month + 1),
        ),
    ]);
    await pumpEventQueue();
    expect(adapter.requests, hasLength(1));

    release.complete();
    await both;
    expect(adapter.requests, hasLength(2));
    expect(adapter.mostAtOnce, 1);
  });

  test('an oversized answer is refused while it still arrives', () async {
    var chunksSent = 0;
    Stream<Uint8List> endless() async* {
      final Uint8List chunk = Uint8List.fromList(
        List<int>.filled(64 * 1024, 0x20),
      );
      for (var i = 0; i < 1024; i++) {
        await Future<void>.delayed(Duration.zero);
        chunksSent++;
        yield chunk;
      }
    }

    final _Adapter adapter = _Adapter((_) => _Reply.stream(endless()));
    final EwsExchangeCalendarGateway calendar = EwsExchangeCalendarGateway(
      dio: adapter.dio(),
      session: EwsSession(),
    );

    expect(
      await _failureOf(
        calendar.fetchEvents(
          _renewed,
          from: DateTime.utc(2026, 12),
          to: DateTime.utc(2027),
        ),
      ),
      const ExchangeCalendarFailure(
        ExchangeCalendarFailureKind.invalidResponse,
      ),
    );
    final int atRefusal = chunksSent;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // 64 MiB on offer; reading stops a little past the 4 MiB limit.
    expect(atRefusal, lessThan(80));
    expect(chunksSent - atRefusal, lessThanOrEqualTo(1));
  });

  test(
    'a connection lost while the answer arrives is a typed failure',
    () async {
      // The body is read outside Dio, which hands such stream errors on raw.
      Stream<Uint8List> broken() async* {
        yield Uint8List.fromList(utf8.encode('<s:Envelope'));
        throw const HttpException('Connection closed while receiving data');
      }

      final _Adapter adapter = _Adapter((_) => _Reply.stream(broken()));
      final EwsSession session = EwsSession();
      final EwsExchangeCalendarGateway calendar = EwsExchangeCalendarGateway(
        dio: adapter.dio(),
        session: session,
      );
      final ExchangeDirectoryGateway directory = ExchangeDirectoryGateway(
        const HsaMailProfile(),
        dio: adapter.dio(),
        session: session,
      );

      expect(
        await _failureOf(
          calendar.fetchEvents(
            _renewed,
            from: DateTime.utc(2026, 12),
            to: DateTime.utc(2027),
          ),
        ),
        isA<ExchangeCalendarFailure>(),
      );
      expect(
        await _failureOf(directory.search(_renewed, 'Demo')),
        isA<MailFailure>().having(
          (MailFailure f) => f.kind,
          'kind',
          MailFailureKind.network,
        ),
      );
    },
  );

  test('an answer that trickles in ends at the total time limit', () async {
    Stream<Uint8List> trickle() async* {
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        yield Uint8List.fromList(utf8.encode(' '));
      }
    }

    final _Adapter adapter = _Adapter((_) => _Reply.stream(trickle()));
    final ExchangeDirectoryGateway directory = ExchangeDirectoryGateway(
      const HsaMailProfile(),
      dio: adapter.dio(),
      session: EwsSession(),
      deadline: const Duration(milliseconds: 200),
    );

    final Stopwatch watch = Stopwatch()..start();
    expect(
      await _failureOf(directory.search(_renewed, 'Demo')),
      const MailFailure(MailFailureKind.timeout),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}

Future<Object?> _failureOf(Future<Object?> request) async {
  try {
    await request;
    return null;
  } catch (error) {
    return error;
  }
}

String _basic(MailCredentials c) =>
    'Basic ${base64Encode(utf8.encode('${c.emailAddress}:${c.password}'))}';

class _Reply {
  _Reply.ok(String body)
    : status = 200,
      stream = Stream<Uint8List>.value(Uint8List.fromList(utf8.encode(body)));
  _Reply.status(this.status) : stream = const Stream<Uint8List>.empty();
  _Reply.stream(this.stream) : status = 200;

  final int status;
  final Stream<Uint8List> stream;
}

/// Answers EWS requests and counts how many were open at once.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);

  final FutureOr<_Reply> Function(RequestOptions request) answer;
  final List<RequestOptions> requests = <RequestOptions>[];
  int _open = 0;
  int mostAtOnce = 0;

  Dio dio() => Dio()..httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    _open++;
    if (_open > mostAtOnce) mostAtOnce = _open;
    try {
      final _Reply reply = await answer(options);
      return ResponseBody(
        reply.stream,
        reply.status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['text/xml; charset=utf-8'],
        },
      );
    } finally {
      _open--;
    }
  }

  @override
  void close({bool force = false}) {}
}

const String _emptyCalendar = '''
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"
    xmlns:m="http://schemas.microsoft.com/exchange/services/2006/messages"
    xmlns:t="http://schemas.microsoft.com/exchange/services/2006/types">
  <s:Body><m:FindItemResponse><m:ResponseMessages>
    <m:FindItemResponseMessage ResponseClass="Success">
      <m:ResponseCode>NoError</m:ResponseCode>
      <m:RootFolder IncludesLastItemInRange="true" TotalItemsInView="0">
        <t:Items />
      </m:RootFolder>
    </m:FindItemResponseMessage>
  </m:ResponseMessages></m:FindItemResponse></s:Body>
</s:Envelope>
''';
