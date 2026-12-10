// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The feedback draft, its limits, and what survives a version change.
library;

import 'package:campus_koethen/features/requests/domain/application_files.dart';
import 'package:campus_koethen/features/requests/domain/case_status.dart';
import 'package:campus_koethen/features/requests/domain/gremio_origin.dart';
import 'package:campus_koethen/features/requests/domain/request_drafts.dart';
import 'package:campus_koethen/features/requests/domain/request_validation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_gremio.dart';

final DateTime _now = DateTime(2026, 8, 6, 12);

FinanceApplicationDraft _application() => FinanceApplicationDraft(
  id: 'draft-1',
  createdAt: _now,
  updatedAt: _now,
  idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
  locationId: 1,
  title: 'Grillabend am FB5',
  applicant: 'Testperson',
  files: <ApplicationFileSlot, RequestAttachment>{
    ApplicationFileSlot.financeRequest: const RequestAttachment(
      fileName: 'antrag.pdf',
      path: 'a',
      sizeBytes: 100,
    ),
    ApplicationFileSlot.studentCard: const RequestAttachment(
      fileName: 'ausweis.png',
      path: 'b',
      sizeBytes: 100,
    ),
  },
);

FeedbackDraft _feedback({
  int? areaId = 1,
  String submitterName = '',
  String feedback = 'Die Öffnungszeiten sollten verlängert werden.',
}) => FeedbackDraft(
  id: 'draft-2',
  createdAt: _now,
  updatedAt: _now,
  idempotencyKey: '550e8400-e29b-41d4-a716-446655440001',
  areaId: areaId,
  submitterName: submitterName,
  feedback: feedback,
);

