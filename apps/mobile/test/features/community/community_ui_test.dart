// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/theme/app_icons.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/features/community/application/community_controllers.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/data/group_picture.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_account_controller.dart';
import 'package:campus_koethen/features/community/presentation/community_directory_view.dart';
import 'package:campus_koethen/features/community/presentation/community_group_form_screen.dart';
import 'package:campus_koethen/features/community/presentation/community_screen.dart';
import 'package:campus_koethen/features/community/presentation/community_widgets.dart';
import 'package:campus_koethen/features/community/presentation/my_chats_view.dart';
import 'package:campus_koethen/features/community/presentation/talk_chat_screen.dart';
import 'package:campus_koethen/features/requests/application/requests_providers.dart';
import 'package:campus_koethen/features/requests/data/attachment_picker.dart';
import 'package:campus_koethen/features/requests/domain/feedback_area.dart';
import 'package:campus_koethen/features/requests/domain/gremio_origin.dart';
import 'package:campus_koethen/features/requests/presentation/feedback_form_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_gremio.dart';
import '../../support/fake_http_adapter.dart';
import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';
import '../../support/pump_app.dart';

// Synthetic demo groups only, modelled on the Talk documentation examples.

const String _published = 'Demo-Regeln aus Strapi';
const String _publishedBody = 'Demo-Text der veröffentlichten Fassung.';

FakeHttpAdapter _campusApi({
  bool publishedGuidelines = false,
  bool categoriesMissing = false,
}) => FakeHttpAdapter((RequestOptions o) {
  if (categoriesMissing && o.path == '/community/categories') {
    return const FakeHttpResponse(null, statusCode: 404);
  }
  return switch (o.path) {
    '/locations' => FakeHttpResponse(
      envelope(<Object?>[
        <String, dynamic>{'slug': 'koethen', 'name': 'Köthen'},
        <String, dynamic>{'slug': 'bernburg', 'name': 'Bernburg'},
      ]),
    ),
    '/community/categories' => FakeHttpResponse(
      envelope(<Object?>[
        <String, dynamic>{'slug': 'freizeit', 'name': 'Freizeit'},
        <String, dynamic>{'slug': 'lerngruppe', 'name': 'Lerngruppe'},
      ]),
    ),
    '/community/group-flags' => FakeHttpResponse(
      envelope(<String, dynamic>{
        'recommended': <Object?>[
          <String, dynamic>{
            'joinUrl': 'https://cloud.hs-anhalt.de/call/demorec1',
            'sortOrder': 0,
          },
        ],
        'hidden': <Object?>[],
      }),
    ),
    '/community/guidelines' => FakeHttpResponse(
      envelope(
        publishedGuidelines
            ? <String, dynamic>{
                'title': _published,
                'body': <Object?>[
                  <String, dynamic>{
                    'type': 'paragraph',
                    'children': <Object?>[
                      <String, dynamic>{'type': 'text', 'text': _publishedBody},
                    ],
                  },
                ],
              }
            : null,
      ),
    ),
    _ => FakeHttpResponse(envelope(null)),
  };
});

class _RecordingLauncher implements NextcloudLoginLauncher {
  final List<Uri> opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return false;
  }
}

