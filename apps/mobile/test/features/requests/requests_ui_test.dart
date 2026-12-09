// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// What the feedback form, the lists and the detail view put on screen.
library;

import 'dart:async';

import 'package:campus_koethen/core/links/safe_link_launcher.dart';
import 'package:campus_koethen/core/locale/locale_mode.dart';
import 'package:campus_koethen/core/theme/app_colors.dart';
import 'package:campus_koethen/core/theme/app_icons.dart';
import 'package:campus_koethen/features/requests/application/requests_controller.dart';
import 'package:campus_koethen/features/requests/application/requests_providers.dart';
import 'package:campus_koethen/features/requests/domain/application_files.dart';
import 'package:campus_koethen/features/requests/domain/case_status.dart';
import 'package:campus_koethen/features/requests/domain/feedback_area.dart';
import 'package:campus_koethen/features/requests/domain/gremio_origin.dart';
import 'package:campus_koethen/features/requests/domain/request_drafts.dart';
import 'package:campus_koethen/features/requests/domain/request_gateway.dart';
import 'package:campus_koethen/features/requests/domain/request_validation.dart';
import 'package:campus_koethen/features/requests/domain/status_gateway.dart';
import 'package:campus_koethen/features/requests/domain/submitted_case.dart';
import 'package:campus_koethen/features/requests/presentation/feedback_form_screen.dart';
import 'package:campus_koethen/features/requests/presentation/requests_screen.dart';
import 'package:campus_koethen/features/requests/presentation/submission_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_gremio.dart';
import '../../support/pump_app.dart';
import '../../support/layout_audit.dart';

final DateTime _now = DateTime(2026, 8, 6, 12);

const List<FeedbackArea> _areas = <FeedbackArea>[
  FeedbackArea(id: 1, name: 'Bibliothek'),
  FeedbackArea(id: 2, name: 'Mensa'),
];

class _RecordingLinkLauncher implements SafeLinkLauncher {
  _RecordingLinkLauncher({this.result = LinkLaunchResult.opened});

  final LinkLaunchResult result;
  final List<String> opened = <String>[];

  @override
  Future<LinkLaunchResult> open(String? rawUrl) async {
    if (rawUrl != null) opened.add(rawUrl);
    return result;
  }
}

List<Override> _overrides({
  FlakyRequestStore? store,
  ScriptedRequestGateway? gateway,
  ScriptedStatusGateway? status,
  FakeAttachmentStore? attachments,
  AsyncValue<List<FeedbackArea>>? areas,
  SafeLinkLauncher? linkLauncher,
  String? baseUrl = kFakeBaseUrl,
}) => <Override>[
  requestStoreProvider.overrideWithValue(store ?? FlakyRequestStore()),
  requestGatewayProvider.overrideWithValue(
    gateway ?? ScriptedRequestGateway(const SubmissionNotConnected()),
  ),
  statusGatewayProvider.overrideWithValue(
    status ?? ScriptedStatusGateway(const StatusUnavailable('n/a')),
  ),
  attachmentStoreProvider.overrideWithValue(
    attachments ?? FakeAttachmentStore(),
  ),
  requestsEndpointConfiguredProvider.overrideWithValue(true),
  requestsOriginProvider.overrideWithValue(GremioOrigin.parse(baseUrl)),
  if (linkLauncher != null)
    linkLauncherProvider.overrideWithValue(linkLauncher),
  feedbackAreasProvider.overrideWith(
    (Ref ref) async => switch (areas) {
      AsyncData<List<FeedbackArea>>(:final List<FeedbackArea> value) => value,
      AsyncError<List<FeedbackArea>>(:final Object error) => throw error,
      _ => _areas,
    },
  ),
];

