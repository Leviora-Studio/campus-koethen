// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The rules that decide whether a student loses work, or files something
/// twice.
library;

import 'dart:async';

import 'package:campus_koethen/features/requests/application/case_status_controller.dart';
import 'package:campus_koethen/features/requests/application/requests_controller.dart';
import 'package:campus_koethen/features/requests/application/requests_local_data_wiper.dart';
import 'package:campus_koethen/features/requests/application/requests_providers.dart';
import 'package:campus_koethen/features/requests/application/submissions_controller.dart';
import 'package:campus_koethen/features/requests/data/encrypted_request_store.dart';
import 'package:campus_koethen/features/requests/domain/application_files.dart';
import 'package:campus_koethen/features/requests/domain/case_status.dart';
import 'package:campus_koethen/features/requests/domain/idempotency_key.dart';
import 'package:campus_koethen/features/requests/domain/request_drafts.dart';
import 'package:campus_koethen/features/requests/domain/request_gateway.dart';
import 'package:campus_koethen/features/requests/domain/status_gateway.dart';
import 'package:campus_koethen/features/requests/domain/submitted_case.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_gremio.dart';

final DateTime _now = DateTime(2026, 8, 6, 12);

const SubmissionAccepted _accepted = SubmissionAccepted(
  statusUrl: kFakeStatusUrl,
  receiptPdfUrl: kFakeReceiptUrl,
  number: 'A_0042_2026',
  wasReplay: false,
);

