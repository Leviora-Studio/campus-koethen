// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// What actually goes on the wire, and what every documented answer means.
library;

import 'dart:convert';

import 'package:campus_koethen/features/requests/data/feedback_areas_repository.dart';
import 'package:campus_koethen/features/requests/data/gremio_request_gateway.dart';
import 'package:campus_koethen/features/requests/domain/request_drafts.dart';
import 'package:campus_koethen/features/requests/domain/request_gateway.dart';
import 'package:campus_koethen/features/requests/domain/request_validation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_gremio.dart';

const String _key = '550e8400-e29b-41d4-a716-446655440000';
final DateTime _now = DateTime(2026, 8, 6, 12);

Future<(GremioRequestGateway, FakeGremioAdapter)> _build(
  FakeGremioResponse Function(RequestOptions) handler,
) async {
  final FakeGremioAdapter adapter = FakeGremioAdapter(handler);
  return (
    GremioRequestGateway(dio: fakeGremioDio(adapter), baseUrl: kFakeBaseUrl),
    adapter,
  );
}

FeedbackDraft _feedback({String submitterName = ''}) => FeedbackDraft(
  id: 'draft-2',
  createdAt: _now,
  updatedAt: _now,
  idempotencyKey: _key,
  areaId: 3,
  submitterName: submitterName,
  feedback: '  Die Öffnungszeiten sollten verlängert werden.  ',
);

/// A 2xx without a usable link: unknown and frozen, never "failed".
final Matcher _acceptedWithoutLink = isA<SubmissionOutcomeUnknown>().having(
  (SubmissionOutcomeUnknown result) => result.acceptedWithoutUsableLink,
  'acceptedWithoutUsableLink',
  isTrue,
);

const FakeGremioResponse _created = FakeGremioResponse(<String, dynamic>{
  'statusUrl': kFakeStatusUrl,
  'receiptPdfUrl': kFakeReceiptUrl,
  'number': 'A_0042_2026',
}, statusCode: 201);