/// A surface tall enough for the whole form to be laid out at once.
///
/// The form is a lazy list. On the default 800×600 surface a frozen banner or
/// a list of rejections pushes the send button below what is built at all, so
/// a test about what happens *after* sending says how much room it needs —
/// and gives it back, instead of leaving it to whichever test runs next.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The order in which labels appear down the **form**.
///
/// Scoped to the scrolling body on purpose: the screen's masthead names the
/// form itself, and one of the fields happens to carry the same word. Matching
/// anywhere on the screen would compare a heading with a field label.
List<String> _labelOrder(WidgetTester tester, List<String> candidates) {
  final List<(double, String)> found = <(double, String)>[];
  for (final String label in candidates) {
    final Finder finder = find.descendant(
      of: find.byType(ListView),
      matching: find.text(label),
    );
    if (finder.evaluate().isEmpty) continue;
    found.add((tester.getTopLeft(finder.first).dy, label));
  }
  found.sort(((double, String) a, (double, String) b) => a.$1.compareTo(b.$1));
  return found.map(((double, String) e) => e.$2).toList(growable: false);
}

void main() {
  group('the feedback form', () {
    testWidgets('asks for area, optional name and text, in that order', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const FeedbackFormScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      expect(
        _labelOrder(tester, <String>[
          'Bereich',
          'Dein Name (optional)',
          'Dein Feedback',
        ]),
        <String>['Bereich', 'Dein Name (optional)', 'Dein Feedback'],
      );
      expect(
        find.textContaining('erscheint dein Feedback als'),
        findsOneWidget,
      );
      expect(find.text('Bis zu 10.000 Zeichen.'), findsOneWidget);
      expectFieldsSpaced(tester);
    });

    testWidgets('caps the name at 200 and the text at 10000', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const FeedbackFormScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      final List<TextField> fields = tester
          .widgetList<TextField>(find.byType(TextField))
          .toList();
      expect(fields.first.maxLength, 200);
      expect(fields.last.maxLength, 10000);
      expect(fields.last.minLines, 7);
    });

    testWidgets('offers a retry when the areas cannot be loaded', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const FeedbackFormScreen(),
        overrides: _overrides(
          areas: AsyncError<List<FeedbackArea>>(
            Exception('offline'),
            StackTrace.empty,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Die Bereiche konnten nicht geladen werden.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'an unclear outcome freezes the form, not just the stored draft',
      (WidgetTester tester) async {
        // REQ-1. The controller froze the draft correctly; the screen kept its
        // own un-frozen copy. So the fields stayed editable while `save()`
        // silently refused every keystroke, and pressing send again replayed
        // the LOCAL copy — skipping the fingerprint and 30-day checks and
        // landing in the 409 conflict the freeze exists to prevent.
        final ScriptedRequestGateway gateway = ScriptedRequestGateway(
          const SubmissionOutcomeUnknown('transport'),
        );
        await pumpScreen(
          tester,
          const FeedbackFormScreen(),
          overrides: _overrides(gateway: gateway),
        );
        await tester.pumpAndSettle();

        // A complete draft, or validation stops before the gateway is asked.
        await tester.tap(find.byType(DropdownButtonFormField<int>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bibliothek').last);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'Mein Hinweis');
        await tester.pumpAndSettle();

        final Finder send = find.widgetWithText(
          FilledButton,
          'Feedback absenden',
        );
        await tester.ensureVisible(send);
        await tester.pumpAndSettle();
        await tester.tap(send);
        await tester.pumpAndSettle();

        expect(gateway.keysUsed, hasLength(1));

        // The frozen banner is on screen…
        expect(find.text('Ausgang unklar'), findsOneWidget);
        // …and the fields it describes really are disabled.
        final Iterable<TextField> fields = tester.widgetList<TextField>(
          find.byType(TextField),
        );
        expect(fields.every((TextField f) => f.enabled == false), isTrue);
      },
    );

    testWidgets('an expired key offers a deliberate way on (E-05)', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      // A frozen feedback whose idempotency key outlived the server's 30 days
      // used to be a dead end: every field locked, no way to send it.
      final FeedbackDraft base = FeedbackDraft(
        id: 'draft-old',
        createdAt: _now,
        updatedAt: _now,
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
        areaId: 1,
        feedback: 'Mein Hinweis',
      );
      final FlakyRequestStore store = FlakyRequestStore()
        ..drafts = <RequestDraft>[
          base.copyWith(
            pending: PendingSubmission(
              firstAttemptAt: DateTime.now().subtract(const Duration(days: 40)),
              fingerprint: base.payloadFingerprint,
            ),
          ),
        ];
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(
        const SubmissionRateLimited(),
      );
      await pumpScreen(
        tester,
        const FeedbackFormScreen(draftId: 'draft-old'),
        overrides: _overrides(store: store, gateway: gateway),
      );
      await tester.pumpAndSettle();

      final Finder send = find.text('Feedback absenden');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(gateway.keysUsed, isEmpty, reason: 'nothing goes out on its own');
      // A headline that names what happened, the explanation beneath it.
      expect(
        find.text('Schutz vor Doppeleinreichung abgelaufen'),
        findsOneWidget,
      );
      expect(find.textContaining('mehr als 30 Tage zurück'), findsOneWidget);

      final Finder sendAnyway = find.widgetWithText(
        TextButton,
        'Trotzdem als neuen Vorgang senden',
      );
      expect(sendAnyway, findsOneWidget);
      await tester.ensureVisible(sendAnyway);
      await tester.tap(sendAnyway);
      await tester.pumpAndSettle();
      // A decision, not a side effect: it asks first.
      expect(find.text('Als neuen Vorgang senden?'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Trotzdem als neuen Vorgang senden'),
      );
      await tester.pumpAndSettle();

      expect(store.drafts.single.isFrozen, isFalse);
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .every((TextField field) => field.enabled != false),
        isTrue,
      );
    });

    testWidgets('a clear refusal of a frozen draft offers a way out', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      // The replay was refused outright (here: 404, the area is gone). The
      // banner says "choose another one" — impossible while every field stays
      // frozen, and deleting the draft was the only exit.
      final FeedbackDraft base = FeedbackDraft(
        id: 'draft-frozen',
        createdAt: _now,
        updatedAt: _now,
        idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
        areaId: 1,
        feedback: 'Mein Hinweis',
      );
      final FlakyRequestStore store = FlakyRequestStore()
        ..drafts = <RequestDraft>[
          base.copyWith(
            pending: PendingSubmission(
              firstAttemptAt: DateTime.now(),
              fingerprint: base.payloadFingerprint,
            ),
          ),
        ];
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(
        const SubmissionTargetGone(),
      );
      await pumpScreen(
        tester,
        const FeedbackFormScreen(draftId: 'draft-frozen'),
        overrides: _overrides(store: store, gateway: gateway),
      );
      await tester.pumpAndSettle();

      final Finder send = find.text('Feedback absenden');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(gateway.keysUsed, hasLength(1));
      expect(store.drafts.single.isFrozen, isTrue, reason: 'never on its own');

      final Finder release = find.widgetWithText(
        TextButton,
        'Trotzdem als neuen Vorgang senden',
      );
      expect(release, findsOneWidget);
      await tester.ensureVisible(release);
      await tester.tap(release);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Trotzdem als neuen Vorgang senden'),
      );
      await tester.pumpAndSettle();

      expect(store.drafts.single.isFrozen, isFalse);
      expect(
        store.drafts.single.idempotencyKey,
        isNot(base.idempotencyKey),
        reason: 'a new case, a new key',
      );
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .every((TextField field) => field.enabled != false),
        isTrue,
      );
    });

    testWidgets('says so when a change cannot be saved', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..failDraftWrites = true;
      await pumpScreen(
        tester,
        const FeedbackFormScreen(),
        overrides: _overrides(store: store),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'Mein Hinweis');
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Die Änderung konnte auf diesem Gerät nicht gespeichert werden.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a rejected submission keeps the text', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      await pumpScreen(
        tester,
        const FeedbackFormScreen(),
        overrides: _overrides(
          gateway: ScriptedRequestGateway(
            const SubmissionOutcomeUnknown('transport'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'Mein Hinweis');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feedback absenden'));
      await tester.pumpAndSettle();

      expect(find.text('Mein Hinweis'), findsOneWidget);
    });

    testWidgets('external rejection text never bypasses localization', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      await pumpScreen(
        tester,
        const FeedbackFormScreen(),
        locale: AppLocales.english,
        overrides: _overrides(
          gateway: ScriptedRequestGateway(
            const SubmissionRejected(
              message: 'Bitte Feedback prüfen.',
              fieldErrors: <RequestField, String>{
                RequestField.feedback: 'Ungültige Eingabe.',
              },
              generalIssues: <String>['Unbekanntes Feld.'],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bibliothek').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'My feedback');
      await tester.tap(find.text('Send feedback'));
      await tester.pumpAndSettle();

      expect(find.text('The information was not accepted.'), findsOneWidget);
      expect(
        find.text('Please check your information and try again.'),
        findsOneWidget,
      );
      expect(find.text('Please check this entry.'), findsOneWidget);
      expect(find.textContaining('Bitte'), findsNothing);
      expect(find.textContaining('Ungültige'), findsNothing);
      expect(find.textContaining('Unbekanntes'), findsNothing);
    });
  });

  group('a submission in flight (E-01, VE-N02)', () {
    testWidgets('locks the feedback form while sending', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final FlakyRequestStore store = FlakyRequestStore()
        ..drafts = <RequestDraft>[
          FeedbackDraft(
            id: 'draft-fb',
            createdAt: _now,
            updatedAt: _now,
            idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
            areaId: 1,
            feedback: 'Mein Hinweis',
          ),
        ];
      final ScriptedRequestGateway gateway = ScriptedRequestGateway(
        const SubmissionRateLimited(),
      )..gate = Completer<void>();
      await pumpScreen(
        tester,
        const FeedbackFormScreen(draftId: 'draft-fb'),
        overrides: _overrides(store: store, gateway: gateway),
      );
      await tester.pumpAndSettle();

      final Finder send = find.text('Feedback absenden');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pump();
      await tester.pump();

      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .every((TextField field) => field.enabled == false),
        isTrue,
      );

      // A plain rejection unlocks it again — and the spinner is gone.
      gateway.gate!.complete();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .every((TextField field) => field.enabled != false),
        isTrue,
      );
      expect(find.text('Wird übermittelt …'), findsNothing);
    });

    testWidgets('the list marks a running submission and keeps it', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..drafts = <RequestDraft>[
          FeedbackDraft(
            id: 'draft-fb',
            createdAt: _now,
            updatedAt: _now,
            idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
            areaId: 1,
            feedback: 'Mein Hinweis',
          ),
        ];
      final ProviderContainer container = await pumpScreen(
        tester,
        const RequestsScreen(),
        overrides: _overrides(store: store),
      );
      await tester.pumpAndSettle();

      // The form was left while its request kept running.
      container.read(requestsInFlightProvider.notifier).start('draft-fb');
      await tester.pumpAndSettle();

      expect(find.text('Wird übermittelt …'), findsOneWidget);
      final IconButton delete = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, AppIcons.delete_outline),
      );
      expect(delete.onPressed, isNull);
    });
  });

  // New finance applications are filed in the browser (AGENTS.md §2). A draft
  // an earlier version stored is still on the device — with the copy of a
  // student card beside it — and the list is the only place to get rid of it.
  group('an application draft of an earlier version', () {
    (FlakyRequestStore, FakeAttachmentStore) stored() {
      final FakeAttachmentStore attachments = FakeAttachmentStore();
      final FlakyRequestStore store = FlakyRequestStore()
        ..drafts = <RequestDraft>[
          FinanceApplicationDraft(
            id: 'draft-app',
            createdAt: _now,
            updatedAt: _now,
            idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
            locationId: 1,
            title: 'Grillabend',
            applicant: 'Testperson',
            files: <ApplicationFileSlot, RequestAttachment>{
              ApplicationFileSlot.financeRequest: attachments.seed(
                'antrag.pdf',
                <int>[1, 2, 3],
              ),
              ApplicationFileSlot.studentCard: attachments.seed(
                'ausweis.pdf',
                <int>[4, 5, 6],
              ),
            },
          ),
        ];
      return (store, attachments);
    }

    testWidgets('is listed under its subject, without a form to open', (
      WidgetTester tester,
    ) async {
      final (store, attachments) = stored();
      await pumpScreen(
        tester,
        const RequestsScreen(),
        overrides: _overrides(store: store, attachments: attachments),
      );
      await tester.pumpAndSettle();

      expect(find.text('Grillabend'), findsOneWidget);
      final ListTile tile = tester.widget<ListTile>(
        find.widgetWithText(ListTile, 'Grillabend'),
      );
      expect(tile.onTap, isNull, reason: 'there is no form for it any more');
      // Neither the applicant nor a file name is put on the list.
      expect(find.textContaining('Testperson'), findsNothing);
      expect(find.textContaining('ausweis'), findsNothing);
    });

    testWidgets('can be deleted, and its stored files go with it', (
      WidgetTester tester,
    ) async {
      final (store, attachments) = stored();
      await pumpScreen(
        tester,
        const RequestsScreen(),
        overrides: _overrides(store: store, attachments: attachments),
      );
      await tester.pumpAndSettle();
      expect(attachments.entries, hasLength(2));

      await tester.tap(
        find.widgetWithIcon(IconButton, AppIcons.delete_outline),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Entwurf löschen'));
      await tester.pumpAndSettle();

      expect(find.text('Grillabend'), findsNothing);
      expect(store.drafts, isEmpty);
      expect(
        attachments.entries,
        isEmpty,
        reason: 'the copy of the student card must not stay behind',
      );
    });
  });

  group('storage that refuses a write', () {
    testWidgets('deleting a draft says so instead of doing nothing', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..drafts = <RequestDraft>[
          FeedbackDraft(
            id: 'draft-1',
            createdAt: _now,
            updatedAt: _now,
            idempotencyKey: '550e8400-e29b-41d4-a716-446655440000',
            areaId: 1,
            feedback: 'Mein Hinweis',
          ),
        ];
      await pumpScreen(
        tester,
        const RequestsScreen(),
        overrides: _overrides(store: store),
      );
      await tester.pumpAndSettle();
      store.failDraftWrites = true;

      await tester.tap(
        find.widgetWithIcon(IconButton, AppIcons.delete_outline),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Entwurf löschen'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Die Änderung konnte auf diesem Gerät nicht gespeichert werden.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('forgetting a case says so and stays on the case', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[
          SubmittedCase(
            id: 'case-1',
            kind: RequestKind.feedback,
            submittedAt: _now,
            statusUrl: kFakeStatusUrl,
            receiptPdfUrl: kFakeReceiptUrl,
          ),
        ];
      await pumpScreen(
        tester,
        const SubmissionDetailScreen(submissionId: 'case-1'),
        overrides: _overrides(store: store),
      );
      await tester.pumpAndSettle();
      store.failCaseWrites = true;

      final Finder forget = find.text('Vorgang vom Gerät entfernen');
      await tester.ensureVisible(forget.first);
      await tester.tap(forget.first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Entfernen'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Die Änderung konnte auf diesem Gerät nicht gespeichert werden.',
        ),
        findsOneWidget,
      );
      expect(store.cases, hasLength(1));
    });
  });

  group('the main screen', () {
    testWidgets('offers both actions and both lists', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester, const RequestsScreen(), overrides: _overrides());
      await tester.pumpAndSettle();

      expect(find.text('Finanzantragsportal öffnen'), findsOneWidget);
      expect(find.text('Feedback geben'), findsOneWidget);
      expect(find.text('Meine Einreichungen'), findsOneWidget);
      expect(find.text('Entwürfe'), findsOneWidget);
      expect(find.text('Noch nichts eingereicht.'), findsOneWidget);
    });

    testWidgets('opens the portal at the configured REQUESTS_BASE_URL', (
      WidgetTester tester,
    ) async {
      final _RecordingLinkLauncher launcher = _RecordingLinkLauncher();
      await pumpScreen(
        tester,
        const RequestsScreen(),
        overrides: _overrides(linkLauncher: launcher),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Finanzantragsportal öffnen'));
      await tester.pumpAndSettle();

      // Same origin as the API: a DEV build never sends anyone to the
      // production portal, and no host is written into the code.
      expect(launcher.opened, <String>[kFakeBaseUrl]);
    });

    testWidgets('hides the portal action when no portal is configured', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const RequestsScreen(),
        overrides: _overrides(baseUrl: null),
      );
      await tester.pumpAndSettle();

      expect(find.text('Finanzantragsportal öffnen'), findsNothing);
      expect(find.text('Feedback geben'), findsOneWidget);
    });

    testWidgets('uses the requested action icons and theme brand colour', (
      WidgetTester tester,
    ) async {
      for (final (ThemeMode mode, Color expected) in <(ThemeMode, Color)>[
        (ThemeMode.light, AppColors.light.primary),
        (ThemeMode.dark, AppColors.dark.primary),
      ]) {
        await pumpScreen(
          tester,
          const RequestsScreen(),
          themeMode: mode,
          overrides: _overrides(),
        );
        await tester.pumpAndSettle();

        for (final IconData iconData in <IconData>[
          AppIcons.file_euro,
          AppIcons.message_2,
        ]) {
          final Icon icon = tester.widget<Icon>(find.byIcon(iconData));
          expect(icon.color, expected);
        }
      }
    });

    testWidgets('can be pulled to refresh', (WidgetTester tester) async {
      await pumpScreen(tester, const RequestsScreen(), overrides: _overrides());
      await tester.pumpAndSettle();

      expect(find.byType(RefreshIndicator), findsOneWidget);
    });

    testWidgets('lists a submitted case with its number and status', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[
          SubmittedCase(
            id: 'case-1',
            kind: RequestKind.financeApplication,
            submittedAt: _now,
            statusUrl: kFakeStatusUrl,
            receiptPdfUrl: kFakeReceiptUrl,
            number: 'A_0042_2026',
            localTitle: 'Grillabend am FB5',
          ),
        ];

      await pumpScreen(
        tester,
        const RequestsScreen(),
        overrides: _overrides(
          store: store,
          status: ScriptedStatusGateway(
            StatusLoaded(CaseStatus.fromJson(applicationStatusBody())!),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Grillabend am FB5'), findsOneWidget);
      expect(find.textContaining('A_0042_2026'), findsOneWidget);
      expect(find.textContaining('In Bearbeitung'), findsOneWidget);
    });
  });

  group('the detail view', () {
    Future<void> pumpDetail(
      WidgetTester tester, {
      required Map<String, dynamic> body,
      RequestKind kind = RequestKind.financeApplication,
      Locale locale = AppLocales.german,
      SafeLinkLauncher? linkLauncher,
    }) async {
      tester.view.physicalSize = const Size(430, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);

      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[
          SubmittedCase(
            id: 'case-1',
            kind: kind,
            submittedAt: _now,
            statusUrl: kFakeStatusUrl,
            receiptPdfUrl: kFakeReceiptUrl,
            number: 'A_0042_2026',
            localTitle: 'Grillabend am FB5',
          ),
        ];

      await pumpScreen(
        tester,
        const SubmissionDetailScreen(submissionId: 'case-1'),
        locale: locale,
        overrides: _overrides(
          store: store,
          status: ScriptedStatusGateway(
            StatusLoaded(CaseStatus.fromJson(body)!),
          ),
          linkLauncher: linkLauncher,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows every field of an application status', (
      WidgetTester tester,
    ) async {
      await pumpDetail(
        tester,
        body: applicationStatusBody(
          publicNote: 'Bitte reiche noch eine Quittung nach.',
          archived: true,
          resubmittedAt: '2026-08-06T09:00:00.000Z',
          submitMode: 'receipt',
          canUpload: true,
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

      expect(find.text('Grillabend am FB5'), findsOneWidget);
      expect(find.textContaining('A_0042_2026'), findsOneWidget);
      expect(find.text('In Bearbeitung'), findsOneWidget);
      expect(find.text('Abgeschlossen'), findsWidgets);
      expect(find.text('Testperson'), findsOneWidget);
      expect(find.textContaining('Eingereicht:'), findsOneWidget);
      expect(find.textContaining('Zuletzt geändert:'), findsOneWidget);
      expect(find.textContaining('Nachgereicht:'), findsOneWidget);
      expect(find.text('Hinweis des Gremiums'), findsOneWidget);
      expect(
        find.text('Finanzantrag'),
        findsNWidgets(2),
        reason: 'the screen title and the document share the word',
      );
      expect(find.text('Eingangsbestätigung (PDF)'), findsOneWidget);
      expect(find.text('Quittung kann eingereicht werden'), findsOneWidget);
      // The boundary is stated rather than faked.
      expect(find.textContaining('Weboberfläche'), findsOneWidget);
    });

    testWidgets('shows the full feedback text', (WidgetTester tester) async {
      await pumpDetail(
        tester,
        kind: RequestKind.feedback,
        body: feedbackStatusBody(
          text: 'Ein sehr langer Hinweis, der vollständig sichtbar sein muss.',
          submitterName: 'Max Mustermann',
        ),
      );

      expect(find.text('Bibliothek'), findsOneWidget);
      expect(find.text('Max Mustermann'), findsOneWidget);
      expect(
        find.text(
          'Ein sehr langer Hinweis, der vollständig sichtbar sein muss.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('offers the browser link for applications and feedback', (
      WidgetTester tester,
    ) async {
      await pumpDetail(tester, body: applicationStatusBody());
      expect(find.text('Zum Antrag'), findsOneWidget);

      await pumpDetail(
        tester,
        kind: RequestKind.feedback,
        body: feedbackStatusBody(),
      );
      expect(find.text('Zum Antrag'), findsOneWidget);
    });

    testWidgets('opens the canonical case link through the safe launcher', (
      WidgetTester tester,
    ) async {
      final _RecordingLinkLauncher launcher = _RecordingLinkLauncher();
      await pumpDetail(
        tester,
        body: applicationStatusBody(),
        linkLauncher: launcher,
      );

      await tester.tap(find.text('Zum Antrag'));
      await tester.pumpAndSettle();

      expect(launcher.opened, <String>[kFakeStatusUrl]);
    });

    testWidgets('never hands a foreign case link to the browser', (
      WidgetTester tester,
    ) async {
      final _RecordingLinkLauncher launcher = _RecordingLinkLauncher();
      final Map<String, dynamic> body = applicationStatusBody()
        ..['statusUrl'] = 'https://attacker.example/status/testtoken';
      await pumpDetail(tester, body: body, linkLauncher: launcher);

      await tester.tap(find.text('Zum Antrag'));
      await tester.pumpAndSettle();

      expect(launcher.opened, isEmpty);
      expect(
        find.textContaining('passt nicht zu dieser Empfangsstelle'),
        findsOneWidget,
      );
    });

    testWidgets('reports when the browser cannot open the case link', (
      WidgetTester tester,
    ) async {
      final _RecordingLinkLauncher launcher = _RecordingLinkLauncher(
        result: LinkLaunchResult.failed,
      );
      await pumpDetail(
        tester,
        body: applicationStatusBody(),
        linkLauncher: launcher,
      );

      await tester.tap(find.text('Zum Antrag'));
      await tester.pumpAndSettle();

      expect(
        find.text('Der Vorgang konnte nicht im Browser geöffnet werden.'),
        findsOneWidget,
      );
    });

    testWidgets('never shows the student card or the secret link', (
      WidgetTester tester,
    ) async {
      await pumpDetail(tester, body: applicationStatusBody());

      expect(find.textContaining('Studierendenausweis'), findsNothing);
      expect(find.textContaining('testtoken'), findsNothing);
      expect(find.textContaining(kFakeStatusUrl), findsNothing);
      // It says the link exists and stays put, without printing it.
      expect(find.textContaining('einzige Zugang'), findsOneWidget);
    });

    testWidgets('says "Status nicht angegeben" for a null column name', (
      WidgetTester tester,
    ) async {
      await pumpDetail(tester, body: applicationStatusBody(name: null));

      expect(find.text('Status nicht angegeben'), findsOneWidget);
    });

    testWidgets('states plainly when no resubmission is offered', (
      WidgetTester tester,
    ) async {
      await pumpDetail(tester, body: applicationStatusBody());

      expect(
        find.text('Zurzeit ist keine Nachreichung vorgesehen.'),
        findsOneWidget,
      );
    });

    testWidgets('renders in English too', (WidgetTester tester) async {
      await pumpDetail(
        tester,
        body: applicationStatusBody(),
        locale: AppLocales.english,
      );

      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('Confirmation of receipt (PDF)'), findsOneWidget);
      expect(find.text('Available actions'), findsOneWidget);
      expect(find.text('Open submission'), findsOneWidget);
    });

    testWidgets('survives a small screen with doubled text', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);

      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[
          SubmittedCase(
            id: 'case-1',
            kind: RequestKind.financeApplication,
            submittedAt: _now,
            statusUrl: kFakeStatusUrl,
            receiptPdfUrl: kFakeReceiptUrl,
            localTitle: 'Ein langer Antragsgegenstand für den Umbruchtest',
          ),
        ];

      await pumpScreen(
        tester,
        const SubmissionDetailScreen(submissionId: 'case-1'),
        textScaler: const TextScaler.linear(2),
        overrides: _overrides(
          store: store,
          status: ScriptedStatusGateway(
            StatusLoaded(CaseStatus.fromJson(applicationStatusBody())!),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('detail layout matrix keeps refresh and status reachable', (
      WidgetTester tester,
    ) async {
      for (final (Size size, TextScaler scaler) in <(Size, TextScaler)>[
        (const Size(320, 900), TextScaler.noScaling),
        (const Size(360, 900), const TextScaler.linear(1.3)),
        (const Size(800, 360), TextScaler.noScaling),
        (const Size(320, 1400), const TextScaler.linear(2)),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final FlakyRequestStore store = FlakyRequestStore()
          ..cases = <SubmittedCase>[
            SubmittedCase(
              id: 'case-1',
              kind: RequestKind.financeApplication,
              submittedAt: _now,
              statusUrl: kFakeStatusUrl,
              receiptPdfUrl: kFakeReceiptUrl,
              localTitle: 'Testantrag',
            ),
          ];

        await pumpScreen(
          tester,
          const SubmissionDetailScreen(submissionId: 'case-1'),
          textScaler: scaler,
          overrides: _overrides(
            store: store,
            status: ScriptedStatusGateway(
              StatusLoaded(CaseStatus.fromJson(applicationStatusBody())!),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Aktualisieren'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$size at $scaler');
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('offers a retry when the status cannot be read', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[
          SubmittedCase(
            id: 'case-1',
            kind: RequestKind.feedback,
            submittedAt: _now,
            statusUrl: kFakeStatusUrl,
            receiptPdfUrl: kFakeReceiptUrl,
          ),
        ];

      await pumpScreen(
        tester,
        const SubmissionDetailScreen(submissionId: 'case-1'),
        overrides: _overrides(
          store: store,
          status: ScriptedStatusGateway(const StatusUnavailable('transport')),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Der Status konnte nicht geladen werden.'),
        findsOneWidget,
      );
      expect(find.text('Erneut laden'), findsOneWidget);
    });

    testWidgets('an unreadable case list is not "nothing submitted"', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()..failCaseReads = true;

      await pumpScreen(
        tester,
        const SubmissionDetailScreen(submissionId: 'case-1'),
        overrides: _overrides(store: store),
      );
      await tester.pumpAndSettle();

      expect(find.text('Noch nichts eingereicht.'), findsNothing);
      expect(
        find.text('Vorgänge konnten nicht geladen werden'),
        findsOneWidget,
      );

      store.failCaseReads = false;
      store.cases = <SubmittedCase>[
        SubmittedCase(
          id: 'case-1',
          kind: RequestKind.feedback,
          submittedAt: _now,
          statusUrl: kFakeStatusUrl,
          receiptPdfUrl: kFakeReceiptUrl,
        ),
      ];
      await tester.tap(find.text('Erneut laden'));
      await tester.pumpAndSettle();
      expect(find.text('Vorgänge konnten nicht geladen werden'), findsNothing);
    });

    testWidgets('a 404 does not remove the local record', (
      WidgetTester tester,
    ) async {
      final FlakyRequestStore store = FlakyRequestStore()
        ..cases = <SubmittedCase>[
          SubmittedCase(
            id: 'case-1',
            kind: RequestKind.feedback,
            submittedAt: _now,
            statusUrl: kFakeStatusUrl,
            receiptPdfUrl: kFakeReceiptUrl,
          ),
        ];

      await pumpScreen(
        tester,
        const SubmissionDetailScreen(submissionId: 'case-1'),
        overrides: _overrides(
          store: store,
          status: ScriptedStatusGateway(const StatusNotFound()),
        ),
      );
      await tester.pumpAndSettle();

      expect(store.cases, hasLength(1));
      expect(
        find.textContaining('bleibt auf dem Gerät erhalten'),
        findsOneWidget,
      );
    });
  });
}