void main() {
  // New finance applications are filed in the browser (AGENTS.md §2). What
  // an earlier version stored is still read, listed and deleted — and written
  // back whenever any other draft changes, because the store saves the whole
  // list.
  group('an application draft of an earlier version', () {
    test('writes itself back with everything it was read with', () {
      final FinanceApplicationDraft original = FinanceApplicationDraft(
        id: 'draft-1',
        createdAt: _now,
        updatedAt: _now.add(const Duration(hours: 1)),
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
        pending: PendingSubmission(firstAttemptAt: _now, fingerprint: 'sent'),
        locationId: 3,
        title: 'Grillabend am FB5',
        applicant: 'Testperson',
        files: _application().files,
      );

      final RequestDraft? restored = RequestDraft.fromJson(original.toJson());

      expect(restored, isA<FinanceApplicationDraft>());
      final FinanceApplicationDraft draft =
          restored! as FinanceApplicationDraft;
      expect(draft.id, original.id);
      expect(draft.createdAt, original.createdAt);
      expect(draft.updatedAt, original.updatedAt);
      expect(draft.idempotencyKey, original.idempotencyKey);
      expect(draft.pending!.firstAttemptAt, _now);
      expect(draft.pending!.fingerprint, 'sent');
      expect(draft.isFrozen, isTrue);
      expect(draft.locationId, 3);
      expect(draft.title, 'Grillabend am FB5');
      expect(draft.applicant, 'Testperson');
      // The references are what a delete needs to find the stored files.
      expect(draft.files, original.files);
      expect(draft.files[ApplicationFileSlot.studentCard]!.sizeBytes, 100);
      expect(draft.toJson(), original.toJson());
    });

    test('keeps a file under the slot name it was stored with', () {
      for (final ApplicationFileSlot slot in ApplicationFileSlot.values) {
        expect(ApplicationFileSlot.fromStorage(slot.field), slot);
      }
      expect(
        ApplicationFileSlot.values.map((ApplicationFileSlot s) => s.field),
        <String>['finance_request', 'student_card', 'annex_a', 'annex_b'],
        reason: 'the storage keys of drafts already on devices',
      );
      expect(ApplicationFileSlot.fromStorage('somethingElse'), isNull);
    });
  });

  group('the feedback draft', () {
    test('holds exactly the fields the endpoint takes', () {
      final Map<String, dynamic> json = _feedback().toJson();

      expect(json.keys, containsAll(<String>['areaId', 'feedback']));
      for (final String obsolete in <String>['title', 'category', 'files']) {
        expect(json.containsKey(obsolete), isFalse, reason: obsolete);
      }
    });

    test('leaves a blank name out of the wire payload entirely', () {
      // Not "Anonym": the committee records that itself, and putting the word
      // in the user's mouth would claim they typed it.
      expect(_feedback(submitterName: '').wireSubmitterName, isNull);
      expect(_feedback(submitterName: '   ').wireSubmitterName, isNull);
      expect(_feedback(submitterName: ' Max ').wireSubmitterName, 'Max');
    });

    test('requires an area and a text', () {
      final RequestValidation result = RequestValidation.validate(
        _feedback(areaId: null, feedback: '   '),
      );

      expect(result.errorFor(RequestField.area), RequestFieldError.areaMissing);
      expect(
        result.errorFor(RequestField.feedback),
        RequestFieldError.feedbackMissing,
      );
    });

    test('counts user-perceived characters like the text field does', () {
      // `TextField.maxLength` counts grapheme clusters. Counting UTF-16 units
      // here flagged a name the field itself had accepted as too long.
      const String emoji = '\u{1F389}';
      final String name = emoji * 200;
      expect(name.length, 400, reason: 'two UTF-16 units each');

      expect(
        RequestValidation.validate(
          _feedback(submitterName: name, feedback: emoji * 10000),
        ).isValid,
        isTrue,
      );
      expect(
        RequestValidation.validate(_feedback(submitterName: emoji * 201))
            .errorFor(RequestField.submitterName),
        RequestFieldError.submitterNameTooLong,
      );
    });

    test('caps the name at 200 and the text at 10000 characters', () {
      final RequestValidation result = RequestValidation.validate(
        _feedback(submitterName: 'x' * 201, feedback: 'y' * 10001),
      );

      expect(
        result.errorFor(RequestField.submitterName),
        RequestFieldError.submitterNameTooLong,
      );
      expect(
        result.errorFor(RequestField.feedback),
        RequestFieldError.feedbackTooLong,
      );
      expect(
        RequestValidation.validate(_feedback(feedback: 'y' * 10000)).isValid,
        isTrue,
      );
    });
  });

  group('server-side issues', () {
    test('map onto the real form fields by their wire names', () {
      expect(RequestField.fromWire('areaId'), RequestField.area);
      expect(
        RequestField.fromWire('submitterName'),
        RequestField.submitterName,
      );
      expect(RequestField.fromWire('feedback'), RequestField.feedback);
      // A field this build does not know is reported as unmapped rather than
      // silently swallowed — the fields of the application form, which the
      // app no longer has, included.
      expect(RequestField.fromWire('somethingNew'), isNull);
      expect(RequestField.fromWire('title'), isNull);
      expect(RequestField.fromWire('student_card'), isNull);
    });
  });

  group('reading an older stored draft', () {
    test('keeps subject, applicant, location and files', () {
      final RequestDraft? restored = RequestDraft.fromJson(<String, dynamic>{
        'id': 'old-1',
        'kind': 'finance-application',
        'createdAt': '2026-07-01T10:00:00.000Z',
        'updatedAt': '2026-07-01T10:00:00.000Z',
        'idempotencyKey': '550e8400-e29b-41d4-a716-446655440000',
        'title': 'Alter Antrag',
        'applicant': 'Testperson',
        'locationId': 3,
        // Fields the placeholder version wrote and the endpoint never had.
        'category': 'event',
        'amount': '120.50',
        'purpose': 'Grillkohle',
        'description': 'Lange Beschreibung',
        'contactEmail': 'jemand@example.invalid',
        'files': <String, dynamic>{
          'finance_request': <String, dynamic>{
            'fileName': 'antrag.pdf',
            'path': 'x',
          },
        },
      });

      expect(restored, isA<FinanceApplicationDraft>());
      final FinanceApplicationDraft draft =
          restored! as FinanceApplicationDraft;
      expect(draft.title, 'Alter Antrag');
      expect(draft.applicant, 'Testperson');
      expect(draft.locationId, 3);
      expect(draft.files[ApplicationFileSlot.financeRequest]!.path, 'x');
      // And nothing obsolete comes back out.
      expect(draft.toJson().containsKey('amount'), isFalse);
    });

    test('carries an old feedback description over as the feedback text', () {
      final RequestDraft? restored = RequestDraft.fromJson(<String, dynamic>{
        'id': 'old-2',
        'kind': 'feedback',
        'idempotencyKey': '550e8400-e29b-41d4-a716-446655440001',
        'description': 'Der alte Text',
        'category': '7',
      });

      expect(restored, isA<FeedbackDraft>());
      final FeedbackDraft draft = restored! as FeedbackDraft;
      expect(draft.feedback, 'Der alte Text');
      // The old category was an app-side label. Reading it as an areaId would
      // file the feedback with whichever board happens to hold that number.
      expect(draft.areaId, isNull);
    });

    test(
      'replaces an unusable idempotency key rather than failing to load',
      () {
        final RequestDraft? restored = RequestDraft.fromJson(<String, dynamic>{
          'id': 'old-3',
          'kind': 'feedback',
          'idempotencyKey': 'zu-kurz',
          'feedback': 'Text',
        });

        expect(restored, isNotNull);
        expect(restored!.idempotencyKey.length, greaterThanOrEqualTo(16));
      },
    );
  });

  group('the pending-submission guard', () {
    test('expires exactly 30 days after the FIRST attempt', () {
      final PendingSubmission pending = PendingSubmission(
        firstAttemptAt: DateTime(2026, 7, 1),
        fingerprint: 'x',
      );

      expect(pending.isExpiredAt(DateTime(2026, 7, 30)), isFalse);
      expect(pending.isExpiredAt(DateTime(2026, 7, 31)), isTrue);
    });

    test('the fingerprint changes when any sent value changes', () {
      final String base = _feedback().payloadFingerprint;

      expect(_feedback(feedback: 'Anderes').payloadFingerprint, isNot(base));
      expect(_feedback(areaId: 2).payloadFingerprint, isNot(base));
      expect(
        _feedback(submitterName: 'Andere Person').payloadFingerprint,
        isNot(base),
      );
      // And not when something that is never sent changes.
      expect(
        _feedback().copyWith(updatedAt: DateTime(2027)).payloadFingerprint,
        base,
      );
    });

    test(
      'a blank and an "Anonym-by-omission" feedback differ by text only',
      () {
        expect(
          _feedback(submitterName: '').payloadFingerprint,
          _feedback(submitterName: '   ').payloadFingerprint,
        );
      },
    );
  });

  group('the origin allowlist', () {
    test('accepts only the configured HTTPS origin', () {
      final GremioOrigin origin = GremioOrigin.parse(kFakeBaseUrl)!;

      expect(origin.allows('$kFakeBaseUrl/status/abc'), isTrue);
      expect(origin.allows('http://gremio.example/status/abc'), isFalse);
      // A suffix match would let this through — it must not.
      expect(
        origin.allows('https://gremio.example.attacker.invalid/status/abc'),
        isFalse,
      );
      expect(origin.allows('https://other.invalid/status/abc'), isFalse);
      expect(origin.allows('https://user:pw@gremio.example/status'), isFalse);
      expect(origin.allows('https://gremio.example:8443/status'), isFalse);
      expect(origin.allows(''), isFalse);
      expect(origin.allows(null), isFalse);
    });

    test('refuses to be built from anything but HTTPS', () {
      expect(GremioOrigin.parse('http://gremio.example'), isNull);
      expect(GremioOrigin.parse(''), isNull);
      expect(GremioOrigin.parse('  '), isNull);
      expect(GremioOrigin.parse('gremio.example'), isNull);
      expect(GremioOrigin.parse('https://user:pw@gremio.example'), isNull);
    });

    test('never puts a token-bearing path in its own description', () {
      final GremioOrigin origin = GremioOrigin.parse(kFakeBaseUrl)!;
      expect(origin.toString(), isNot(contains('testtoken')));
    });
  });

  group('parsing a status response', () {
    test('reads every field of an application', () {
      final CaseStatus? status = CaseStatus.fromJson(
        applicationStatusBody(
          publicNote: 'Bitte reiche noch eine Quittung nach.',
          resubmittedAt: '2026-08-06T09:00:00.000Z',
          archived: true,
          canUpload: true,
          submitMode: 'receipt',
          documents: <Map<String, dynamic>>[
            <String, dynamic>{
              'kind': 'finance_request',
              'label': 'Finanzantrag',
              'filename': 'Finanzantrag.pdf',
              'mimeType': 'application/pdf',
              'downloadUrl': '$kFakeBaseUrl/api/status/testtoken/attachment/12',
            },
          ],
        ),
      );

      expect(status, isA<ApplicationCaseStatus>());
      final ApplicationCaseStatus app = status! as ApplicationCaseStatus;
      expect(app.title, 'Grillabend am FB5');
      expect(app.applicant, 'Testperson');
      expect(app.statusName, 'In Bearbeitung');
      expect(app.number, 'A_0042_2026');
      expect(app.archived, isTrue);
      expect(app.resubmittedAt, isNotNull);
      expect(app.publicNote, 'Bitte reiche noch eine Quittung nach.');
      expect(app.documents, hasLength(1));
      expect(app.documents.single.kind, 'finance_request');
      expect(app.actions.canUploadDocuments, isTrue);
      expect(app.actions.submitMode, 'receipt');
    });

    test('reads every field of a feedback', () {
      final CaseStatus? status = CaseStatus.fromJson(
        feedbackStatusBody(submitterName: 'Max Mustermann'),
      );

      expect(status, isA<FeedbackCaseStatus>());
      final FeedbackCaseStatus fb = status! as FeedbackCaseStatus;
      expect(fb.area, 'Bibliothek');
      expect(fb.submitterName, 'Max Mustermann');
      expect(fb.text, 'Die Öffnungszeiten sollten verlängert werden.');
      expect(fb.documents, isEmpty);
      expect(fb.actions.canUploadDocuments, isFalse);
      expect(fb.actions.submitMode, isNull);
    });

    test('keeps a null status name as null instead of inventing one', () {
      final CaseStatus? status = CaseStatus.fromJson(
        applicationStatusBody(name: null, number: null),
      );

      expect(status!.statusName, isNull);
      expect(status.number, isNull);
    });

    test('ignores unknown extra fields', () {
      final Map<String, dynamic> body = applicationStatusBody()
        ..['somethingNewTheServerAdded'] = <String, dynamic>{'a': 1};

      expect(CaseStatus.fromJson(body), isA<ApplicationCaseStatus>());
    });

    test('refuses a body that is not one of the two documented types', () {
      expect(
        CaseStatus.fromJson(<String, dynamic>{'type': 'inventory'}),
        isNull,
      );
      expect(CaseStatus.fromJson(<String, dynamic>{}), isNull);
      expect(CaseStatus.fromJson('nope'), isNull);
      // Missing required links: unusable, so not a status at all.
      final Map<String, dynamic> broken = applicationStatusBody()
        ..remove('statusUrl');
      expect(CaseStatus.fromJson(broken), isNull);
    });

    test('leaves a missing document filename empty for the UI to name', () {
      // A hardcoded German fallback ended up as the viewer title (AGENTS §6).
      final StatusDocument? document = StatusDocument.fromJson(
        <String, dynamic>{
          'kind': 'other',
          'downloadUrl': '$kFakeStatusUrl/documents/1',
        },
      );
      expect(document, isNotNull);
      expect(document!.filename, isNull);
      expect(document.label, 'other');
    });

    test('never names a link in its own description', () {
      final CaseStatus status = CaseStatus.fromJson(applicationStatusBody())!;
      expect(status.toString(), isNot(contains('testtoken')));
    });

    test('GremioOrigin refuses empty userinfo, backslashes, controls and oversized URLs', () {
      final GremioOrigin origin = GremioOrigin.parse(kFakeBaseUrl)!;
      expect(origin.allows('https://@gremio.example/status/token'), isFalse);
      expect(origin.allows('https://:@gremio.example/status/token'), isFalse);
      expect(
        origin.allows('https://gremio.example\\@evil.example/status/token'),
        isFalse,
      );
      expect(origin.allows('https://gremio.example/status/\r\nfoo'), isFalse);
      expect(origin.allows('https://gremio.example/status/\u202Efoo'), isFalse);
      expect(
        origin.allows('https://gremio.example/status/${'a' * 5000}'),
        isFalse,
      );
      expect(GremioOrigin.parse('https://@gremio.example'), isNull);
    });
  });
}