ProviderContainer _container({
  required FlakyRequestStore store,
  required ScriptedRequestGateway gateway,
  required FakeAttachmentStore attachments,
  ScriptedStatusGateway? status,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      requestStoreProvider.overrideWithValue(store),
      requestGatewayProvider.overrideWithValue(gateway),
      attachmentStoreProvider.overrideWithValue(attachments),
      if (status != null) statusGatewayProvider.overrideWithValue(status),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<FeedbackDraft> _feedbackDraft(ProviderContainer container) async {
  await container.read(requestsProvider.future);
  final FeedbackDraft draft = container
      .read(requestsProvider.notifier)
      .createFeedback(now: _now)
      .copyWith(areaId: 1, feedback: 'Ein Hinweis.');
  await container.read(requestsProvider.notifier).save(draft, now: _now);
  return draft;
}

void main() {
  group('a successful submission', () {
    test('records the case BEFORE the draft is removed', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted);
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitRecorded>());
      expect(store.cases, hasLength(1));
      expect(store.cases.single.statusUrl, kFakeStatusUrl);
      expect(store.drafts, isEmpty);
    });

    test('keeps the draft when the case cannot be stored', () async {
      // The worst case: the committee has it, and the only way back may be
      // lost. Deleting the draft here would throw away the retry as well.
      final FlakyRequestStore store = FlakyRequestStore(failCaseWrites: true);
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitStoreFailed>());
      expect(store.drafts, hasLength(1));
      expect(store.drafts.single.id, draft.id);
    });
  });

  group('a failed submission', () {
    test('loses nothing the user typed', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(
          const SubmissionRejected(message: 'Bitte Feedback eingeben.'),
        ),
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);

      await container.read(requestsProvider.notifier).submit(draft, now: _now);

      expect(store.drafts, hasLength(1));
      expect((store.drafts.single as FeedbackDraft).feedback, 'Ein Hinweis.');
      expect(store.cases, isEmpty);
    });
  });

  group('an ambiguous send attempt', () {
    Future<(ProviderContainer, FlakyRequestStore, ScriptedRequestGateway)>
    setUpFrozen() async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(
        const SubmissionOutcomeUnknown('transport'),
      );
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(requestsProvider.notifier).submit(draft, now: _now);
      return (container, store, gateway);
    }

    test('a 2xx without a usable link freezes instead of failing', () async {
      // E-02: the case very likely exists. A "failed" answer invited a fresh
      // submission; frozen, only the identical replay can follow.
      final FlakyRequestStore store = FlakyRequestStore();
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(
          const SubmissionOutcomeUnknown.acceptedWithoutUsableLink(
            'accepted-without-usable-status-url',
          ),
        ),
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);

      await container.read(requestsProvider.notifier).submit(draft, now: _now);

      expect(store.drafts.single.isFrozen, isTrue);
      expect(store.cases, isEmpty, reason: 'never stored without its link');
    });

    test('freezes the draft so its payload cannot drift', () async {
      final (container, store, _) = await setUpFrozen();

      expect(store.drafts.single.isFrozen, isTrue);
      expect(store.drafts.single.pending!.firstAttemptAt, _now);

      // An edit is refused rather than silently changing the retry payload.
      final FeedbackDraft frozen = store.drafts.single as FeedbackDraft;
      await container
          .read(requestsProvider.notifier)
          .save(frozen.copyWith(feedback: 'Anderer Text'), now: _now);

      expect((store.drafts.single as FeedbackDraft).feedback, 'Ein Hinweis.');
    });

    test('a retry reuses the same key and the same payload', () async {
      final (container, store, gateway) = await setUpFrozen();
      gateway.result = _accepted;

      await container
          .read(requestsProvider.notifier)
          .submit(
            store.drafts.single as FeedbackDraft,
            now: _now.add(const Duration(hours: 1)),
          );

      expect(gateway.keysUsed, hasLength(2));
      expect(gateway.keysUsed.first, gateway.keysUsed.last);
      expect(gateway.fingerprints.first, gateway.fingerprints.last);
    });

    test('a second ambiguous attempt keeps the FIRST attempt time', () async {
      // The server measures the 30 days from the original — a later retry must
      // not silently extend the window.
      final (container, store, _) = await setUpFrozen();

      await container
          .read(requestsProvider.notifier)
          .submit(
            store.drafts.single as FeedbackDraft,
            now: _now.add(const Duration(days: 2)),
          );

      expect(store.drafts.single.pending!.firstAttemptAt, _now);
    });

    test('stops instead of sending once the key is 30 days old', () async {
      final (container, store, gateway) = await setUpFrozen();
      gateway.result = _accepted;
      final int before = gateway.keysUsed.length;

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(
            store.drafts.single as FeedbackDraft,
            now: _now.add(const Duration(days: 31)),
          );

      expect(outcome, isA<SubmitKeyExpired>());
      expect(
        gateway.keysUsed.length,
        before,
        reason: 'nothing may go out that could become a second case',
      );
      expect(store.cases, isEmpty);
    });

    test('refuses to send when a frozen payload no longer matches', () async {
      final (container, store, gateway) = await setUpFrozen();
      gateway.result = _accepted;
      final FeedbackDraft frozen = store.drafts.single as FeedbackDraft;
      final int before = gateway.keysUsed.length;

      // Simulates a bug that mutated a frozen draft.
      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(frozen.copyWith(feedback: 'Verändert'), now: _now);

      expect(outcome, isA<SubmitPayloadChanged>());
      expect(gateway.keysUsed.length, before);
    });

    test('can be released deliberately, which is the only way on', () async {
      final (container, store, _) = await setUpFrozen();

      await container
          .read(requestsProvider.notifier)
          .unfreeze(store.drafts.single.id);

      expect(store.drafts.single.isFrozen, isFalse);
    });

    test('a deliberate new case gets a fresh key', () async {
      // Released as a NEW case, the draft may be edited. Under the old key the
      // server — if it still knows that key — answers a changed payload with a
      // 409 that has nothing to do with what the person decided.
      final (container, store, gateway) = await setUpFrozen();
      final String oldKey = store.drafts.single.idempotencyKey;

      await container
          .read(requestsProvider.notifier)
          .unfreeze(store.drafts.single.id);

      final String newKey = store.drafts.single.idempotencyKey;
      expect(newKey, isNot(oldKey));
      expect(IdempotencyKey.isValid(newKey), isTrue);

      gateway.result = _accepted;
      await container
          .read(requestsProvider.notifier)
          .submit(store.drafts.single as FeedbackDraft, now: _now);
      expect(gateway.keysUsed.last, newKey);
    });

    test('a clear refusal of the replay leaves the draft frozen', () async {
      // The refusal is shown with a way out (the form offers the release);
      // the controller itself never thaws on its own.
      final (container, store, gateway) = await setUpFrozen();
      gateway.result = const SubmissionTargetGone();

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(store.drafts.single as FeedbackDraft, now: _now);

      expect(outcome, isA<SubmitGatewaySaid>());
      expect(store.drafts.single.isFrozen, isTrue);
    });
  });

  group('an attempt that never left the device', () {
    test('does not freeze the draft', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(
          const SubmissionNotSent(SubmissionNotSentReason.cancelled),
        ),
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitGatewaySaid>());
      expect(store.drafts.single.isFrozen, isFalse);
    });
  });

  group('wiping while a submission runs', () {
    test('cancels the request and writes nothing back', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final FakeAttachmentStore attachments = FakeAttachmentStore();
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(
        const SubmissionOutcomeUnknown('cancelled'),
      )..gate = Completer<void>();
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: attachments,
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);
      final SubmissionCancelToken cancel = SubmissionCancelToken();

      final Future<SubmitOutcome> running = container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now, cancel: cancel);
      await Future<void>.delayed(Duration.zero);

      expect(await container.read(requestsLocalDataWiperProvider).wipe(), true);
      expect(cancel.isCancelled, isTrue);
      gateway.gate!.complete();

      expect(await running, isA<SubmitDiscarded>());
      expect(store.drafts, isEmpty, reason: 'no frozen draft comes back');
      expect(store.cases, isEmpty);
    });

    test('an accepted answer arriving after the wipe is dropped', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted)
        ..gate = Completer<void>();
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);

      final Future<SubmitOutcome> running = container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);
      await Future<void>.delayed(Duration.zero);
      await container.read(requestsLocalDataWiperProvider).wipe();
      gateway.gate!.complete();

      expect(await running, isA<SubmitDiscarded>());
      expect(store.cases, isEmpty, reason: 'no status link is written back');
      expect(store.drafts, isEmpty);
    });

    test('the wipe moves on to a fresh store', () async {
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      expect(container.read(requestsDataGenerationProvider), 0);

      expect(await container.read(requestsLocalDataWiperProvider).wipe(), true);

      expect(container.read(requestsDataGenerationProvider), 1);
    });

    test('a status write-back queued before the wipe writes nothing into the '
        'fresh store', () async {
      final SubmittedCase stored = SubmittedCase(
        id: 'a',
        kind: RequestKind.financeApplication,
        submittedAt: _now,
        statusUrl: kFakeStatusUrl,
        receiptPdfUrl: kFakeReceiptUrl,
      );
      final FlakyRequestStore before = FlakyRequestStore()
        ..cases = <SubmittedCase>[stored]
        ..writeDelay = const Duration(milliseconds: 20);
      final FlakyRequestStore after = FlakyRequestStore();
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          requestStoreProvider.overrideWith(
            (Ref ref) =>
                ref.watch(requestsDataGenerationProvider) == 0 ? before : after,
          ),
          requestGatewayProvider.overrideWithValue(
            ScriptedRequestGateway(_accepted),
          ),
          attachmentStoreProvider.overrideWithValue(FakeAttachmentStore()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(submissionsProvider.future);
      final SubmissionsController submissions = container.read(
        submissionsProvider.notifier,
      );

      // One write-back is being stored, a second one waits behind it.
      final Future<void> first = submissions.noteServerFacts('a', number: '1');
      final Future<void> second = submissions.noteServerFacts('a', number: '2');
      await Future<void>.delayed(Duration.zero);
      // The generation moves on while both are still under way.
      container.read(requestsDataGenerationProvider.notifier).advance();
      await Future.wait(<Future<void>>[first, second]);

      expect(after.cases, isEmpty, reason: 'no status link reaches it');
      expect(after.caseWrites, 0);
    });
  });

  group('a submission in flight (E-01, VE-N02)', () {
    Future<
      (
        ProviderContainer,
        FlakyRequestStore,
        ScriptedRequestGateway,
        FeedbackDraft,
      )
    >
    sending() async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted)
        ..gate = Completer<void>();
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: FakeAttachmentStore(),
      );
      await container.read(submissionsProvider.future);
      final FeedbackDraft draft = await _feedbackDraft(container);
      return (container, store, gateway, draft);
    }

    test('locks the draft until the attempt has ended', () async {
      final (container, store, gateway, draft) = await sending();
      final RequestsController controller = container.read(
        requestsProvider.notifier,
      );

      final Future<SubmitOutcome> running = controller.submit(draft, now: _now);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(requestsInFlightProvider), contains(draft.id));

      // Every way of changing what is being sent is refused meanwhile.
      await controller.save(draft.copyWith(feedback: 'Anders'), now: _now);
      await controller.delete(draft.id);
      await controller.unfreeze(draft.id);
      expect((store.drafts.single as FeedbackDraft).feedback, 'Ein Hinweis.');
      expect(store.drafts.single.idempotencyKey, draft.idempotencyKey);

      // A second form on the same draft cannot start a parallel request.
      expect(await controller.submit(draft, now: _now), isA<SubmitInFlight>());
      expect(gateway.keysUsed, hasLength(1));

      gateway.gate!.complete();
      expect(await running, isA<SubmitRecorded>());
      expect(container.read(requestsInFlightProvider), isEmpty);
    });

    test('a deleted draft is not brought back by the freeze', () async {
      final (container, store, gateway, draft) = await sending();
      gateway.result = const SubmissionOutcomeUnknown('transport');
      final RequestsController controller = container.read(
        requestsProvider.notifier,
      );

      final Future<SubmitOutcome> running = controller.submit(draft, now: _now);
      await Future<void>.delayed(Duration.zero);
      await controller.delete(draft.id);
      gateway.gate!.complete();
      await running;

      // The delete was refused, so the one stored draft is the frozen one.
      expect(store.drafts.single.id, draft.id);
      expect(store.drafts.single.isFrozen, isTrue);
    });
  });

  // New finance applications are filed in the browser (AGENTS.md §2). A draft
  // an earlier version stored — with the copy of a student card in the
  // encrypted file store — is still on the device and has to stay removable.
  group('an application draft of an earlier version', () {
    Future<
      (
        ProviderContainer,
        FlakyRequestStore,
        FakeAttachmentStore,
        ScriptedRequestGateway,
      )
    >
    stored({PendingSubmission? pending}) async {
      final FakeAttachmentStore attachments = FakeAttachmentStore();
      final FlakyRequestStore store = FlakyRequestStore()
        ..drafts = <RequestDraft>[
          FinanceApplicationDraft(
            id: 'draft-old',
            createdAt: _now,
            updatedAt: _now,
            idempotencyKey: IdempotencyKey.generate(),
            pending: pending,
            locationId: 1,
            title: 'Grillabend',
            applicant: 'Testperson',
            files: <ApplicationFileSlot, RequestAttachment>{
              ApplicationFileSlot.financeRequest: attachments.seed(
                'antrag.pdf',
                <int>[1],
              ),
              ApplicationFileSlot.studentCard: attachments.seed(
                'ausweis.pdf',
                <int>[2],
              ),
            },
          ),
        ];
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted);
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: attachments,
      );
      await container.read(requestsProvider.future);
      return (container, store, attachments, gateway);
    }

    test('is still listed', () async {
      final (container, _, _, _) = await stored();

      final RequestDraft listed = container
          .read(requestsProvider)
          .value!
          .single;
      expect(listed, isA<FinanceApplicationDraft>());
      expect((listed as FinanceApplicationDraft).title, 'Grillabend');
    });

    test('deleting it removes the files stored with it', () async {
      final (container, store, attachments, _) = await stored();
      expect(attachments.entries, hasLength(2));

      await container.read(requestsProvider.notifier).delete('draft-old');

      expect(store.drafts, isEmpty);
      expect(
        attachments.entries,
        isEmpty,
        reason: 'the copy of the student card must not outlive its draft',
      );
    });

    test('keeps the draft when deleting its stored files fails so cleanup can retry', () async {
      final (container, store, attachments, _) = await stored();
      attachments.failDeletes = true;

      await expectLater(
        container.read(requestsProvider.notifier).delete('draft-old'),
        throwsA(anything),
      );

      expect(store.drafts, hasLength(1));
      expect(store.drafts.single.id, 'draft-old');
      expect(attachments.entries, hasLength(2));
    });

    test('survives unchanged when another draft is saved', () async {
      final (container, store, attachments, _) = await stored();

      await _feedbackDraft(container);

      final FinanceApplicationDraft kept = store.drafts
          .whereType<FinanceApplicationDraft>()
          .single;
      expect(kept.title, 'Grillabend');
      expect(kept.files, hasLength(2));
      expect(attachments.entries, hasLength(2));
    });

    test('cannot be released for another send attempt', () async {
      final (container, store, _, gateway) = await stored(
        pending: PendingSubmission(firstAttemptAt: _now, fingerprint: 'old'),
      );
      final String key = store.drafts.single.idempotencyKey;

      await container.read(requestsProvider.notifier).unfreeze('draft-old');

      expect(store.drafts.single.isFrozen, isTrue);
      expect(store.drafts.single.idempotencyKey, key);
      expect(gateway.keysUsed, isEmpty, reason: 'nothing is sent from here');
    });
  });

  group('storage failing around a submission (VE-N01, E-04)', () {
    test('an accepted but unrecorded case freezes the draft', () async {
      // VE-N01: the endpoint has the case under this key. An edit followed
      // by "try again" would answer 409 and the status link would be gone.
      final FlakyRequestStore store = FlakyRequestStore(failCaseWrites: true);
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted);
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitStoreFailed>());
      expect(store.drafts.single.isFrozen, isTrue);

      // Only the identical payload may go out again.
      final FeedbackDraft frozen = store.drafts.single as FeedbackDraft;
      expect(
        await container
            .read(requestsProvider.notifier)
            .submit(frozen.copyWith(feedback: 'Anders'), now: _now),
        isA<SubmitPayloadChanged>(),
      );
      store.failCaseWrites = false;
      expect(
        await container
            .read(requestsProvider.notifier)
            .submit(frozen, now: _now),
        isA<SubmitRecorded>(),
      );
      expect(gateway.keysUsed.toSet(), hasLength(1));
      expect(store.cases.single.statusUrl, kFakeStatusUrl);
    });

    test('a freeze that cannot be stored is reported, not thrown', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(
          const SubmissionOutcomeUnknown('transport'),
        ),
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      store.failDraftWrites = true;

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitDraftStoreFailed>());
      // This session still refuses edits even though the disk did not keep
      // the freeze.
      expect(
        container.read(requestsProvider.notifier).byId(draft.id)!.isFrozen,
        isTrue,
      );
      expect(container.read(requestsInFlightProvider), isEmpty);
    });

    test('a recorded case stays recorded when the draft cannot go', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);
      store.failDraftWrites = true;

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitRecorded>());
      expect(store.cases.single.statusUrl, kFakeStatusUrl);
    });

    test('a gateway that throws counts as an unknown outcome', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted)
        ..failure = StateError('client bug');
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitGatewaySaid>());
      expect(
        (outcome as SubmitGatewaySaid).result,
        isA<SubmissionOutcomeUnknown>(),
      );
      expect(store.drafts.single.isFrozen, isTrue);
    });
  });

  group('storage that cannot be read (E-03)', () {
    SubmittedCase storedCase(String id) => SubmittedCase(
      id: id,
      kind: RequestKind.feedback,
      submittedAt: _now,
      statusUrl: kFakeStatusUrl,
      receiptPdfUrl: kFakeReceiptUrl,
    );

    test('an unreadable case list is an error, never an empty list', () async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[storedCase('old-case')]
        ..failCaseReads = true;
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );

      await expectLater(
        container.read(submissionsProvider.future),
        throwsA(isA<RequestStoreUnavailable>()),
      );
    });

    test('a case is never added over a list that failed to load', () async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[storedCase('old-case')]
        ..failCaseReads = true;
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      await expectLater(
        container.read(submissionsProvider.future),
        throwsA(isA<RequestStoreUnavailable>()),
      );

      // The disk recovers, but the screen still holds the failed load.
      store.failCaseReads = false;
      final SubmissionsController notifier = container.read(
        submissionsProvider.notifier,
      );
      await expectLater(
        notifier.add(storedCase('new-case')),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      await expectLater(
        notifier.remove('old-case'),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      expect(store.caseWrites, 0);
      expect(store.cases.single.id, 'old-case');
    });

    test('a case added during the first load keeps the stored ones', () async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[storedCase('old-case')]
        ..readDelay = const Duration(milliseconds: 20);
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );

      // No `await ...future` first: the form submits while the list is
      // still being read.
      await container
          .read(submissionsProvider.notifier)
          .add(storedCase('new-case'));

      expect(store.cases.map((SubmittedCase c) => c.id).toSet(), <String>{
        'old-case',
        'new-case',
      });
    });

    test('concurrent writes never lose a case', () async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..writeDelay = const Duration(milliseconds: 10);
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      await container.read(submissionsProvider.future);
      final SubmissionsController notifier = container.read(
        submissionsProvider.notifier,
      );
      await notifier.add(storedCase('a'));

      // A submission landing while a status refresh notes the case number.
      await Future.wait(<Future<void>>[
        notifier.add(storedCase('b')),
        notifier.noteServerFacts('a', number: 'A_1'),
        notifier.add(storedCase('c')),
      ]);

      expect(store.cases.map((SubmittedCase c) => c.id).toSet(), <String>{
        'a',
        'b',
        'c',
      });
      expect(
        store.cases.firstWhere((SubmittedCase c) => c.id == 'a').number,
        'A_1',
      );
    });

    test('a draft is never saved over drafts that failed to load', () async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..failDraftReads = true;
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      await expectLater(
        container.read(requestsProvider.future),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      store.failDraftReads = false;

      final RequestsController notifier = container.read(
        requestsProvider.notifier,
      );
      final FeedbackDraft draft = notifier
          .createFeedback(now: _now)
          .copyWith(areaId: 1, feedback: 'Neu.');
      await expectLater(
        notifier.save(draft, now: _now),
        throwsA(isA<RequestStoreUnavailable>()),
      );
      expect(store.draftWrites, 0);
    });

    test('nothing is sent while the case list cannot be read', () async {
      // Sending first and failing to record afterwards would strand the one
      // status link the endpoint hands out.
      final FlakyRequestStore store = FlakyRequestStore()..failCaseReads = true;
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted);
      final ProviderContainer container = _container(
        store: store,
        gateway: gateway,
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);

      final SubmitOutcome outcome = await container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);

      expect(outcome, isA<SubmitStoreUnavailable>());
      expect(gateway.keysUsed, isEmpty);
      expect(store.drafts.single.isFrozen, isFalse);
    });
  });

  group('the status controller', () {
    SubmittedCase caseOf(String id) => SubmittedCase(
      id: id,
      kind: RequestKind.financeApplication,
      submittedAt: _now,
      statusUrl: kFakeStatusUrl,
      receiptPdfUrl: kFakeReceiptUrl,
    );

    test('joins concurrent requests for the same case into one', () async {
      final ScriptedStatusGateway status = ScriptedStatusGateway(
        StatusLoaded(_loadedStatus()),
        delay: const Duration(milliseconds: 20),
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);

      final CaseStatusController controller = container.read(
        caseStatusProvider.notifier,
      );
      await Future.wait(<Future<StatusResult>>[
        controller.refresh(caseOf('a'), now: _now),
        controller.refresh(caseOf('a'), now: _now),
        controller.refresh(caseOf('a'), now: _now),
      ]);

      expect(status.calls, 1, reason: 'single flight');
    });

    test('sends the stored link, and only that', () async {
      final ScriptedStatusGateway status = ScriptedStatusGateway(
        StatusLoaded(_loadedStatus()),
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);

      await container
          .read(caseStatusProvider.notifier)
          .refresh(caseOf('a'), now: _now);

      expect(status.urls, <String>[kFakeStatusUrl]);
    });

    test('honours Retry-After and stops asking until it passes', () async {
      final ScriptedStatusGateway status = ScriptedStatusGateway(
        const StatusRateLimited(retryAfter: Duration(seconds: 60)),
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);
      final CaseStatusController controller = container.read(
        caseStatusProvider.notifier,
      );

      await controller.refresh(caseOf('a'), now: _now);
      expect(status.calls, 1);

      // Inside the window: nothing goes out.
      await controller.refresh(
        caseOf('a'),
        now: _now.add(const Duration(seconds: 30)),
      );
      expect(status.calls, 1);

      // After it: allowed again.
      await controller.refresh(
        caseOf('a'),
        now: _now.add(const Duration(seconds: 61)),
      );
      expect(status.calls, 2);
    });

    test('a 429 on one case pauses every case (E-09)', () async {
      // The rate limit belongs to this client, not to one case: "nothing is
      // sent until Retry-After has passed" (docs/requests.md §7).
      final ScriptedStatusGateway status = ScriptedStatusGateway(
        const StatusRateLimited(retryAfter: Duration(seconds: 60)),
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);
      final CaseStatusController controller = container.read(
        caseStatusProvider.notifier,
      );

      await controller.refresh(caseOf('a'), now: _now);
      final StatusResult other = await controller.refresh(
        caseOf('b'),
        now: _now.add(const Duration(seconds: 30)),
      );

      expect(status.calls, 1);
      expect(other, isA<StatusRateLimited>());

      await controller.refresh(
        caseOf('b'),
        now: _now.add(const Duration(seconds: 61)),
      );
      expect(status.calls, 2);
    });

    test('refreshing the list stops at the first 429 (E-09)', () async {
      final ScriptedStatusGateway status = ScriptedStatusGateway(
        const StatusRateLimited(retryAfter: Duration(seconds: 60)),
        delay: const Duration(milliseconds: 5),
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);

      await container.read(caseStatusProvider.notifier).refreshAll(
        <SubmittedCase>[for (int i = 0; i < 9; i++) caseOf('case-$i')],
        now: _now,
      );

      // Only what was already in flight when the 429 came back.
      expect(
        status.calls,
        lessThanOrEqualTo(CaseStatusController.maxConcurrentRefreshes),
      );
    });

    test('wiping local data drops statuses held in memory (E-10)', () async {
      final ScriptedStatusGateway status = ScriptedStatusGateway(
        StatusLoaded(_loadedStatus()),
        delay: const Duration(milliseconds: 20),
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);
      final CaseStatusController controller = container.read(
        caseStatusProvider.notifier,
      );
      await controller.refresh(caseOf('a'), now: _now);
      expect(container.read(caseStatusProvider), isNotEmpty);

      // One more fetch is still running when the wipe happens.
      final Future<StatusResult> late = controller.refresh(
        caseOf('b'),
        now: _now.add(const Duration(minutes: 5)),
      );
      expect(await container.read(requestsLocalDataWiperProvider).wipe(), true);
      await late;

      expect(container.read(caseStatusProvider), isEmpty);
    });

    test('refreshes many cases at a bounded concurrency', () async {
      int running = 0;
      int peak = 0;
      final ScriptedStatusGateway status = _CountingStatusGateway(
        onStart: () {
          running++;
          if (running > peak) peak = running;
        },
        onEnd: () => running--,
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);

      await container.read(caseStatusProvider.notifier).refreshAll(
        <SubmittedCase>[for (int i = 0; i < 9; i++) caseOf('case-$i')],
        now: _now,
      );

      expect(status.calls, 9);
      expect(
        peak,
        lessThanOrEqualTo(CaseStatusController.maxConcurrentRefreshes),
      );
    });

    test('keeps a loaded status when a later refresh fails', () async {
      final ScriptedStatusGateway status = ScriptedStatusGateway(
        StatusLoaded(_loadedStatus()),
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: status,
      );
      await container.read(submissionsProvider.future);
      final CaseStatusController controller = container.read(
        caseStatusProvider.notifier,
      );

      await controller.refresh(caseOf('a'), now: _now);
      status.result = const StatusUnavailable('transport');
      await controller.refresh(
        caseOf('a'),
        now: _now.add(const Duration(minutes: 5)),
      );

      // A failed refresh must not blank a screen the user is reading.
      expect(controller.stateFor('a').hasStatus, isTrue);
      expect(controller.stateFor('a').error, isA<StatusUnavailable>());
    });
  });

  group('storage', () {
    test('a status response is never written to disk', () async {
      // The endpoint answers `no-store`. Only the number and title — neither
      // secret — are kept, so the list reads sensibly offline.
      final FlakyRequestStore store = FlakyRequestStore();
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: ScriptedStatusGateway(StatusLoaded(_loadedStatus())),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);
      await container.read(requestsProvider.notifier).submit(draft, now: _now);

      await container
          .read(caseStatusProvider.notifier)
          .refresh(store.cases.single, now: _now);

      final Map<String, dynamic> stored = store.cases.single.toJson();
      expect(stored.containsKey('status'), isFalse);
      expect(stored.containsKey('publicNote'), isFalse);
      expect(stored.containsKey('documents'), isFalse);
    });

    test('forgetting a case takes its cached status with it', () async {
      final FlakyRequestStore store = FlakyRequestStore();
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: ScriptedStatusGateway(StatusLoaded(_loadedStatus())),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);
      await container.read(requestsProvider.notifier).submit(draft, now: _now);
      final String id = store.cases.single.id;
      await container
          .read(caseStatusProvider.notifier)
          .refresh(store.cases.single, now: _now);

      await container.read(submissionsProvider.notifier).remove(id);
      container.read(caseStatusProvider.notifier).forget(id);

      expect(store.cases, isEmpty);
      expect(
        container.read(caseStatusProvider.notifier).stateFor(id).hasStatus,
        isFalse,
      );
    });

    test(
      'failed draft writes keep state intact on delete, unfreeze and save',
      () async {
        final FlakyRequestStore store = FlakyRequestStore();
        final ProviderContainer container = _container(
          store: store,
          gateway: ScriptedRequestGateway(
            const SubmissionOutcomeUnknown('transport'),
          ),
          attachments: FakeAttachmentStore(),
        );
        final FeedbackDraft draft = await _feedbackDraft(container);
        // Freeze draft on disk.
        await container
            .read(requestsProvider.notifier)
            .submit(draft, now: _now);
        final FeedbackDraft frozen =
            container.read(requestsProvider.notifier).byId(draft.id)!
                as FeedbackDraft;
        expect(frozen.isFrozen, isTrue);

        // Create a second non-frozen draft so we can test save failure too.
        final FeedbackDraft editable = container
            .read(requestsProvider.notifier)
            .createFeedback(now: _now.add(const Duration(seconds: 1)))
            .copyWith(feedback: 'Original');
        await container
            .read(requestsProvider.notifier)
            .save(editable, now: _now);

        store.failDraftWrites = true;

        // 1. Failed unfreeze must keep the draft frozen with its original key.
        await expectLater(
          container.read(requestsProvider.notifier).unfreeze(frozen.id),
          throwsA(isA<RequestStoreUnavailable>()),
        );
        final FeedbackDraft afterFailedUnfreeze =
            container.read(requestsProvider.notifier).byId(frozen.id)!
                as FeedbackDraft;
        expect(afterFailedUnfreeze.isFrozen, isTrue);
        expect(afterFailedUnfreeze.idempotencyKey, frozen.idempotencyKey);

        // 2. Failed delete must keep the draft in state so later saves never drop it.
        await expectLater(
          container.read(requestsProvider.notifier).delete(frozen.id),
          throwsA(isA<RequestStoreUnavailable>()),
        );
        expect(
          container.read(requestsProvider.notifier).byId(frozen.id),
          isNotNull,
        );

        // 3. Failed save must keep the previous saved content in state.
        await expectLater(
          container
              .read(requestsProvider.notifier)
              .save(editable.copyWith(feedback: 'Unsaved'), now: _now),
          throwsA(isA<RequestStoreUnavailable>()),
        );
        final FeedbackDraft afterFailedSave =
            container.read(requestsProvider.notifier).byId(editable.id)!
                as FeedbackDraft;
        expect(afterFailedSave.feedback, 'Original');
      },
    );

    test('serializes save against submit freeze and concurrent delete, and blocks post-wipe resurrection', () async {
      // 1. In-flight save racing with submit freeze must not revert the frozen draft.
      final Completer<void> saveStarted = Completer<void>();
      final Completer<void> saveGate = Completer<void>();
      final _GatedDraftWriteStore store = _GatedDraftWriteStore(
        gateOnWriteIndex: 2,
        writeStarted: saveStarted,
        writeGate: saveGate,
      );
      final ProviderContainer container = _container(
        store: store,
        gateway: ScriptedRequestGateway(
          const SubmissionOutcomeUnknown('transport'),
        ),
        attachments: FakeAttachmentStore(),
      );
      final FeedbackDraft draft = await _feedbackDraft(container);
      await container.read(submissionsProvider.future);
      final RequestsController controller = container.read(
        requestsProvider.notifier,
      );

      final Future<void> lateSave = controller.save(
        draft.copyWith(feedback: 'Typed right before submit'),
        now: _now.add(const Duration(seconds: 1)),
      );
      await saveStarted.future;

      final Future<SubmitOutcome> submitting = controller.submit(
        draft.copyWith(feedback: 'Typed right before submit'),
        now: _now.add(const Duration(seconds: 2)),
      );
      await pumpEventQueue();

      saveGate.complete();
      await Future.wait<Object?>(<Future<Object?>>[lateSave, submitting]);

      expect(controller.byId(draft.id)!.isFrozen, isTrue);
      expect(store.drafts.single.isFrozen, isTrue);

      // 2. Concurrent save(draftA_v2) + delete(draftB) must not drop draftA_v2.
      final Completer<void> save2Started = Completer<void>();
      final Completer<void> save2Gate = Completer<void>();
      final _GatedDraftWriteStore store2 = _GatedDraftWriteStore(
        gateOnWriteIndex: 3,
        writeStarted: save2Started,
        writeGate: save2Gate,
      );
      final ProviderContainer container2 = _container(
        store: store2,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      await container2.read(requestsProvider.future);
      final RequestsController controller2 = container2.read(
        requestsProvider.notifier,
      );
      final FeedbackDraft draftA = controller2
          .createFeedback(now: _now)
          .copyWith(feedback: 'A v1');
      final FeedbackDraft draftB = controller2
          .createFeedback(now: _now.add(const Duration(seconds: 1)))
          .copyWith(feedback: 'B');
      await controller2.save(draftA, now: _now);
      await controller2.save(draftB, now: _now.add(const Duration(seconds: 1)));

      final Future<void> updatingA = controller2.save(
        draftA.copyWith(feedback: 'A v2'),
        now: _now.add(const Duration(seconds: 2)),
      );
      await save2Started.future;
      final Future<void> deletingB = controller2.delete(draftB.id);
      await pumpEventQueue();

      save2Gate.complete();
      await Future.wait<void>(<Future<void>>[updatingA, deletingB]);

      expect(store2.drafts, hasLength(1));
      expect((store2.drafts.single as FeedbackDraft).feedback, 'A v2');
      expect((controller2.byId(draftA.id)! as FeedbackDraft).feedback, 'A v2');

      // 3. delete() awaiting attachment removal during wipe must NOT write into the Gen-1 store.
      final FlakyRequestStore beforeStore = FlakyRequestStore();
      final FlakyRequestStore afterStore = FlakyRequestStore();
      final Completer<void> deleteAllStarted = Completer<void>();
      final Completer<void> deleteAllGate = Completer<void>();
      final _GatedAttachmentStore attachments = _GatedAttachmentStore(
        deleteAllStarted: deleteAllStarted,
        deleteAllGate: deleteAllGate,
      );
      final FinanceApplicationDraft oldFinance = FinanceApplicationDraft(
        id: 'draft-finance',
        createdAt: _now,
        updatedAt: _now,
        idempotencyKey: IdempotencyKey.generate(),
        locationId: 1,
        files: <ApplicationFileSlot, RequestAttachment>{
          ApplicationFileSlot.studentCard: attachments.seed('id.pdf', <int>[1]),
        },
      );
      final FeedbackDraft survivor = FeedbackDraft(
        id: 'draft-survivor',
        createdAt: _now,
        updatedAt: _now,
        idempotencyKey: IdempotencyKey.generate(),
        feedback: 'Must stay wiped',
      );
      beforeStore.drafts = <RequestDraft>[oldFinance, survivor];

      final ProviderContainer container3 = ProviderContainer(
        overrides: <Override>[
          requestStoreProvider.overrideWith(
            (Ref ref) => ref.watch(requestsDataGenerationProvider) == 0
                ? beforeStore
                : afterStore,
          ),
          requestGatewayProvider.overrideWithValue(
            ScriptedRequestGateway(_accepted),
          ),
          attachmentStoreProvider.overrideWithValue(attachments),
        ],
      );
      addTearDown(container3.dispose);
      await container3.read(requestsProvider.future);

      final Future<void> deletingFinance = container3
          .read(requestsProvider.notifier)
          .delete(oldFinance.id);
      await deleteAllStarted.future;

      await container3.read(requestsLocalDataWiperProvider).wipe();
      deleteAllGate.complete();

      await expectLater(
        deletingFinance,
        throwsA(isA<RequestStoreUnavailable>()),
      );
      expect(
        afterStore.drafts,
        isEmpty,
        reason: 'pre-wipe delete must never write into the post-wipe store',
      );
    });

    test('wipe while submit or submissions add awaits initial load never throws UnmountedRefException', () async {
      // Finding 4: watching requestsProvider & submissionsProvider causes
      // wipe() invalidation to rebuild immediately and unmount Gen-0 ref.
      final Completer<void> readCasesStarted = Completer<void>();
      final Completer<void> readCasesGate = Completer<void>();
      final _GatedReadStore beforeStore = _GatedReadStore(
        readCasesStarted: readCasesStarted,
        readCasesGate: readCasesGate,
      );
      final FlakyRequestStore afterStore = FlakyRequestStore();
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(_accepted);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          requestStoreProvider.overrideWith(
            (Ref ref) => ref.watch(requestsDataGenerationProvider) == 0
                ? beforeStore
                : afterStore,
          ),
          requestGatewayProvider.overrideWithValue(gateway),
          attachmentStoreProvider.overrideWithValue(FakeAttachmentStore()),
        ],
      );
      addTearDown(container.dispose);

      // Keep both providers actively listened to, just like the UI does.
      container.listen(requestsProvider, (_, _) {});
      container.listen(submissionsProvider, (_, _) {});
      await container.read(requestsProvider.future);
      await readCasesStarted.future;

      final FeedbackDraft draft = container
          .read(requestsProvider.notifier)
          .createFeedback(now: _now)
          .copyWith(areaId: 1, feedback: 'Wiped mid-load.');
      final Future<SubmitOutcome> submitting = container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);
      final Future<void> addingCase = container
          .read(submissionsProvider.notifier)
          .add(
            SubmittedCase(
              id: 'case-mid-wipe',
              kind: RequestKind.feedback,
              submittedAt: _now,
              statusUrl: kFakeStatusUrl,
              receiptPdfUrl: kFakeReceiptUrl,
            ),
          );
      await pumpEventQueue();

      expect(
        await container.read(requestsLocalDataWiperProvider).wipe(),
        isTrue,
      );
      // Pump so Riverpod processes the invalidation rebuilds and unmounts
      // Gen-0 notifiers before the gated Gen-0 read completes.
      await pumpEventQueue();
      readCasesGate.complete();

      expect(await submitting, isA<SubmitDiscarded>());
      await expectLater(addingCase, throwsA(isA<RequestStoreUnavailable>()));
      expect(gateway.keysUsed, isEmpty);
      expect(afterStore.cases, isEmpty);
    });

    test('submit waits for stored drafts to load before recording or freezing so other drafts are never wiped', () async {
      // Finding 5 (accepted): recording a submission while drafts are still
      // loading must wait for readDrafts() so other drafts survive on disk.
      final Completer<void> read1Started = Completer<void>();
      final Completer<void> read1Gate = Completer<void>();
      final FeedbackDraft draft1 = FeedbackDraft(
        id: 'draft-1',
        createdAt: _now,
        updatedAt: _now,
        idempotencyKey: IdempotencyKey.generate(),
        areaId: 1,
        feedback: 'First draft.',
      );
      final FeedbackDraft draft2 = FeedbackDraft(
        id: 'draft-2',
        createdAt: _now,
        updatedAt: _now,
        idempotencyKey: IdempotencyKey.generate(),
        areaId: 1,
        feedback: 'Must survive.',
      );
      final _GatedReadStore store1 = _GatedReadStore(
        readDraftsStarted: read1Started,
        readDraftsGate: read1Gate,
      )..drafts = <RequestDraft>[draft1, draft2];
      final ProviderContainer container1 = _container(
        store: store1,
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
      );
      await container1.read(submissionsProvider.future);
      // Trigger initial draft load without awaiting completion.
      container1.listen(requestsProvider, (_, _) {});
      await read1Started.future;

      final Future<SubmitOutcome> recording = container1
          .read(requestsProvider.notifier)
          .submit(draft1, now: _now);
      await pumpEventQueue();
      read1Gate.complete();

      expect(await recording, isA<SubmitRecorded>());
      expect(store1.drafts.map((RequestDraft d) => d.id).toList(), <String>[
        'draft-2',
      ]);

      // Finding 5 (unknown / freeze): freezing a draft while drafts are still
      // loading must wait for readDrafts() so other drafts survive on disk.
      final Completer<void> read2Started = Completer<void>();
      final Completer<void> read2Gate = Completer<void>();
      final _GatedReadStore store2 = _GatedReadStore(
        readDraftsStarted: read2Started,
        readDraftsGate: read2Gate,
      )..drafts = <RequestDraft>[draft1, draft2];
      final ProviderContainer container2 = _container(
        store: store2,
        gateway: ScriptedRequestGateway(
          const SubmissionOutcomeUnknown('transport'),
        ),
        attachments: FakeAttachmentStore(),
      );
      await container2.read(submissionsProvider.future);
      container2.listen(requestsProvider, (_, _) {});
      await read2Started.future;

      final Future<SubmitOutcome> freezing = container2
          .read(requestsProvider.notifier)
          .submit(draft1, now: _now);
      await pumpEventQueue();
      read2Gate.complete();

      expect(await freezing, isA<SubmitGatewaySaid>());
      expect(store2.drafts.map((RequestDraft d) => d.id).toSet(), <String>{
        'draft-1',
        'draft-2',
      });
      expect(
        store2.drafts
            .firstWhere((RequestDraft d) => d.id == 'draft-1')
            .isFrozen,
        isTrue,
      );
    });

    test('submit started while wipe awaits store cleanup is discarded and never writes into post-wipe store', () async {
      // Round-8 Finding 6: wipe() runs abandonAll() before awaiting
      // wipeEverything(); a submit() starting during that await must NEVER
      // persist a status link or frozen draft into the Gen-1 store.
      final Completer<void> wipeStarted = Completer<void>();
      final Completer<void> wipeGate = Completer<void>();
      final Completer<void> gatewayStarted = Completer<void>();
      final Completer<void> gatewayGate = Completer<void>();
      final _GatedWipeStore beforeStore = _GatedWipeStore(
        wipeStarted: wipeStarted,
        wipeGate: wipeGate,
      );
      final FlakyRequestStore afterStore = FlakyRequestStore();
      final _GatedSubmitGateway gateway = _GatedSubmitGateway(
        _accepted,
        started: gatewayStarted,
        submitGate: gatewayGate,
      );
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          requestStoreProvider.overrideWith(
            (Ref ref) => ref.watch(requestsDataGenerationProvider) == 0
                ? beforeStore
                : afterStore,
          ),
          requestGatewayProvider.overrideWithValue(gateway),
          attachmentStoreProvider.overrideWithValue(FakeAttachmentStore()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(requestsProvider.future);
      await container.read(submissionsProvider.future);
      final FeedbackDraft draft = container
          .read(requestsProvider.notifier)
          .createFeedback(now: _now)
          .copyWith(areaId: 1, feedback: 'Submitted during wipe.');
      await container.read(requestsProvider.notifier).save(draft, now: _now);

      final Future<bool> wiping = container
          .read(requestsLocalDataWiperProvider)
          .wipe();
      await wipeStarted.future;

      // Start submit AFTER wipe's initial abandonAll() while wipeEverything()
      // is still running.
      final Future<SubmitOutcome> submitting = container
          .read(requestsProvider.notifier)
          .submit(draft, now: _now);
      await pumpEventQueue();

      // Finish wipe first (advancing generation 0 -> 1 and invalidating providers),
      // then let any in-flight gateway call resolve.
      wipeGate.complete();
      expect(await wiping, isTrue);
      if (!gatewayGate.isCompleted) gatewayGate.complete();

      expect(await submitting, isA<SubmitDiscarded>());
      expect(afterStore.cases, isEmpty);
      expect(afterStore.drafts, isEmpty);
    });

    test('forgetting a case invalidates an in-flight status refresh and tolerates disposal', () async {
      // Round-8 Finding 7: forget(id) while refresh(id) is in flight must
      // prevent the returning response from repopulating caseStatusProvider.
      final Completer<void> fetchStarted = Completer<void>();
      final Completer<void> fetchGate = Completer<void>();
      final _GatedStatusGateway statusGateway = _GatedStatusGateway(
        StatusLoaded(_loadedStatus()),
        started: fetchStarted,
        gate: fetchGate,
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: statusGateway,
      );
      await container.read(submissionsProvider.future);
      final SubmittedCase item = SubmittedCase(
        id: 'case-forgotten',
        kind: RequestKind.financeApplication,
        submittedAt: _now,
        statusUrl: kFakeStatusUrl,
        receiptPdfUrl: kFakeReceiptUrl,
      );
      final CaseStatusController controller = container.read(
        caseStatusProvider.notifier,
      );

      final Future<StatusResult> refreshing = controller.refresh(
        item,
        now: _now,
      );
      await fetchStarted.future;

      controller.forget(item.id);
      fetchGate.complete();
      await refreshing;

      expect(container.read(caseStatusProvider), isEmpty);
      expect(controller.stateFor(item.id).hasStatus, isFalse);

      // Disposal must not cause forget() to throw UnmountedRefException.
      container.dispose();
      expect(() => controller.forget(item.id), returnsNormally);
    });

    test('refreshAll skips cases forgotten while waiting in the queue', () async {
      // Round-9 Finding 7: with >= 4 cases and maxConcurrentRefreshes == 3,
      // the 4th case waits in the queue. Forgetting it before a worker pops
      // it must skip fetching its deleted statusUrl and never repopulate state.
      final Completer<void> firstBatchStarted = Completer<void>();
      final Completer<void> batchGate = Completer<void>();
      final _GatedStatusGateway statusGateway = _GatedStatusGateway(
        StatusLoaded(_loadedStatus()),
        started: firstBatchStarted,
        gate: batchGate,
      );
      final ProviderContainer container = _container(
        store: FlakyRequestStore(),
        gateway: ScriptedRequestGateway(_accepted),
        attachments: FakeAttachmentStore(),
        status: statusGateway,
      );
      await container.read(submissionsProvider.future);
      final List<SubmittedCase> cases = <SubmittedCase>[
        for (int i = 1; i <= 4; i++)
          SubmittedCase(
            id: 'case-$i',
            kind: RequestKind.financeApplication,
            submittedAt: _now,
            statusUrl: '$kFakeStatusUrl-$i',
            receiptPdfUrl: kFakeReceiptUrl,
          ),
      ];
      final CaseStatusController controller = container.read(
        caseStatusProvider.notifier,
      );

      final Future<void> refreshingAll = controller.refreshAll(
        cases,
        now: _now,
      );
      await firstBatchStarted.future;
      await pumpEventQueue();

      // case-4 is still queued behind the 3 active workers.
      controller.forget('case-4');
      batchGate.complete();
      await refreshingAll;

      expect(statusGateway.urls, isNot(contains('$kFakeStatusUrl-4')));
      expect(container.read(caseStatusProvider).containsKey('case-4'), isFalse);
      expect(controller.stateFor('case-4').hasStatus, isFalse);
    });
  });
}