void main() {
  late FakeTalkApi api;
  late InMemoryNextcloudCredentialStore credentials;
  late _FakePicturePicker picker;

  setUp(() {
    api = FakeTalkApi()
      ..listed = <TalkRoom>[
        demoRoom(
          'demorec1',
          'Demo Schachclub',
          description: 'Demo.\n\nStandort: Köthen\nKategorie: Freizeit',
          participantType: 0,
        ),
        demoRoom(
          'demokoe1',
          'Demo Lerngruppe Köthen',
          description: 'Demo.\n\nStandort: Köthen\nKategorie: Lerngruppe',
          participantType: 0,
        ),
      ]
      ..own = <TalkRoom>[
        demoRoom(
          'demober1',
          'Demo Laufgruppe Bernburg',
          description: 'Demo.\n\nStandort: Bernburg\nKategorie: Freizeit',
        ),
      ];
    credentials = InMemoryNextcloudCredentialStore()
      ..value = demoTalkCredential;
    picker = _FakePicturePicker();
  });

  List<Override> overrides({
    bool publishedGuidelines = false,
    bool categoriesMissing = false,
  }) => <Override>[
    talkCredentialStoreProvider.overrideWithValue(credentials),
    talkLocalStoreProvider.overrideWithValue(InMemoryTalkLocalStore()),
    talkApiProvider.overrideWithValue(api),
    groupPicturePickerProvider.overrideWithValue(picker),
    apiClientProvider.overrideWithValue(
      fakeApiClient(
        _campusApi(
          publishedGuidelines: publishedGuidelines,
          categoriesMissing: categoriesMissing,
        ),
      ),
    ),
  ];

  group('directory', () {
    Future<void> pumpDirectory(
      WidgetTester tester, {
      String? preferredSite,
    }) async {
      await pumpScreen(
        tester,
        const Scaffold(body: CommunityDirectoryView()),
        overrides: overrides(),
        keyValueStore: InMemoryKeyValueStore(<String, Object>{
          PreferenceKeys.campusSite: ?preferredSite,
        }),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows recommended groups first, with a labelled badge', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await pumpDirectory(tester);

      expect(find.text('Empfohlen'), findsWidgets);
      expect(
        find.bySemanticsLabel(RegExp('Empfohlen von der Studierendenschaft')),
        findsOneWidget,
      );
      expect(
        find.textContaining(RegExp('zertifiziert|offiziell')),
        findsNothing,
      );
      final double recommended = tester
          .getTopLeft(find.text('Demo Schachclub'))
          .dy;
      final double other = tester
          .getTopLeft(find.text('Demo Lerngruppe Köthen'))
          .dy;
      expect(recommended, lessThan(other));
      semantics.dispose();
    });

    testWidgets('marks groups the user already belongs to', (
      WidgetTester tester,
    ) async {
      await pumpDirectory(tester);
      final Finder tile = find.ancestor(
        of: find.text('Demo Laufgruppe Bernburg'),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: tile, matching: find.text('Bereits Mitglied')),
        findsOneWidget,
      );
      expect(find.text('Bereits Mitglied'), findsOneWidget);
    });

    testWidgets('starts on the preferred location', (
      WidgetTester tester,
    ) async {
      await pumpDirectory(tester, preferredSite: 'bernburg');
      expect(find.text('Demo Laufgruppe Bernburg'), findsOneWidget);
      expect(find.text('Demo Lerngruppe Köthen'), findsNothing);

      // "Alle Standorte" brings the other groups back.
      await tester.tap(find.text('Bernburg').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alle Standorte').last);
      await tester.pumpAndSettle();
      expect(find.text('Demo Lerngruppe Köthen'), findsOneWidget);
    });

    testWidgets('"Nur empfohlene" hides everything else', (
      WidgetTester tester,
    ) async {
      await pumpDirectory(tester);
      await tester.tap(find.text('Nur empfohlene'));
      await tester.pumpAndSettle();
      expect(find.text('Demo Schachclub'), findsOneWidget);
      expect(find.text('Demo Lerngruppe Köthen'), findsNothing);
      expect(find.text('Demo Laufgruppe Bernburg'), findsNothing);
    });
  });

  testWidgets(
    'directory still lists the Talk groups without editorial categories',
    (WidgetTester tester) async {
      // The categories are editorial extras from the Campus API; the groups
      // themselves come from Talk and must not disappear with them.
      await pumpScreen(
        tester,
        const Scaffold(body: CommunityDirectoryView()),
        overrides: overrides(categoriesMissing: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Demo Schachclub'), findsOneWidget);
      expect(find.text('Demo Lerngruppe Köthen'), findsOneWidget);
    },
  );

  group('folders', () {
    testWidgets('creating a folder closes the dialog without an error', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const Scaffold(body: MyChatsView()),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ordner verwalten'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neuer Ordner'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Demo-Ordner');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Demo-Ordner'), findsWidgets);
    });
  });

  group('room actions', () {
    Future<void> openActions(WidgetTester tester) async {
      await pumpScreen(
        tester,
        const Scaffold(body: MyChatsView()),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Aktionen für Demo Laufgruppe Bernburg'));
      await tester.pumpAndSettle();
    }

    testWidgets('moderators change the group picture', (
      WidgetTester tester,
    ) async {
      api
        ..caps = TalkCapabilities(
          features: <String>{...demoTalkCapabilities.features, 'avatar'},
        )
        ..own = <TalkRoom>[
          demoRoom('demober1', 'Demo Laufgruppe Bernburg', participantType: 1),
        ];
      picker.next = Uint8List.fromList(<int>[1, 2, 3]);
      await openActions(tester);
      expect(find.text('Gruppenbild entfernen'), findsNothing);
      await tester.tap(find.text('Gruppenbild ändern'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('setAvatar:demober1'));
      expect(api.avatars['demober1'], <int>[1, 2, 3]);
      expect(find.text('Gruppenbild aktualisiert.'), findsOneWidget);
      // Let the first snackbar go before the next action shows its own.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Aktionen für Demo Laufgruppe Bernburg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gruppenbild entfernen'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('deleteAvatar:demober1'));
      expect(find.text('Gruppenbild entfernt.'), findsOneWidget);
    });

    testWidgets('cancelling the photo picker changes nothing', (
      WidgetTester tester,
    ) async {
      api
        ..caps = TalkCapabilities(
          features: <String>{...demoTalkCapabilities.features, 'avatar'},
        )
        ..own = <TalkRoom>[
          demoRoom('demober1', 'Demo Laufgruppe Bernburg', participantType: 1),
        ];
      await openActions(tester);
      await tester.tap(find.text('Gruppenbild ändern'));
      await tester.pumpAndSettle();
      expect(api.calls, isNot(contains('setAvatar:demober1')));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('members without moderation cannot change the picture', (
      WidgetTester tester,
    ) async {
      api.caps = TalkCapabilities(
        features: <String>{...demoTalkCapabilities.features, 'avatar'},
      );
      await openActions(tester);
      expect(find.text('Gruppenbild ändern'), findsNothing);
    });

    testWidgets('offers no deletion when Talk does not allow it', (
      WidgetTester tester,
    ) async {
      await openActions(tester);
      expect(find.text('Gruppe verlassen'), findsOneWidget);
      expect(find.text('Gruppe löschen'), findsNothing);
    });

    testWidgets('deletes only after an explicit confirmation', (
      WidgetTester tester,
    ) async {
      api.own = <TalkRoom>[
        demoRoom('demober1', 'Demo Laufgruppe Bernburg', canDelete: true),
      ];
      await openActions(tester);
      await tester.tap(find.text('Gruppe löschen'));
      await tester.pumpAndSettle();
      expect(find.text('Demo Laufgruppe Bernburg löschen?'), findsOneWidget);

      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(api.calls, isNot(contains('delete-room:demober1')));

      await tester.tap(find.text('Gruppe löschen'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Endgültig löschen'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('delete-room:demober1'));
      expect(
        find.text('Demo Laufgruppe Bernburg wurde gelöscht.'),
        findsOneWidget,
      );
    });
  });

  group('chat', () {
    testWidgets('offers no call button', (WidgetTester tester) async {
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(AppIcons.phone_outlined), findsNothing);
      expect(find.byTooltip('Anruf oder Video in Talk öffnen'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('create form', () {
    Finder createButton() => find.widgetWithText(FilledButton, 'Erstellen');

    testWidgets('cannot create before the guidelines are confirmed', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const CommunityGroupFormScreen(),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        createButton(),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Regeln für Community-Gruppen'), findsOneWidget);
      expect(tester.widget<FilledButton>(createButton()).onPressed, isNull);

      await tester.tap(
        find.text('Ich habe die Regeln gelesen und halte mich daran.'),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(createButton()).onPressed, isNotNull);
      expect(
        api.calls.where((String c) => c.startsWith('createGroup')),
        isEmpty,
      );
    });

    testWidgets('the published version replaces the built-in text', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const CommunityGroupFormScreen(),
        overrides: overrides(publishedGuidelines: true),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Ich habe die Regeln gelesen und halte mich daran.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text(_published), findsOneWidget);
      expect(find.textContaining(_publishedBody), findsOneWidget);
      expect(find.text('Regeln für Community-Gruppen'), findsNothing);
      // The confirmation stays under the published text.
      final double body = tester
          .getTopLeft(find.textContaining(_publishedBody))
          .dy;
      final double confirm = tester
          .getTopLeft(
            find.text('Ich habe die Regeln gelesen und halte mich daran.'),
          )
          .dy;
      expect(body, lessThan(confirm));
    });
  });

  group('sign-in screen', () {
    testWidgets('after a key store read failure, retry reads again', (
      WidgetTester tester,
    ) async {
      credentials
        ..value = null
        ..failingReads = 1;
      final _RecordingLauncher launcher = _RecordingLauncher();
      await pumpScreen(
        tester,
        const CommunityScreen(),
        overrides: <Override>[
          ...overrides(),
          nextcloudLoginLauncherProvider.overrideWithValue(launcher),
        ],
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Das Talk-App-Passwort konnte nicht sicher gespeichert oder '
          'gelöscht werden.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Erneut versuchen'));
      await tester.pumpAndSettle();

      // The key store is readable again: the normal sign-in screen, and no
      // browser login was started behind the user's back.
      expect(find.text('Bei Nextcloud Talk anmelden'), findsOneWidget);
      expect(launcher.opened, isEmpty);
    });
  });

  group('report', () {
    testWidgets('opens the feedback form prefilled, without an area', (
      WidgetTester tester,
    ) async {
      final TalkRoom room = demoRoom('demorep1', 'Demo Gruppe');
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => showCommunityReportDialog(context, room),
              child: const Text('open'),
            ),
          ),
        ),
        overrides: <Override>[
          requestStoreProvider.overrideWithValue(FlakyRequestStore()),
          attachmentStoreProvider.overrideWithValue(FakeAttachmentStore()),
          requestsOriginProvider.overrideWithValue(
            GremioOrigin.parse(kFakeBaseUrl),
          ),
          requestsEndpointConfiguredProvider.overrideWithValue(true),
          feedbackAreasProvider.overrideWith(
            (Ref ref) async => const <FeedbackArea>[
              FeedbackArea(id: 1, name: 'Demo-Bereich'),
            ],
          ),
        ],
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Gruppe melden'), findsOneWidget);
      await tester.tap(find.text('Feedback-Formular öffnen'));
      await tester.pumpAndSettle();

      expect(find.byType(FeedbackFormScreen), findsOneWidget);
      final EditableText feedback = tester.widget<EditableText>(
        find.byType(EditableText).last,
      );
      expect(feedback.controller.text, contains('Demo Gruppe'));
      expect(
        feedback.controller.text,
        contains('https://cloud.hs-anhalt.de/call/demorep1'),
      );
      // No area is preselected: the reader chooses it.
      expect(find.text('Demo-Bereich'), findsNothing);
    });
  });
}

/// Returns [next] as the chosen picture; `null` is a cancelled picker.
class _FakePicturePicker implements GroupPicturePicker {
  Uint8List? next;

  @override
  Future<Uint8List?> pickGroupPicture() async => next;
}