void main() {
  group('nothing was sent', () {
    test(
      'a cancel before the request went out is not an unclear outcome',
      () async {
        final (gateway, adapter) = await _build((_) => _created);
        // The token was cancelled before the gateway could bind it to the
        // transport.
        final SubmissionCancelToken cancel = SubmissionCancelToken()..cancel();

        final SubmissionResult result = await gateway.submitFeedback(
          _feedback(),
          cancel: cancel,
        );

        expect(
          result,
          isA<SubmissionNotSent>().having(
            (SubmissionNotSent r) => r.reason,
            'reason',
            SubmissionNotSentReason.cancelled,
          ),
        );
        expect(adapter.requests, isEmpty);
      },
    );
  });

  group('submitting feedback', () {
    test('posts JSON to the documented path with the key', () async {
      final (gateway, adapter) = await _build(
        (_) => const FakeGremioResponse(<String, dynamic>{
          'statusUrl': kFakeFeedbackStatusUrl,
          'receiptPdfUrl': kFakeFeedbackReceiptUrl,
          'number': 'F_0042_2026',
        }, statusCode: 201),
      );

      final SubmissionResult result = await gateway.submitFeedback(_feedback());

      expect(result, isA<SubmissionAccepted>());
      expect(adapter.lastRequest.path, contains('/api/public/v1/feedback'));
      expect(adapter.lastRequest.headers['Idempotency-Key'], _key);
      expect(adapter.lastRequest.contentType, contains('application/json'));
    });

    test('omits submitterName entirely when the user gave none', () async {
      final (gateway, adapter) = await _build(
        (_) => const FakeGremioResponse(<String, dynamic>{
          'statusUrl': kFakeFeedbackStatusUrl,
          'receiptPdfUrl': kFakeFeedbackReceiptUrl,
          'number': null,
        }, statusCode: 201),
      );

      await gateway.submitFeedback(_feedback());
      final Map<String, dynamic> sent =
          jsonDecode(adapter.bodies.last) as Map<String, dynamic>;

      expect(sent.containsKey('submitterName'), isFalse);
      expect(sent['areaId'], 3);
      // Trimmed, as the contract says.
      expect(sent['feedback'], 'Die Öffnungszeiten sollten verlängert werden.');
      expect(sent.keys.length, 2, reason: 'no invented fields');
    });

    test('sends a given name, trimmed', () async {
      final (gateway, adapter) = await _build(
        (_) => const FakeGremioResponse(<String, dynamic>{
          'statusUrl': kFakeFeedbackStatusUrl,
          'receiptPdfUrl': kFakeFeedbackReceiptUrl,
          'number': null,
        }, statusCode: 201),
      );

      await gateway.submitFeedback(_feedback(submitterName: '  Max  '));

      expect(
        (jsonDecode(adapter.bodies.last)
            as Map<String, dynamic>)['submitterName'],
        'Max',
      );
    });
  });

  group('the documented answers', () {
    Future<SubmissionResult> answer(FakeGremioResponse response) async {
      final (gateway, _) = await _build((_) => response);
      return gateway.submitFeedback(_feedback());
    }

    test('201 is a new case', () async {
      final SubmissionResult result = await answer(
        const FakeGremioResponse(<String, dynamic>{
          'statusUrl': kFakeFeedbackStatusUrl,
          'receiptPdfUrl': kFakeFeedbackReceiptUrl,
          'number': 'F_1',
        }, statusCode: 201),
      );

      expect(result, isA<SubmissionAccepted>());
      final SubmissionAccepted accepted = result as SubmissionAccepted;
      expect(accepted.wasReplay, isFalse);
      expect(accepted.number, 'F_1');
      expect(accepted.statusUrl, kFakeFeedbackStatusUrl);
    });

    test('200 with the replay header is a success, not a duplicate', () async {
      final SubmissionResult result = await answer(
        const FakeGremioResponse(
          <String, dynamic>{
            'statusUrl': kFakeFeedbackStatusUrl,
            'receiptPdfUrl': kFakeFeedbackReceiptUrl,
            'number': 'F_1',
          },
          headers: <String, String>{'Idempotency-Replayed': 'true'},
        ),
      );

      expect(result, isA<SubmissionAccepted>());
      expect((result as SubmissionAccepted).wasReplay, isTrue);
    });

    test('400 issues land on the fields they name', () async {
      final SubmissionResult result = await answer(
        const FakeGremioResponse(<String, dynamic>{
          'error': 'Bitte Feedback eingeben.',
          'issues': <Map<String, String>>[
            <String, String>{
              'field': 'feedback',
              'message': 'Bitte Feedback eingeben.',
            },
            <String, String>{
              'field': 'somethingNew',
              'message': 'Unbekanntes Feld.',
            },
          ],
        }, statusCode: 400),
      );

      expect(result, isA<SubmissionRejected>());
      final SubmissionRejected rejected = result as SubmissionRejected;
      expect(
        rejected.fieldErrors[RequestField.feedback],
        'Bitte Feedback eingeben.',
      );
      // An issue this build cannot place is kept, not swallowed.
      expect(rejected.generalIssues, contains('Unbekanntes Feld.'));
      expect(rejected.message, 'Bitte Feedback eingeben.');
    });

    test('404 means the target is gone', () async {
      expect(
        await answer(
          const FakeGremioResponse(<String, dynamic>{
            'error': 'Bereich nicht gefunden.',
          }, statusCode: 404),
        ),
        isA<SubmissionTargetGone>(),
      );
    });

    test('409 is a conflict that a retry cannot fix', () async {
      expect(
        await answer(const FakeGremioResponse(null, statusCode: 409)),
        isA<SubmissionConflict>(),
      );
    });

    test('413 is too large', () async {
      expect(
        await answer(const FakeGremioResponse(null, statusCode: 413)),
        isA<SubmissionTooLarge>(),
      );
    });

    test('415 is a client-side protocol fault of its own', () async {
      expect(
        await answer(const FakeGremioResponse(null, statusCode: 415)),
        isA<SubmissionUnsupportedMedia>(),
      );
    });

    test('429 carries Retry-After', () async {
      final SubmissionResult result = await answer(
        const FakeGremioResponse(
          <String, dynamic>{'error': 'zu viele'},
          statusCode: 429,
          headers: <String, String>{'Retry-After': '42'},
        ),
      );

      expect(result, isA<SubmissionRateLimited>());
      expect(
        (result as SubmissionRateLimited).retryAfter,
        const Duration(seconds: 42),
      );
    });

    test('an absurd Retry-After is capped at one hour', () async {
      final SubmissionResult result = await answer(
        const FakeGremioResponse(
          <String, dynamic>{'error': 'zu viele'},
          statusCode: 429,
          headers: <String, String>{'Retry-After': '9223372036854775807'},
        ),
      );

      expect(
        (result as SubmissionRateLimited).retryAfter,
        const Duration(hours: 1),
      );
    });

    test('a transport failure is an UNKNOWN outcome, not a failure', () async {
      // The distinction the idempotency key exists for: the case may have been
      // filed and only the answer lost.
      expect(
        await answer(const FakeGremioResponse.transportError()),
        isA<SubmissionOutcomeUnknown>(),
      );
    });

    test('a 500 is an unknown outcome too', () async {
      expect(
        await answer(const FakeGremioResponse(null, statusCode: 500)),
        isA<SubmissionOutcomeUnknown>(),
      );
    });

    // E-02: the endpoint answered 2xx, so the case may well exist. Calling
    // that "failed" invited a second submission; it is an unknown outcome
    // that freezes the draft for an identical replay.
    test('a success without a usable status link is not a success', () async {
      expect(
        await answer(
          const FakeGremioResponse(<String, dynamic>{
            'receiptPdfUrl': kFakeReceiptUrl,
            'number': 'F_1',
          }, statusCode: 201),
        ),
        _acceptedWithoutLink,
      );
    });

    test('a link pointing at another origin is refused', () async {
      // The attack this closes: the endpoint answers with somebody else's host
      // and the app then sends the token there.
      expect(
        await answer(
          const FakeGremioResponse(<String, dynamic>{
            'statusUrl': 'https://attacker.invalid/status/abc',
            'receiptPdfUrl': kFakeReceiptUrl,
            'number': null,
          }, statusCode: 201),
        ),
        _acceptedWithoutLink,
      );
    });

    test('a foreign receipt link is refused the same way', () async {
      // No case is ever stored with an empty or foreign receipt link
      // (docs/requests.md §5) — the draft freezes instead.
      expect(
        await answer(
          const FakeGremioResponse(<String, dynamic>{
            'statusUrl': kFakeStatusUrl,
            'receiptPdfUrl': 'https://requests.example.invalid/receipt',
            'number': null,
          }, statusCode: 200),
        ),
        _acceptedWithoutLink,
      );
    });

    test('an http link is refused as well', () async {
      expect(
        await answer(
          const FakeGremioResponse(<String, dynamic>{
            'statusUrl': 'http://gremio.example/status/abc',
            'receiptPdfUrl': kFakeReceiptUrl,
            'number': null,
          }, statusCode: 201),
        ),
        _acceptedWithoutLink,
      );
    });
  });

  group('a build without an endpoint', () {
    test('reports "not connected" instead of pretending', () async {
      final GremioRequestGateway gateway = GremioRequestGateway(
        dio: fakeGremioDio(FakeGremioAdapter((_) => _created)),
        baseUrl: '',
      );

      expect(
        await gateway.submitFeedback(_feedback()),
        isA<SubmissionNotConnected>(),
      );
    });

    test('a plain-http base address counts as unconfigured', () async {
      final GremioRequestGateway gateway = GremioRequestGateway(
        dio: fakeGremioDio(FakeGremioAdapter((_) => _created)),
        baseUrl: 'http://gremio.example',
      );

      expect(
        await gateway.submitFeedback(_feedback()),
        isA<SubmissionNotConnected>(),
      );
    });
  });

  group('the area picker', () {
    test('never fetches over a plain-http base address', () async {
      // HTTPS is mandatory for this whole feature (AGENTS.md §2). Checking
      // only for an empty address let an http:// value read in the clear.
      final FakeGremioAdapter adapter = FakeGremioAdapter(
        (_) => const FakeGremioResponse(<String, dynamic>{'areas': <Object>[]}),
      );
      final Dio dio = fakeGremioDio(adapter);

      expect(
        await FeedbackAreasRepository(
          dio: dio,
          baseUrl: 'http://gremio.example',
        ).fetch(),
        isEmpty,
      );
      expect(adapter.requests, isEmpty);

      await FeedbackAreasRepository(dio: dio, baseUrl: kFakeBaseUrl).fetch();
      expect(adapter.requests, hasLength(1), reason: 'HTTPS still works');
      expect(adapter.requests.single.followRedirects, isFalse);
    });

    test('refuses oversized responses across requests gateways', () async {
      final FakeGremioAdapter huge = FakeGremioAdapter(
        (_) => FakeGremioResponse(<String, dynamic>{
          'areas': <Object>[],
          'pad': 'a' * (2 * 1024 * 1024),
        }),
      );
      await expectLater(
        FeedbackAreasRepository(
          dio: fakeGremioDio(huge),
          baseUrl: kFakeBaseUrl,
        ).fetch(),
        throwsA(isA<DioException>()),
      );
      final (GremioRequestGateway gateway, _) = await _build(
        (_) => FakeGremioResponse(<String, dynamic>{
          'statusUrl': kFakeFeedbackStatusUrl,
          'receiptPdfUrl': kFakeFeedbackReceiptUrl,
          'pad': 'a' * (2 * 1024 * 1024),
        }, statusCode: 201),
      );
      expect(
        await gateway.submitFeedback(_feedback()),
        isA<SubmissionOutcomeUnknown>(),
      );
    });
  });

  group('secrets', () {
    test('no failure reason ever carries a link or personal data', () async {
      for (final FakeGremioResponse response in <FakeGremioResponse>[
        const FakeGremioResponse.transportError(),
        const FakeGremioResponse(null, statusCode: 500),
        const FakeGremioResponse(<String, dynamic>{
          'statusUrl': 'https://attacker.invalid/status/abc',
          'receiptPdfUrl': kFakeReceiptUrl,
          'number': null,
        }, statusCode: 201),
      ]) {
        final (gateway, _) = await _build((_) => response);
        final SubmissionResult result = await gateway.submitFeedback(
          _feedback(submitterName: 'Max Mustermann'),
        );
        final String reason = switch (result) {
          SubmissionOutcomeUnknown(:final String reason) => reason,
          _ => '',
        };
        expect(reason, isNot(contains('testtoken')));
        expect(reason, isNot(contains('attacker')));
        expect(reason, isNot(contains('Max')));
      }
    });
  });
}