/// A parsed application status, built from the documented example body.
CaseStatus _loadedStatus() => CaseStatus.fromJson(applicationStatusBody())!;

/// A gateway that reports when a call starts and ends, for concurrency tests.
class _CountingStatusGateway extends ScriptedStatusGateway {
  _CountingStatusGateway({required this.onStart, required this.onEnd})
    : super(const StatusUnavailable('n/a'));

  final void Function() onStart;
  final void Function() onEnd;

  @override
  Future<StatusResult> fetch(String statusUrl) async {
    calls++;
    onStart();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    onEnd();
    return const StatusUnavailable('n/a');
  }
}

class _GatedDraftWriteStore extends FlakyRequestStore {
  _GatedDraftWriteStore({
    required this.gateOnWriteIndex,
    required this.writeStarted,
    required this.writeGate,
  });

  final int gateOnWriteIndex;
  final Completer<void> writeStarted;
  final Completer<void> writeGate;
  int _draftWrites = 0;

  @override
  Future<void> writeDrafts(List<RequestDraft> drafts) async {
    _draftWrites++;
    if (_draftWrites == gateOnWriteIndex) {
      if (!writeStarted.isCompleted) writeStarted.complete();
      await writeGate.future;
    }
    await super.writeDrafts(drafts);
  }
}

class _GatedReadStore extends FlakyRequestStore {
  _GatedReadStore({
    this.readCasesStarted,
    this.readCasesGate,
    this.readDraftsStarted,
    this.readDraftsGate,
  });

  final Completer<void>? readCasesStarted;
  final Completer<void>? readCasesGate;
  final Completer<void>? readDraftsStarted;
  final Completer<void>? readDraftsGate;

  @override
  Future<List<SubmittedCase>> readCases() async {
    if (readCasesStarted != null && !readCasesStarted!.isCompleted) {
      readCasesStarted!.complete();
    }
    if (readCasesGate != null) {
      await readCasesGate!.future;
    }
    return super.readCases();
  }

  @override
  Future<List<RequestDraft>> readDrafts() async {
    if (readDraftsStarted != null && !readDraftsStarted!.isCompleted) {
      readDraftsStarted!.complete();
    }
    if (readDraftsGate != null) {
      await readDraftsGate!.future;
    }
    return super.readDrafts();
  }
}

class _GatedAttachmentStore extends FakeAttachmentStore {
  _GatedAttachmentStore({
    required this.deleteAllStarted,
    required this.deleteAllGate,
  });

  final Completer<void> deleteAllStarted;
  final Completer<void> deleteAllGate;

  @override
  Future<void> deleteAll(Iterable<RequestAttachment> attachments) async {
    if (!deleteAllStarted.isCompleted) deleteAllStarted.complete();
    await deleteAllGate.future;
    await super.deleteAll(attachments);
  }
}

class _GatedWipeStore extends FlakyRequestStore {
  _GatedWipeStore({required this.wipeStarted, required this.wipeGate});

  final Completer<void> wipeStarted;
  final Completer<void> wipeGate;

  @override
  Future<bool> wipeEverything() async {
    if (!wipeStarted.isCompleted) wipeStarted.complete();
    await wipeGate.future;
    return super.wipeEverything();
  }
}

class _GatedSubmitGateway extends ScriptedRequestGateway {
  _GatedSubmitGateway(
    super.result, {
    required this.started,
    required this.submitGate,
  });

  final Completer<void> started;
  final Completer<void> submitGate;

  @override
  Future<SubmissionResult> submitFeedback(
    FeedbackDraft draft, {
    SubmissionCancelToken? cancel,
  }) async {
    if (!started.isCompleted) started.complete();
    await submitGate.future;
    return super.submitFeedback(draft, cancel: cancel);
  }
}

class _GatedStatusGateway extends ScriptedStatusGateway {
  _GatedStatusGateway(
    super.result, {
    required this.started,
    required this.gate,
  });

  final Completer<void> started;
  final Completer<void> gate;

  @override
  Future<StatusResult> fetch(String statusUrl) async {
    if (!started.isCompleted) started.complete();
    await gate.future;
    return super.fetch(statusUrl);
  }
}
