// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:campus_koethen/core/media/memory_audio_player.dart';
import 'package:campus_koethen/core/documents/document_viewer_screen.dart';
import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/core/theme/app_dimensions.dart';
import 'package:campus_koethen/core/theme/app_colors.dart';
import 'package:campus_koethen/core/theme/app_icons.dart';
import 'package:campus_koethen/core/theme/appearance_preferences.dart';
import 'package:campus_koethen/features/community/application/chat_appearance_controller.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';
import 'package:campus_koethen/features/community/presentation/chat_glass.dart';
import 'package:campus_koethen/features/community/presentation/chat_camera_screen.dart';
import 'package:campus_koethen/features/community/presentation/chat_message_hits.dart';
import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/features/community/application/community_controllers.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/data/group_picture.dart';
import 'package:campus_koethen/features/community/data/photo_location.dart';
import 'package:campus_koethen/features/community/data/talk_attachment_picker.dart';
import 'package:campus_koethen/features/community/data/voice_recorder.dart';
import 'package:campus_koethen/features/community/domain/talk_api.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_poll.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_tags.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_account_controller.dart';
import 'package:campus_koethen/features/community/presentation/community_directory_view.dart';
import 'package:campus_koethen/features/community/presentation/community_group_form_screen.dart';
import 'package:campus_koethen/features/community/presentation/community_moderator_sheet.dart';
import 'package:campus_koethen/features/community/presentation/community_screen.dart';
import 'package:campus_koethen/features/community/presentation/community_widgets.dart';
import 'package:campus_koethen/features/community/presentation/chat_archive_screen.dart';
import 'package:campus_koethen/features/community/presentation/chat_new_sheet.dart';
import 'package:campus_koethen/core/images/bounded_image.dart';
import 'package:campus_koethen/features/community/presentation/chat_list_view.dart';
import 'package:campus_koethen/app/app_routes.dart';
import 'package:campus_koethen/features/community/presentation/talk_chat_screen.dart';
import 'package:campus_koethen/features/requests/application/requests_providers.dart';
import 'package:campus_koethen/features/requests/domain/feedback_area.dart';
import 'package:campus_koethen/features/requests/domain/gremio_origin.dart';
import 'package:campus_koethen/features/requests/presentation/feedback_form_screen.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, SemanticsNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:campus_koethen/features/campusmap/application/campus_map_providers.dart';
import 'package:campus_koethen/features/campusmap/domain/room.dart';
import 'package:campus_koethen/features/campusmap/domain/room_mention.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/crafted_images.dart';
import '../../support/fake_gremio.dart';
import '../../support/fake_http_adapter.dart';
import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';
import '../../support/pump_app.dart';
import '../../support/layout_audit.dart';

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
  late _FakeAttachmentPicker attachments;
  late _FakePhotoLocation location;
  late _FakeVoiceRecorder recorder;
  late _FakeAudio audio;

  /// Rooms a chat message may link to the campus map.
  RoomResolver chatRooms = const RoomResolver.empty();

  setUp(() {
    chatRooms = const RoomResolver.empty();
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
    attachments = _FakeAttachmentPicker();
    location = _FakePhotoLocation();
    recorder = _FakeVoiceRecorder();
    audio = _FakeAudio();
  });

  List<Override> overrides({
    bool publishedGuidelines = false,
    bool categoriesMissing = false,
    InMemoryTalkLocalStore? store,
  }) => <Override>[
    talkCredentialStoreProvider.overrideWithValue(credentials),
    talkLocalStoreProvider.overrideWithValue(store ?? InMemoryTalkLocalStore()),
    talkPhotoStoreProvider.overrideWithValue(InMemoryTalkPhotoStore()),
    chatWallpaperFilesProvider.overrideWithValue(FakeChatWallpaperFiles()),
    talkApiProvider.overrideWithValue(api),
    groupPicturePickerProvider.overrideWithValue(picker),
    talkAttachmentPickerProvider.overrideWithValue(attachments),
    chatCameraOpenerProvider.overrideWithValue(attachments.openCamera),
    photoLocationToolProvider.overrideWithValue(location),
    voiceRecorderProvider.overrideWithValue(recorder),
    chatAudioPlayerProvider.overrideWithValue(() => audio),
    roomResolverProvider.overrideWithValue(chatRooms),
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

  group('chat list', () {
    setUp(() {
      api.own = <TalkRoom>[
        demoRoom('demober1', 'Demo Laufgruppe Bernburg'),
        demoRoom(
          'demoper1',
          'Demo Person Anna',
          type: TalkRoomType.oneToOne,
          unread: 2,
        ),
      ];
    });

    Future<void> pumpChats(WidgetTester tester) async {
      await pumpScreen(tester, const CommunityScreen(), overrides: overrides());
      await tester.pumpAndSettle();
    }

    testWidgets('is called Chats and has filter, new and menu', (
      WidgetTester tester,
    ) async {
      await pumpChats(tester);
      expect(find.text('Chats'), findsWidgets);
      expect(find.text('Gruppen'), findsOneWidget); // the tab, not the title
      expect(find.byTooltip('Anzeigen und sortieren'), findsOneWidget);
      expect(find.byTooltip('Neuer Chat oder Gruppe'), findsOneWidget);
      expect(find.byTooltip('Weitere Optionen'), findsOneWidget);
      expect(find.text('Gruppe hinzufügen'), findsNothing);
    });

    testWidgets('news in a closed chat reach the list within seconds', (
      WidgetTester tester,
    ) async {
      await pumpChats(tester);
      expect(find.text('Demo Person Ben'), findsNothing);

      api.own = <TalkRoom>[
        ...api.own,
        demoRoom(
          'demoper2',
          'Demo Person Ben',
          type: TalkRoomType.oneToOne,
          unread: 1,
        ),
      ];
      await tester.pump(kTalkRoomsLiveInterval);
      await tester.pump();

      expect(find.text('Demo Person Ben'), findsOneWidget);
      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason: 'the list updates in place, without a loading state',
      );
    });

    testWidgets('tabs show people or groups only', (WidgetTester tester) async {
      await pumpChats(tester);
      expect(find.text('Demo Laufgruppe Bernburg'), findsOneWidget);
      expect(find.text('Demo Person Anna'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Personen, 1 ungelesener Chat'),
        findsOneWidget,
      );

      await tester.tap(find.text('Personen'));
      await tester.pumpAndSettle();
      expect(find.text('Demo Laufgruppe Bernburg'), findsNothing);
      expect(find.text('Demo Person Anna'), findsOneWidget);

      await tester.tap(find.text('Gruppen'));
      await tester.pumpAndSettle();
      expect(find.text('Demo Laufgruppe Bernburg'), findsOneWidget);
      expect(find.text('Demo Person Anna'), findsNothing);
    });

    testWidgets('the search narrows the list', (WidgetTester tester) async {
      await pumpChats(tester);
      // iOS autocorrect turned "hallo" into "Hallo" and marked it with a
      // light blue box; search terms and names are not corrected.
      expect(
        tester.widget<TextField>(find.byType(TextField)).autocorrect,
        isFalse,
      );
      await tester.enterText(find.byType(TextField), 'anna');
      await tester.pumpAndSettle();
      expect(find.text('Demo Laufgruppe Bernburg'), findsNothing);
      expect(find.text('Demo Person Anna'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'nichts');
      await tester.pumpAndSettle();
      expect(find.text('Keine passenden Chats.'), findsOneWidget);
    });

    testWidgets('the search finds what was written in a chat and opens it '
        'there', (WidgetTester tester) async {
      // Messages are kept on the device, so their text can be searched too.
      final InMemoryTalkLocalStore store = InMemoryTalkLocalStore()
        ..messages['demober1'] = <TalkMessage>[
          TalkMessage(
            id: 7,
            actorId: 'demo-other',
            authorName: 'Demo Läuferin',
            timestamp: DateTime.utc(2026, 12, 5, 10),
            text: 'Treffpunkt morgen am Demo-Brunnen',
          ),
        ]
        ..complete['demober1'] = true;
      Object? opened;
      final GoRouter router = GoRouter(
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (BuildContext _, GoRouterState _) =>
                const CommunityScreen(),
          ),
          GoRoute(
            path: '/more/chats/chat/:token',
            builder: (BuildContext _, GoRouterState state) {
              opened = state.extra;
              return Text('Demo-Chat ${state.pathParameters['token']}');
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await pumpScreen(
        tester,
        Router<Object>.withConfig(config: router),
        overrides: overrides(store: store),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'brunnen');
      await tester.pumpAndSettle();
      expect(find.text('Keine passenden Chats.'), findsNothing);
      expect(find.text('NACHRICHTEN'), findsOneWidget);
      expect(find.textContaining('Demo Läuferin: '), findsOneWidget);

      await tester.tap(find.textContaining('Demo Läuferin: '));
      await tester.pumpAndSettle();
      expect(find.text('Demo-Chat demober1'), findsOneWidget);
      expect((opened as ChatOpenAt?)?.messageId, 7);
    });

    testWidgets('the filter shows only unread chats and says it is on', (
      WidgetTester tester,
    ) async {
      await pumpChats(tester);
      await tester.tap(find.byTooltip('Anzeigen und sortieren'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nur ungelesene'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Demo Laufgruppe Bernburg'), findsNothing);
      expect(find.text('Demo Person Anna'), findsOneWidget);
      expect(
        find.byTooltip('Anzeigen und sortieren, angepasst'),
        findsOneWidget,
      );
    });

    testWidgets('a chat goes into a new section, which folds', (
      WidgetTester tester,
    ) async {
      await pumpChats(tester);
      await tester.longPress(find.text('Demo Person Anna'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zu Abschnitt hinzufügen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neuen Abschnitt erstellen'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Demo-Abschnitt',
      );
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final Finder box = find.widgetWithText(
        CheckboxListTile,
        'Demo-Abschnitt',
      );
      expect(tester.widget<CheckboxListTile>(box).value, isTrue);
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();

      // A Talk tag, assigned in Talk, not a section of this device.
      expect(api.calls, contains('createTag:Demo-Abschnitt'));
      expect(api.calls, contains(startsWith('setRoomTags:demoper1:')));
      expect(
        find.bySemanticsLabel('Abschnitt Demo-Abschnitt, 1 Chat'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Abschnitt Weitere Chats, 1 Chat'),
        findsOneWidget,
      );
      await tester.tap(find.text('DEMO-ABSCHNITT'));
      await tester.pumpAndSettle();
      expect(find.text('Demo Person Anna'), findsNothing);
      expect(find.text('Demo Laufgruppe Bernburg'), findsOneWidget);

      // A long press on the heading offers its options.
      await tester.longPress(find.text('DEMO-ABSCHNITT'));
      await tester.pumpAndSettle();
      expect(find.text('Umbenennen'), findsOneWidget);
      expect(find.text('Alle Abschnitte ausklappen'), findsOneWidget);
      await tester.tap(find.text('Alle Abschnitte ausklappen'));
      await tester.pumpAndSettle();
      expect(find.text('Demo Person Anna'), findsOneWidget);
    });

    testWidgets('favourites get their own section, as in Talk on the web', (
      WidgetTester tester,
    ) async {
      api.tagList = const <TalkTag>[
        TalkTag(id: '1', name: 'Favorites', kind: TalkTagKind.favorites),
        TalkTag(id: '100', name: 'Demo Sport', sortOrder: 1),
        TalkTag(id: '2', name: 'Other', kind: TalkTagKind.other, sortOrder: 2),
      ];
      api.own = <TalkRoom>[
        demoRoom(
          'demober1',
          'Demo Laufgruppe Bernburg',
        ).copyWith(tagIds: <String>['100']),
        demoRoom(
          'demoper1',
          'Demo Person Anna',
          type: TalkRoomType.oneToOne,
        ).copyWith(isFavorite: true),
      ];
      await pumpChats(tester);
      expect(
        find.bySemanticsLabel('Abschnitt Favoriten, 1 Chat'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Abschnitt Demo Sport, 1 Chat'),
        findsOneWidget,
      );
      // Nothing is left for "Weitere Chats".
      expect(find.text('WEITERE CHATS'), findsNothing);

      // A built-in section moves and folds but keeps its name.
      await tester.longPress(find.text('FAVORITEN'));
      await tester.pumpAndSettle();
      expect(find.text('Umbenennen'), findsNothing);
      expect(find.text('Abschnitt löschen'), findsNothing);
      expect(find.text('Neuer Abschnitt'), findsNothing);
      await tester.tap(find.text('Nach unten verschieben'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('reorderTags:100,1,2'));
    });

    testWidgets(
      'an unused tag is hidden in the list and managed from the menu',
      (WidgetTester tester) async {
        api.tagList = const <TalkTag>[
          TalkTag(id: '1', name: 'Favorites', kind: TalkTagKind.favorites),
          TalkTag(id: '100', name: 'Demo Sport', sortOrder: 1),
          TalkTag(id: '101', name: 'Demo Leer', sortOrder: 2),
          TalkTag(
            id: '2',
            name: 'Other',
            kind: TalkTagKind.other,
            sortOrder: 3,
          ),
        ];
        api.own = <TalkRoom>[
          demoRoom(
            'demober1',
            'Demo Laufgruppe Bernburg',
          ).copyWith(tagIds: <String>['100']),
          demoRoom(
            'demoper1',
            'Demo Person Anna',
            type: TalkRoomType.oneToOne,
          ).copyWith(isFavorite: true),
        ];
        await pumpChats(tester);
        expect(find.text('DEMO SPORT'), findsOneWidget);
        expect(find.text('DEMO LEER'), findsNothing);

        await tester.tap(find.byTooltip('Weitere Optionen'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Schlagworte verwalten'));
        await tester.pumpAndSettle();
        // Every tag in Talk's order, with how many chats it holds.
        expect(find.text('Favoriten'), findsOneWidget);
        expect(find.text('Demo Sport'), findsOneWidget);
        expect(find.text('Demo Leer'), findsOneWidget);
        expect(find.text('Weitere Chats'), findsOneWidget);
        expect(find.text('1 Chat'), findsOneWidget); // Demo Sport
        expect(find.text('Keine Chats'), findsOneWidget); // Demo Leer
        expect(find.text('1 Chat · Von Talk vorgegeben'), findsOneWidget);
        expect(find.text('Keine Chats · Von Talk vorgegeben'), findsOneWidget);

        // The unused tag still gets a place in the order.
        await tester.tap(find.byTooltip('Optionen für Demo Leer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nach oben verschieben'));
        await tester.pumpAndSettle();
        expect(api.calls, contains('reorderTags:1,101,100,2'));

        await tester.tap(find.byTooltip('Optionen für Demo Leer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Umbenennen'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Demo Neu',
        );
        await tester.tap(find.text('Speichern'));
        await tester.pumpAndSettle();
        expect(api.calls, contains('renameTag:101:Demo Neu'));
        expect(find.text('Demo Neu'), findsOneWidget);

        await tester.tap(find.byTooltip('Optionen für Demo Neu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Abschnitt löschen'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Löschen'));
        await tester.pumpAndSettle();
        expect(api.calls, contains('deleteTag:101'));
        expect(find.text('Demo Neu'), findsNothing);

        // Talk's own two move but keep their name.
        await tester.tap(find.byTooltip('Optionen für Favoriten'));
        await tester.pumpAndSettle();
        expect(find.text('Umbenennen'), findsNothing);
        expect(find.text('Abschnitt löschen'), findsNothing);
        expect(find.text('Nach unten verschieben'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('starts a direct chat with a person and opens it', (
      WidgetTester tester,
    ) async {
      api.users = const <TalkUserSuggestion>[
        TalkUserSuggestion(id: 'demo-person', label: 'Demo Person Ben'),
        TalkUserSuggestion(id: 'demo-user', label: 'Demo Ich'),
      ];
      final GoRouter router = GoRouter(
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (BuildContext _, GoRouterState _) =>
                const CommunityScreen(),
          ),
          GoRoute(
            path: '/more/chats/chat/:token',
            builder: (BuildContext _, GoRouterState state) =>
                Text('Demo-Chat ${state.pathParameters['token']}'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await pumpScreen(
        tester,
        Router<Object>.withConfig(config: router),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Neuer Chat oder Gruppe'));
      await tester.pumpAndSettle();
      // Talk makes a section by tagging a chat, so "+" offers none.
      expect(find.text('Neuer Abschnitt'), findsNothing);
      await tester.tap(find.text('Chat mit Person starten'));
      await tester.pumpAndSettle();
      // Names are not autocorrected: "finn" stays "finn", without the light
      // blue box iOS draws over a word it is about to replace.
      expect(
        tester.widget<TextField>(find.byType(TextField).last).autocorrect,
        isFalse,
      );
      await tester.enterText(find.byType(TextField).last, 'Demo');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      // The signed-in person is not offered.
      expect(find.text('Demo Ich'), findsNothing);
      await tester.tap(find.text('Demo Person Ben'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('createOneToOne:demo-person'));
      expect(find.textContaining('Demo-Chat direct'), findsOneWidget);
    });
  });

  group('archive', () {
    setUp(() {
      api.own = <TalkRoom>[
        demoRoom('demober1', 'Demo Laufgruppe Bernburg'),
        demoRoom('demoarc1', 'Demo Altes Projekt').copyWith(isArchived: true),
        demoRoom(
          'demoarc2',
          'Demo Person Archiv',
          type: TalkRoomType.oneToOne,
          unread: 3,
        ).copyWith(isArchived: true),
      ];
    });

    Future<void> pumpWithRouter(WidgetTester tester) async {
      final GoRouter router = GoRouter(
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (BuildContext _, GoRouterState _) =>
                const CommunityScreen(),
          ),
          GoRoute(
            path: AppRoutes.communityArchive,
            builder: (BuildContext _, GoRouterState _) =>
                const ChatArchiveScreen(),
          ),
          GoRoute(
            path: '/more/chats/chat/:token',
            builder: (BuildContext _, GoRouterState state) =>
                Text('Demo-Chat ${state.pathParameters['token']}'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await pumpScreen(
        tester,
        Router<Object>.withConfig(config: router),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the list keeps archived chats behind one compact entry', (
      WidgetTester tester,
    ) async {
      await pumpWithRouter(tester);
      expect(find.text('Demo Laufgruppe Bernburg'), findsOneWidget);
      expect(find.text('Demo Altes Projekt'), findsNothing);
      expect(find.text('Archiviert'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Archiviert, 2 Chats, 1 mit ungelesenen Nachrichten',
        ),
        findsOneWidget,
      );
      // Archived chats do not count towards the tabs' unread badges.
      expect(find.bySemanticsLabel(RegExp('ungelesener Chat')), findsNothing);
    });

    testWidgets('a search finds archived chats and says they are archived', (
      WidgetTester tester,
    ) async {
      await pumpWithRouter(tester);
      await tester.enterText(find.byType(TextField), 'projekt');
      await tester.pumpAndSettle();
      expect(find.text('Demo Altes Projekt'), findsOneWidget);
      expect(find.textContaining('Archiviert'), findsOneWidget);
      // While searching the entry steps aside; the matches are right there.
      expect(find.bySemanticsLabel(RegExp('^Archiviert, ')), findsNothing);
    });

    testWidgets('the archive lists them and restores one, with undo', (
      WidgetTester tester,
    ) async {
      await pumpWithRouter(tester);
      await tester.tap(find.text('Archiviert'));
      await tester.pumpAndSettle();
      expect(find.text('Archivierte Chats'), findsWidgets);
      expect(find.text('Demo Altes Projekt'), findsOneWidget);
      expect(find.text('Demo Person Archiv'), findsOneWidget);
      expect(find.text('Demo Laufgruppe Bernburg'), findsNothing);

      // Screen readers hear which chat the button restores.
      expect(
        find.bySemanticsLabel('Demo Altes Projekt aus dem Archiv zurückholen'),
        findsOneWidget,
      );
      // Newest first; without activity by name, so this chat leads.
      await tester.tap(find.text('Zurückholen').first);
      await tester.pumpAndSettle();
      expect(api.calls, contains('archive:demoarc1:false'));
      expect(find.text('Demo Altes Projekt'), findsNothing);
      expect(
        find.text('„Demo Altes Projekt“ ist wieder in der Chatliste.'),
        findsOneWidget,
      );

      // The note goes by itself, undo or not.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      // The next one, taken back.
      await tester.tap(find.text('Zurückholen'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('archive:demoarc2:false'));
      expect(find.text('Demo Person Archiv'), findsNothing);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('archive:demoarc2:true'));
      expect(find.text('Demo Person Archiv'), findsOneWidget);
    });

    testWidgets('an empty archive says how to fill it', (
      WidgetTester tester,
    ) async {
      api.own = <TalkRoom>[demoRoom('demober1', 'Demo Laufgruppe Bernburg')];
      await pumpWithRouter(tester);
      // No archived chat, no entry in the list; the menu still leads there.
      expect(find.text('Archiviert'), findsNothing);
      await tester.tap(find.byTooltip('Weitere Optionen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archivierte Chats'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Keine archivierten Chats.'), findsOneWidget);
    });

    testWidgets('the own status shows only with the status app', (
      WidgetTester tester,
    ) async {
      await pumpWithRouter(tester);
      expect(find.bySemanticsLabel(RegExp('Mein Status')), findsNothing);
      await tester.tap(find.byTooltip('Weitere Optionen'));
      await tester.pumpAndSettle();
      expect(find.text('Mein Status'), findsNothing);
      expect(api.calls, isNot(contains('ownStatus')));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the own status sits beside the search, one tap away', (
      WidgetTester tester,
    ) async {
      api
        ..caps = TalkCapabilities(
          features: demoTalkCapabilities.features,
          hasUserStatus: true,
          userStatusEmoji: true,
        )
        ..status = const TalkUserStatus(
          presence: TalkPresence.away,
          icon: '☕',
          message: 'Demo: Pause',
        );
      await pumpWithRouter(tester);
      final Finder button = find.bySemanticsLabel(
        'Mein Status: ☕ Demo: Pause · Abwesend',
      );
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Online'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('setPresence:online'));
    });

    testWidgets('a direct chat in the list carries the person\'s state', (
      WidgetTester tester,
    ) async {
      api.own = <TalkRoom>[
        ...api.own,
        demoRoom(
          'demodir2',
          'Demo Person Status',
          type: TalkRoomType.oneToOne,
          peerStatus: const TalkUserStatus(presence: TalkPresence.online),
        ),
        demoRoom(
          'demodir3',
          'Demo Person Zwei',
          type: TalkRoomType.oneToOne,
          peerStatus: const TalkUserStatus(presence: TalkPresence.invisible),
        ),
      ];
      await pumpWithRouter(tester);
      expect(find.bySemanticsLabel(RegExp('Online')), findsOneWidget);
      // Invisible people look offline, as in Nextcloud.
      expect(find.bySemanticsLabel(RegExp('Unsichtbar')), findsNothing);
    });

    testWidgets('the menu leads to the appearance of all chats', (
      WidgetTester tester,
    ) async {
      await pumpWithRouter(tester);
      await tester.tap(find.byTooltip('Weitere Optionen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Darstellung'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Abstände in der Chatliste'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Chatfarbe'), findsOneWidget);
    });

    testWidgets('archiving from the chat options says where it went', (
      WidgetTester tester,
    ) async {
      await pumpWithRouter(tester);
      await tester.longPress(find.text('Demo Laufgruppe Bernburg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archivieren'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('archive:demober1:true'));
      expect(find.text('Demo Laufgruppe Bernburg'), findsNothing);
      expect(
        find.textContaining('Du findest den Chat oben unter „Archiviert“.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('archive:demober1:false'));
      expect(find.text('Demo Laufgruppe Bernburg'), findsOneWidget);

      // Left alone, the note goes by itself.
      await tester.longPress(find.text('Demo Laufgruppe Bernburg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archivieren'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('room actions', () {
    Future<void> openActions(WidgetTester tester) async {
      await pumpScreen(
        tester,
        const Scaffold(body: ChatListBody()),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Demo Laufgruppe Bernburg'));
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

      await tester.longPress(find.text('Demo Laufgruppe Bernburg'));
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
      await tester.pump(); // the bars are measured, the list makes room
      expect(find.byIcon(AppIcons.phone_outlined), findsNothing);
      expect(find.byTooltip('Anruf oder Video in Talk öffnen'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a chat shows its own wallpaper and colour', (
      WidgetTester tester,
    ) async {
      final InMemoryTalkLocalStore store = InMemoryTalkLocalStore()
        ..looks = <String, ChatLookOverride>{
          'demober1': ChatLookOverride(
            wallpaper: PresetWallpaper(chatWallpaperPresets.first),
            colour: const ChatColour(AccentScheme.green),
          ),
        };
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(store: store),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      final DecoratedBox wall = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(ChatWallpaperView),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final ResizeImage picture =
          (wall.decoration as BoxDecoration).image!.image as ResizeImage;
      expect(
        (picture.imageProvider as AssetImage).assetName,
        'assets/chat_wallpapers/01-doodles-light.webp',
      );
      expect(
        Theme.of(tester.element(find.byType(TextField))).extension<AppColors>(),
        AppColors.forScheme(AccentScheme.green, Brightness.light),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the newest message stays clear of the frosted composer', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 1,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'Demo: die neueste Nachricht',
        ),
      ];
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      final double messageBottom = tester
          .getBottomLeft(find.textContaining('Demo: die neueste'))
          .dy;
      final double composerTop = tester.getTopLeft(find.byType(TextField)).dy;
      expect(messageBottom, lessThan(composerTop - AppSpacing.sm));
      await tester.pumpWidget(const SizedBox());
    });

    for (final double scale in <double>[0.85, 1, 1.3]) {
      testWidgets('the time keeps clear of a short message at text size '
          '$scale', (WidgetTester tester) async {
        // "Hallo12:19": the room kept for the time was scaled with the text
        // size twice, once when measured and once more as part of the text.
        api.chat = <TalkMessage>[
          TalkMessage(
            id: 1,
            actorId: 'demo-other',
            authorName: 'Demo Person',
            timestamp: DateTime.utc(2026, 12, 5, 10),
            text: 'Hallo',
          ),
        ];
        await pumpScreen(
          tester,
          const TalkChatScreen(token: 'demober1'),
          overrides: overrides(),
          textScaler: TextScaler.linear(scale),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();

        final Finder text = find.byWidgetPredicate(
          (Widget w) =>
              w is RichText && w.text.toPlainText().startsWith('Hallo'),
        );
        final RenderParagraph paragraph = tester.renderObject(text);
        final Offset caret = paragraph.getOffsetForCaret(
          const TextPosition(offset: 5),
          Rect.zero,
        );
        final double textEnd = paragraph.localToGlobal(caret).dx;
        final Finder footer = find.byWidgetPredicate(
          (Widget w) => w.runtimeType.toString() == '_Footer',
        );
        expect(
          tester.getTopLeft(footer).dx,
          greaterThanOrEqualTo(textEnd + AppSpacing.xs),
        );
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('messages do not show through the header', (
      WidgetTester tester,
    ) async {
      // Photos scrolled under a see-through header and smeared their colours
      // over the status bar and the chat name. The header is solid; only the
      // composer stays frosted.
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      final List<ChatGlass> bars = tester
          .widgetList<ChatGlass>(find.byType(ChatGlass))
          .toList();
      final ChatGlass header = bars.firstWhere(
        (ChatGlass b) => b.edge == VerticalDirection.down,
      );
      expect(
        find.descendant(
          of: find.byWidget(header),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      final DecoratedBox box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byWidget(header),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect((box.decoration as BoxDecoration).color!.a, 1.0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the header spends no room above the chat name', (
      WidgetTester tester,
    ) async {
      // Below the status bar the header was 72 dp: a band of nothing above
      // the name. It is one touch row with a hairline of breathing room.
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      final Finder header = find.byWidgetPredicate(
        (Widget w) => w is ChatGlass && w.edge == VerticalDirection.down,
      );
      expect(
        tester.getSize(header).height,
        lessThanOrEqualTo(AppSizes.minTouchTarget + 2 * AppSpacing.xs),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('scrolling or tapping the messages puts the keyboard away', (
      WidgetTester tester,
    ) async {
      // The keyboard stayed open in a chat with nothing to close it.
      api.chat = <TalkMessage>[
        for (int i = 1; i <= 30; i++)
          TalkMessage(
            id: i,
            actorId: 'demo-other',
            authorName: 'Demo Person',
            timestamp: DateTime.utc(2026, 12, 5, 10, i),
            text: 'Demo-Nachricht $i',
          ),
      ];
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      bool typing() => tester
          .widget<EditableText>(find.byType(EditableText).last)
          .focusNode
          .hasFocus;

      await tester.tap(find.byType(TextField).last);
      await tester.pump();
      expect(typing(), isTrue);
      await tester.drag(find.byType(ListView).first, const Offset(0, 200));
      await tester.pump(const Duration(milliseconds: 500));
      expect(typing(), isFalse);

      await tester.tap(find.byType(TextField).last);
      await tester.pump();
      expect(typing(), isTrue);
      final Rect list = tester.getRect(find.byType(ListView).first);
      await tester.tapAt(list.topLeft + const Offset(4, 80));
      await tester.pump(const Duration(milliseconds: 500));
      expect(typing(), isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the composer sits right above the navigation bar', (
      WidgetTester tester,
    ) async {
      // As in the app: the shell's bar below spends the home indicator inset.
      await pumpScreen(
        tester,
        Builder(
          builder: (BuildContext context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(bottom: 34),
              viewPadding: const EdgeInsets.only(bottom: 34),
            ),
            child: const Scaffold(
              bottomNavigationBar: SizedBox(height: 80),
              body: TalkChatScreen(token: 'demober1'),
            ),
          ),
        ),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      final double gap =
          tester.getBottomLeft(find.byType(TalkChatScreen)).dy -
          tester.getBottomLeft(find.byType(TextField)).dy;
      expect(gap, lessThanOrEqualTo(AppSpacing.sm));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an edit Talk finds too old keeps the text to send anew', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 7,
          actorId: 'demo-user',
          authorName: 'Demo Ich',
          timestamp: DateTime.now().subtract(const Duration(hours: 23)),
          text: 'Demo alt',
          isOwn: true,
        ),
      ];
      api
        ..failOn = 'edit'
        ..error = const TalkFailure(TalkFailureKind.messageTooOld);
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(); // the bars are measured, the list makes room
      await tester.longPress(find.textContaining('Demo alt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bearbeiten'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Demo neu');
      await tester.pump();
      await tester.tap(find.byTooltip('Senden'));
      await tester.pump(const Duration(milliseconds: 500));

      expect(api.calls, contains('edit:demober1:7'));
      expect(
        find.text(
          'Die Zeit zum Bearbeiten ist abgelaufen. Dein Text steht noch im '
          'Eingabefeld und lässt sich als neue Nachricht senden.',
        ),
        findsOneWidget,
      );
      expect(find.text('Nachricht bearbeiten'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Demo neu',
      );
      await tester.pumpWidget(const SizedBox());
    });

    Future<void> pumpChat(WidgetTester tester) async {
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(); // the bars are measured, the list makes room
    }

    Future<void> choose(WidgetTester tester, String source) async {
      await tester.tap(find.byTooltip('Anhang hinzufügen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(source));
      await tester.pump(const Duration(milliseconds: 500));
    }

    Iterable<String> shared() =>
        api.calls.where((String c) => c.startsWith('shareFile'));

    testWidgets('a direct chat shows the person\'s picture in its header', (
      WidgetTester tester,
    ) async {
      api.own = <TalkRoom>[
        ...api.own,
        demoRoom('demodir1', 'Demo Person', type: TalkRoomType.oneToOne),
      ];
      api.avatars['demodir1'] = _demoPng;
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demodir1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(api.calls, contains('avatar:demodir1'));
      final Finder avatar = find.byType(TalkRoomAvatar);
      expect(avatar, findsOneWidget);
      expect(
        find.descendant(of: avatar, matching: find.byType(Image)),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a picture of a person or group is decoded at the size it is '
        'shown, and refused when it is far larger than any', (
      WidgetTester tester,
    ) async {
      // Anyone can set a group's picture: a 4 KB PNG declaring thousands of
      // pixels square took 64 MB and more, held for every avatar in view.
      api.own = <TalkRoom>[
        ...api.own,
        demoRoom('demodir1', 'Demo Person', type: TalkRoomType.oneToOne),
      ];
      api.avatars['demodir1'] = hugePng(4096, 4096);
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demodir1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      final Finder avatar = find.byType(TalkRoomAvatar);
      final Finder initials = find.descendant(
        of: avatar,
        matching: find.text('DP'),
      );
      await decodeUntil(tester, initials);

      expect(initials, findsOneWidget);
      final ImageProvider picture = tester
          .widget<Image>(
            find.descendant(of: avatar, matching: find.byType(Image)),
          )
          .image;
      expect(
        picture,
        isA<BoundedImage>()
            .having((BoundedImage i) => i.maxPixels, 'maxPixels', 1 << 22)
            .having((BoundedImage i) => i.inner, 'inner', isA<ResizeImage>()),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a shared photo shows inline and opens full screen', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 7,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'IMG_20261205_100000.jpg',
          file: const TalkSharedFile(
            name: 'IMG_20261205_100000.jpg',
            path: '/Talk/IMG_20261205_100000.jpg',
            mediaType: 'image/jpeg',
            sizeBytes: 67,
          ),
        ),
      ];
      api.files['/Talk/IMG_20261205_100000.jpg'] = _demoPng;
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(api.calls, contains('download:/Talk/IMG_20261205_100000.jpg'));
      final Finder photo = find.bySemanticsLabel(
        'Foto IMG_20261205_100000.jpg öffnen',
      );
      expect(photo, findsOneWidget);
      await tester.tap(photo);
      await tester.pumpAndSettle();
      expect(find.byType(DocumentViewerScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      // The photo stays in memory for two minutes after it leaves the screen.
      await tester.pump(const Duration(minutes: 3));
    });

    testWidgets('a photo too large to decode stays a file', (
      WidgetTester tester,
    ) async {
      // Anyone in a group can share a PNG of a few kilobytes that declares
      // 8000 × 8000 pixels: 256 MB once decoded, for every bubble showing it.
      final Uint8List bomb = hugePng(8000, 8000);
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 7,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'IMG_20261205_100000.png',
          file: TalkSharedFile(
            name: 'IMG_20261205_100000.png',
            path: '/Talk/IMG_20261205_100000.png',
            mediaType: 'image/png',
            sizeBytes: bomb.length,
          ),
        ),
      ];
      api.files['/Talk/IMG_20261205_100000.png'] = bomb;
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      final Finder file = find.widgetWithText(
        OutlinedButton,
        'IMG_20261205_100000.png',
      );
      await decodeUntil(tester, file);

      expect(file, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 3));
    });

    testWidgets('a very large photo stays a file and is not downloaded', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 7,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'IMG_20261205_100000.jpg',
          file: const TalkSharedFile(
            name: 'IMG_20261205_100000.jpg',
            path: '/Talk/IMG_20261205_100000.jpg',
            mediaType: 'image/jpeg',
            sizeBytes: 40 * 1024 * 1024,
          ),
        ),
      ];
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(api.calls, isNot(contains(startsWith('download:'))));
      expect(
        find.widgetWithText(OutlinedButton, 'IMG_20261205_100000.jpg'),
        findsOneWidget,
      );
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('offers photos and files; nothing is sent on choosing', (
      WidgetTester tester,
    ) async {
      attachments.media = <TalkAttachment>[_demoAttachment('demo-foto.jpg')];
      attachments.files = <TalkAttachment>[_demoAttachment('demo-plan.pdf')];
      await pumpChat(tester);

      await tester.tap(find.byTooltip('Anhang hinzufügen'));
      await tester.pumpAndSettle();
      expect(find.text('Fotos und Videos'), findsOneWidget);
      expect(find.text('Dateien'), findsOneWidget);
      await tester.tap(find.text('Fotos und Videos'));
      await tester.pump(const Duration(milliseconds: 500));
      await choose(tester, 'Dateien');

      expect(attachments.asked, <String>['media', 'files']);
      expect(find.text('demo-foto.jpg'), findsOneWidget);
      expect(find.text('demo-plan.pdf'), findsOneWidget);
      expect(shared(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an empty composer offers camera, text turns it into send', (
      WidgetTester tester,
    ) async {
      await pumpChat(tester);

      expect(find.byTooltip('Foto aufnehmen'), findsOneWidget);
      expect(find.byTooltip('Senden'), findsNothing);
      await tester.enterText(find.byType(TextField), 'D');
      await tester.pump();
      expect(find.byTooltip('Foto aufnehmen'), findsNothing);
      expect(find.byTooltip('Senden'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(find.byTooltip('Foto aufnehmen'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('reporting a group is left to its overview, not the bar', (
      WidgetTester tester,
    ) async {
      await pumpChat(tester);
      expect(find.byTooltip('Gruppe melden'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('send sits on the field centre and takes taps at its edge', (
      WidgetTester tester,
    ) async {
      await pumpChat(tester);
      await tester.enterText(find.byType(TextField), 'Demo');
      await tester.pump();

      final Rect field = tester.getRect(find.byType(TextField));
      final Rect send = tester.getRect(find.byTooltip('Senden'));
      expect(send.height, greaterThanOrEqualTo(48));
      // One line of text fills the field to the buttons' height by itself.
      expect(field.height, moreOrLessEquals(48, epsilon: 0.5));
      expect(send.center.dy, moreOrLessEquals(field.center.dy, epsilon: 0.5));

      // Just inside the target's top edge, outside the drawn disc.
      await tester.tapAt(send.topCenter + const Offset(0, 1));
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.calls, contains('send:demober1'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a camera photo waits in the composer until sent', (
      WidgetTester tester,
    ) async {
      attachments.photo = _demoAttachment('IMG_20261205_100000.jpg');
      await pumpChat(tester);

      await tester.tap(find.byTooltip('Foto aufnehmen'));
      await tester.pump(const Duration(milliseconds: 500));

      expect(attachments.asked, <String>['camera', 'shot:demo-shot.jpg']);
      expect(find.text('IMG_20261205_100000.jpg'), findsOneWidget);
      expect(shared(), isEmpty);
      expect(find.byTooltip('Foto aufnehmen'), findsNothing);
      await tester.tap(find.byTooltip('Senden'));
      await tester.pump(const Duration(seconds: 1));
      expect(shared(), <String>['shareFile:demober1:IMG_20261205_100000.jpg']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the plus menu also opens the camera', (
      WidgetTester tester,
    ) async {
      attachments.photo = _demoAttachment('IMG_20261205_100000.jpg');
      await pumpChat(tester);

      await choose(tester, 'Kamera');

      expect(attachments.asked, <String>['camera', 'shot:demo-shot.jpg']);
      expect(find.text('IMG_20261205_100000.jpg'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the camera leads to the gallery as well', (
      WidgetTester tester,
    ) async {
      // As in other messengers: with the camera open, photos already taken
      // are one tap away.
      attachments
        ..cameraResult = const ChatCameraGallery()
        ..media = <TalkAttachment>[_demoAttachment('IMG_20261204_090000.jpg')];
      await pumpChat(tester);

      await tester.tap(find.byTooltip('Foto aufnehmen'));
      await tester.pump(const Duration(milliseconds: 500));

      expect(attachments.asked, <String>['camera', 'media']);
      expect(find.text('IMG_20261204_090000.jpg'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an unavailable camera says so', (WidgetTester tester) async {
      attachments.cameraError = StateError('demo: no camera');
      await pumpChat(tester);

      await tester.tap(find.byTooltip('Foto aufnehmen'));
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.text(
          'Die Kamera ist nicht verfügbar. Prüfe den Kamerazugriff in den '
          'Einstellungen.',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the send arrow shares the attachments, then the text', (
      WidgetTester tester,
    ) async {
      attachments.media = <TalkAttachment>[
        _demoAttachment('demo-foto-1.jpg'),
        _demoAttachment('demo-foto-2.jpg'),
      ];
      await pumpChat(tester);
      await choose(tester, 'Fotos und Videos');
      await tester.enterText(find.byType(TextField), 'Demo-Text');
      await tester.tap(find.byTooltip('Senden'));
      await tester.pump(const Duration(seconds: 1));

      final List<String> sent = api.calls
          .where(
            (String c) => c.startsWith('shareFile') || c.startsWith('send'),
          )
          .toList();
      expect(sent, <String>[
        'shareFile:demober1:demo-foto-1.jpg',
        'shareFile:demober1:demo-foto-2.jpg',
        'send:demober1',
      ]);
      expect(find.text('demo-foto-1.jpg'), findsNothing);
      expect(find.text('demo-foto-2.jpg'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a photo with a location is sent without it by default', (
      WidgetTester tester,
    ) async {
      attachments.media = <TalkAttachment>[_demoAttachment('demo-foto.jpg')];
      location.located = <String>{'/demo/demo-foto.jpg'};
      await pumpChat(tester);
      await choose(tester, 'Fotos und Videos');

      expect(find.text('Ohne Standort senden'), findsOneWidget);
      await tester.tap(find.byTooltip('Senden'));
      await tester.pump(const Duration(seconds: 1));

      expect(location.calls, contains('strip:/demo/demo-foto.jpg'));
      expect(api.uploads['demo-foto.jpg'], <int>[1, 2, 3]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the toggle sends the photo with its location', (
      WidgetTester tester,
    ) async {
      attachments.media = <TalkAttachment>[_demoAttachment('demo-foto.jpg')];
      location.located = <String>{'/demo/demo-foto.jpg'};
      await pumpChat(tester);
      await choose(tester, 'Fotos und Videos');

      await tester.tap(find.text('Ohne Standort senden'));
      await tester.pump();
      expect(find.text('Mit Standort senden'), findsOneWidget);
      await tester.tap(find.byTooltip('Senden'));
      await tester.pump(const Duration(seconds: 1));

      expect(location.calls, isNot(contains(startsWith('strip:'))));
      expect(api.uploads['demo-foto.jpg'], <int>[0, 0, 0, 0]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no toggle for a photo without location', (
      WidgetTester tester,
    ) async {
      attachments.media = <TalkAttachment>[_demoAttachment('demo-foto.jpg')];
      await pumpChat(tester);
      await choose(tester, 'Fotos und Videos');

      expect(location.calls, <String>['has:/demo/demo-foto.jpg']);
      expect(find.text('Ohne Standort senden'), findsNothing);
      expect(find.text('Mit Standort senden'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('if the location cannot be removed, nothing is sent', (
      WidgetTester tester,
    ) async {
      attachments.media = <TalkAttachment>[_demoAttachment('demo-foto.jpg')];
      location.located = <String>{'/demo/demo-foto.jpg'};
      location.error = StateError('demo: cannot rewrite');
      await pumpChat(tester);
      await choose(tester, 'Fotos und Videos');
      await tester.enterText(find.byType(TextField), 'Demo-Text');
      await tester.tap(find.byTooltip('Senden'));
      await tester.pump(const Duration(seconds: 1));

      expect(shared(), isEmpty);
      expect(api.calls.where((String c) => c.startsWith('send:')), isEmpty);
      expect(
        find.text(
          'Der Standort konnte nicht aus demo-foto.jpg entfernt werden. '
          'Es wurde nichts gesendet.',
        ),
        findsOneWidget,
      );
      expect(find.text('demo-foto.jpg'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an empty composer offers the microphone', (
      WidgetTester tester,
    ) async {
      await pumpChat(tester);
      expect(find.byTooltip('Sprachnachricht aufnehmen'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'D');
      await tester.pump();
      expect(find.byTooltip('Sprachnachricht aufnehmen'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a recording is sent as a voice message', (
      WidgetTester tester,
    ) async {
      await pumpChat(tester);
      await tester.tap(find.byTooltip('Sprachnachricht aufnehmen'));
      await tester.pump();

      expect(recorder.calls, <String>['start']);
      expect(find.textContaining('Aufnahme läuft'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('0:03'), findsOneWidget);

      await tester.tap(find.byTooltip('Sprachnachricht senden'));
      await tester.pump(const Duration(seconds: 1));

      expect(recorder.calls, <String>['start', 'stop', 'discard']);
      expect(api.voiceShares.single, startsWith('AUD_'));
      expect(api.voiceShares.single, endsWith('.m4a'));
      expect(api.uploads[api.voiceShares.single], <int>[7, 7, 7]);
      expect(find.byType(TextField), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a discarded recording is not sent', (
      WidgetTester tester,
    ) async {
      await pumpChat(tester);
      await tester.tap(find.byTooltip('Sprachnachricht aufnehmen'));
      await tester.pump();
      await tester.tap(find.byTooltip('Aufnahme verwerfen'));
      await tester.pump();

      expect(recorder.calls, <String>['start', 'cancel']);
      expect(shared(), isEmpty);
      expect(find.byTooltip('Sprachnachricht aufnehmen'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a refused microphone says how to allow it', (
      WidgetTester tester,
    ) async {
      recorder.error = const VoiceRecorderDenied();
      await pumpChat(tester);
      await tester.tap(find.byTooltip('Sprachnachricht aufnehmen'));
      await tester.pump();

      expect(
        find.text(
          'Kein Zugriff auf das Mikrofon. Erlaube ihn in den Einstellungen.',
        ),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a voice message plays in the chat', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 9,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'AUD_20261205_100000.m4a',
          file: const TalkSharedFile(
            name: 'AUD_20261205_100000.m4a',
            path: '/Talk/AUD_20261205_100000.m4a',
            mediaType: 'audio/mp4',
            sizeBytes: 3,
            isVoiceMessage: true,
          ),
        ),
      ];
      api.files['/Talk/AUD_20261205_100000.m4a'] = Uint8List.fromList(<int>[
        5,
        5,
        5,
      ]);
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));

      await tester.pump(); // the audio loads once its bubble is built
      // Like a messenger: the sender's picture (here their initials), the
      // length before playing, the running position while it plays.
      expect(find.text('DP'), findsOneWidget);
      expect(find.text('0:07'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      await tester.tap(find.byTooltip('Sprachnachricht abspielen'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(audio.played.single, <int>[5, 5, 5]);
      expect(find.byTooltip('Sprachnachricht anhalten'), findsOneWidget);
      audio.at = const Duration(seconds: 3);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('0:03'), findsOneWidget);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 3000);

      audio.end();
      await tester.pump();
      expect(find.byTooltip('Sprachnachricht abspielen'), findsOneWidget);
      expect(find.text('0:07'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      // The audio stays in memory for two minutes after it leaves.
      await tester.pump(const Duration(minutes: 3));
    });

    testWidgets('an audio file without the voice mark plays the same way', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 10,
          actorId: 'demo-user',
          authorName: 'Demo Ich',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'AUD_20261205_221914.m4a',
          isOwn: true,
          file: const TalkSharedFile(
            name: 'AUD_20261205_221914.m4a',
            path: '/Talk/AUD_20261205_221914.m4a',
            mediaType: 'audio/mp4',
            sizeBytes: 3,
          ),
        ),
      ];
      api.files['/Talk/AUD_20261205_221914.m4a'] = Uint8List.fromList(<int>[
        6,
        6,
        6,
      ]);
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));

      await tester.pump(); // the audio loads once its bubble is built
      expect(find.text('AUD_20261205_221914.m4a'), findsNothing);
      expect(find.text('DI'), findsOneWidget);
      expect(find.text('0:07'), findsOneWidget);
      await tester.tap(find.byTooltip('Audio abspielen'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(audio.played.single, <int>[6, 6, 6]);
      await tester.pumpWidget(const SizedBox());
      // The audio stays in memory for two minutes after it leaves.
      await tester.pump(const Duration(minutes: 3));
    });

    testWidgets('moving the track before playing starts from there', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 12,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'AUD_20261205_100000.m4a',
          file: const TalkSharedFile(
            name: 'AUD_20261205_100000.m4a',
            path: '/Talk/AUD_20261205_100000.m4a',
            mediaType: 'audio/mp4',
            sizeBytes: 3,
            isVoiceMessage: true,
          ),
        ),
      ];
      api.files['/Talk/AUD_20261205_100000.m4a'] = Uint8List.fromList(<int>[
        5,
        5,
        5,
      ]);
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(); // the audio loads once its bubble is built

      final Slider track = tester.widget<Slider>(find.byType(Slider));
      expect(track.onChanged, isNotNull);
      track.onChanged!(4000);
      track.onChangeEnd!(4000);
      await tester.pump();
      expect(find.text('0:04'), findsOneWidget);

      await tester.tap(find.byTooltip('Sprachnachricht abspielen'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(audio.played, hasLength(1));
      expect(audio.seeks, <Duration>[const Duration(seconds: 4)]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 3));
    });

    testWidgets('audio the device cannot play stays a file', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 11,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'demo.opus',
          file: const TalkSharedFile(
            name: 'demo.opus',
            path: '/Talk/demo.opus',
            mediaType: 'audio/ogg',
            sizeBytes: 3,
          ),
        ),
      ];
      api.files['/Talk/demo.opus'] = Uint8List.fromList(<int>[7, 7, 7]);
      audio.unplayable = true;
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));

      await tester.pump(); // the audio loads once its bubble is built
      expect(find.byTooltip('Audio abspielen'), findsNothing);
      expect(find.text('demo.opus'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      // The audio stays in memory for two minutes after it leaves.
      await tester.pump(const Duration(minutes: 3));
    });

    testWidgets('a group chat starts a poll from the plus menu', (
      WidgetTester tester,
    ) async {
      await pumpChat(tester);
      await choose(tester, 'Umfrage');
      await tester.pumpAndSettle();
      expect(find.text('Umfrage erstellen'), findsWidgets);

      await tester.enterText(
        find.widgetWithText(TextField, 'Frage'),
        'Demo: Wann treffen wir uns?',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Antwort 1'), 'Mo');
      await tester.enterText(find.widgetWithText(TextField, 'Antwort 2'), 'Di');
      await tester.tap(find.text('Antwort hinzufügen'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'Antwort 3'), 'Mi');
      await tester.ensureVisible(find.text('Mehrere Antworten erlauben'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mehrere Antworten erlauben'));
      await tester.pump();
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      final TalkPoll poll = api.polls.values.single;
      expect(poll.question, 'Demo: Wann treffen wir uns?');
      expect(poll.options, <String>['Mo', 'Di', 'Mi']);
      expect(poll.multipleChoice, isTrue);
      expect(poll.hiddenResults, isFalse);
      expect(find.byType(TalkChatScreen), findsOneWidget);
      expect(find.text('Frage'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a poll needs two answers', (WidgetTester tester) async {
      await pumpChat(tester);
      await choose(tester, 'Umfrage');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Frage'),
        'Demo: Frage',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Antwort 1'), 'Ja');
      await tester.ensureVisible(find.byType(FilledButton));
      expectFieldsSpaced(tester);
      await tester.tap(find.byType(FilledButton));
      await tester.pump();

      expect(find.text('Gib mindestens zwei Antworten an.'), findsOneWidget);
      expect(api.polls, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a direct chat offers no poll', (WidgetTester tester) async {
      api.own = <TalkRoom>[
        ...api.own,
        demoRoom('demodir1', 'Demo Person', type: TalkRoomType.oneToOne),
      ];
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demodir1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(); // the bars are measured, the list makes room
      await tester.tap(find.byTooltip('Anhang hinzufügen'));
      await tester.pumpAndSettle();
      expect(find.text('Fotos und Videos'), findsOneWidget);
      expect(find.text('Umfrage'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    TalkPoll demoPoll({String author = 'demo-other'}) => TalkPoll(
      id: 3,
      question: 'Demo: Wann treffen wir uns?',
      options: const <String>['Montag', 'Dienstag'],
      status: TalkPollStatus.open,
      hiddenResults: false,
      maxVotes: 1,
      votedSelf: const <int>{},
      authorType: 'users',
      authorId: author,
      authorName: 'Demo Person',
      isOwn: author == demoTalkCredential.userId,
    );

    Future<void> pumpPollChat(WidgetTester tester) async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 12,
          actorId: 'demo-other',
          authorName: 'Demo Person',
          timestamp: DateTime.utc(2026, 12, 5, 10),
          text: 'Demo: Wann treffen wir uns?',
          poll: const TalkPollRef(
            id: 3,
            question: 'Demo: Wann treffen wir uns?',
          ),
        ),
      ];
      await pumpChat(tester);
    }

    testWidgets('a poll in the chat can be voted on', (
      WidgetTester tester,
    ) async {
      api.polls[3] = demoPoll();
      await pumpPollChat(tester);

      expect(find.text('Demo: Wann treffen wir uns?'), findsOneWidget);
      await tester.tap(find.text('Umfrage öffnen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dienstag'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Abstimmen'));
      await tester.pumpAndSettle();

      expect(api.votes, <List<int>>[
        <int>[1],
      ]);
      expect(find.textContaining('1 Stimme'), findsOneWidget);
      expect(find.text('Stimme ändern'), findsOneWidget);
      expect(find.text('Umfrage beenden'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the author can end a poll', (WidgetTester tester) async {
      api.polls[3] = demoPoll(author: demoTalkCredential.userId);
      await pumpPollChat(tester);
      await tester.tap(find.text('Umfrage öffnen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Umfrage beenden'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Beenden'));
      await tester.pumpAndSettle();

      expect(api.calls, contains('closePoll:demober1:3'));
      expect(find.text('Beendet'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Abstimmen'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a removed attachment is not sent', (
      WidgetTester tester,
    ) async {
      attachments.files = <TalkAttachment>[_demoAttachment('demo-plan.pdf')];
      await pumpChat(tester);
      await choose(tester, 'Dateien');
      await tester.tap(find.byTooltip('demo-plan.pdf entfernen'));
      await tester.pump();
      expect(find.text('demo-plan.pdf'), findsNothing);

      // Nothing left to send: the camera takes the send arrow's place.
      expect(find.byTooltip('Senden'), findsNothing);
      expect(find.byTooltip('Foto aufnehmen'), findsOneWidget);
      expect(shared(), isEmpty);
      expect(api.calls.where((String c) => c.startsWith('send:')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a failed upload keeps it and the text for another try', (
      WidgetTester tester,
    ) async {
      attachments.files = <TalkAttachment>[_demoAttachment('demo-plan.pdf')];
      api.failOn = 'shareFile';
      await pumpChat(tester);
      await choose(tester, 'Dateien');
      await tester.enterText(find.byType(TextField), 'Demo-Text');
      await tester.tap(find.byTooltip('Senden'));
      await tester.pump(const Duration(seconds: 1));

      expect(shared(), hasLength(1));
      expect(find.text('demo-plan.pdf'), findsOneWidget);
      expect(find.text('Demo-Text'), findsOneWidget);
      expect(api.calls.where((String c) => c.startsWith('send:')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('messenger', () {
    TalkMessage other(int id, String text, {DateTime? at}) => TalkMessage(
      id: id,
      actorId: 'demo-other',
      authorName: 'Demo Person',
      timestamp: at ?? DateTime.now().subtract(const Duration(minutes: 5)),
      text: text,
      isReplyable: true,
    );

    TalkCapabilities withFeatures(Set<String> extra) => TalkCapabilities(
      features: <String>{...demoTalkCapabilities.features, ...extra},
    );

    Future<void> pumpChat(WidgetTester tester) async {
      await pumpScreen(
        tester,
        const TalkChatScreen(token: 'demober1'),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(); // the bars are measured, the list makes room
    }

    Future<void> doubleTap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('a double tap opens the reaction bar and reacts', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[other(7, 'Demo Hallo')];
      await pumpChat(tester);
      await doubleTap(tester, find.textContaining('Demo Hallo'));
      expect(find.byTooltip('Anderes Emoji wählen'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('👍'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.calls, contains('react:demober1:7:👍:true'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the plus takes any emoji from the keyboard', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[other(7, 'Demo Hallo')];
      await pumpChat(tester);
      await doubleTap(tester, find.textContaining('Demo Hallo'));
      await tester.tap(find.byTooltip('Anderes Emoji wählen'));
      await tester.pumpAndSettle();
      expect(find.text('Reaktion wählen'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'ab');
      await tester.pump();
      expect(find.text('Bitte genau ein Emoji eingeben.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '🦒');
      await tester.pumpAndSettle();
      expect(api.calls, contains('react:demober1:7:🦒:true'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a swipe to the right replies', (WidgetTester tester) async {
      api.chat = <TalkMessage>[other(7, 'Demo Frage')];
      await pumpChat(tester);
      await tester.drag(
        find.textContaining('Demo Frage'),
        const Offset(AppSizes.swipeToReply + 20, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Antwort an Demo Person'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('message info: from the options and by swiping left', (
      WidgetTester tester,
    ) async {
      final DateTime sent = DateTime(2026, 12, 6, 9, 30);
      api
        ..caps = withFeatures(<String>{'chat-read-status'})
        ..lastCommonRead = 8
        ..chat = <TalkMessage>[
          TalkMessage(
            id: 8,
            actorId: demoTalkCredential.userId,
            authorName: 'Demo Ich',
            timestamp: sent,
            text: 'Demo meins',
            isOwn: true,
            edited: true,
            editedAt: sent.add(const Duration(minutes: 4)),
            editedBy: 'Demo Ich',
          ),
        ];
      await pumpChat(tester);
      await tester.longPress(find.textContaining('Demo meins'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Info'));
      await tester.pumpAndSettle();
      expect(find.text('Nachrichteninfo'), findsOneWidget);
      expect(find.text('Sonntag, 6. Dezember 2026 09:30'), findsOneWidget);
      expect(find.text('Sonntag, 6. Dezember 2026 09:34'), findsOneWidget);
      // A group: Talk tells whether everyone has read it, nothing more.
      expect(find.text('Von allen gelesen'), findsOneWidget);
      expect(find.textContaining('Zustellbestätigung'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Nachrichteninfo'), findsNothing);

      await tester.drag(
        find.textContaining('Demo meins'),
        const Offset(-(AppSizes.swipeToReply + 20), 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nachrichteninfo'), findsOneWidget);
      expect(find.textContaining('Antwort an'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('others\' messages show no read state', (
      WidgetTester tester,
    ) async {
      api
        ..caps = withFeatures(<String>{'chat-read-status'})
        ..lastCommonRead = 9
        ..chat = <TalkMessage>[other(7, 'Demo Frage')];
      await pumpChat(tester);
      await tester.drag(
        find.textContaining('Demo Frage'),
        const Offset(-(AppSizes.swipeToReply + 20), 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nachrichteninfo'), findsOneWidget);
      expect(find.text('Lesestatus'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a long press on send offers sending silently', (
      WidgetTester tester,
    ) async {
      api.caps = withFeatures(<String>{'silent-send'});
      await pumpChat(tester);
      await tester.enterText(find.byType(TextField), 'Demo spät');
      await tester.pump();
      await tester.longPress(find.byTooltip('Senden'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lautlos senden'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.calls, contains('send:demober1:silent'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a reminder is set from the message actions', (
      WidgetTester tester,
    ) async {
      api
        ..caps = withFeatures(<String>{'remind-me-later'})
        ..chat = <TalkMessage>[other(7, 'Demo Abgabe')];
      await pumpChat(tester);
      await tester.longPress(find.textContaining('Demo Abgabe'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erinnern'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('reminder:demober1:7'));
      await tester.tap(find.text('Morgen'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.calls, contains('setReminder:demober1:7'));
      expect(api.reminders[7]?.hour, 8);
      expect(find.textContaining('Talk erinnert dich am'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('without the capability there is no reminder', (
      WidgetTester tester,
    ) async {
      api.chat = <TalkMessage>[other(7, 'Demo Abgabe')];
      await pumpChat(tester);
      await tester.longPress(find.textContaining('Demo Abgabe'));
      await tester.pumpAndSettle();
      expect(find.text('Erinnern'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('days, the unread mark and the read state are shown', (
      WidgetTester tester,
    ) async {
      final DateTime now = DateTime.now();
      api
        ..caps = withFeatures(<String>{'chat-read-status'})
        ..own = <TalkRoom>[
          demoRoom(
            'demober1',
            'Demo Laufgruppe Bernburg',
            unread: 1,
          ).copyWith(lastReadMessage: 8),
        ]
        ..lastCommonRead = 8
        ..chat = <TalkMessage>[
          other(7, 'Demo gestern', at: now.subtract(const Duration(days: 1))),
          TalkMessage(
            id: 8,
            actorId: demoTalkCredential.userId,
            authorName: 'Demo Ich',
            timestamp: now.subtract(const Duration(minutes: 2)),
            text: 'Demo meins',
            isOwn: true,
          ),
          other(9, 'Demo neu', at: now),
        ];
      await pumpChat(tester);
      expect(find.text('Gestern'), findsOneWidget);
      expect(find.text('Heute'), findsOneWidget);
      expect(find.text('Ungelesene Nachrichten'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Demo meins.*Von allen gelesen')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a timetable room code links to the campus map', (
      WidgetTester tester,
    ) async {
      chatRooms = RoomResolver.fromRooms(<Room>[
        const Room(
          roomKey: 'demo-ratke-216',
          roomNumber: '216',
          buildingKey: 'demo-ratke',
          buildingNumber: '23',
          buildingName: 'Demo-Gebäude',
          floorKey: 'demo-ratke-2',
          floorName: '2. Obergeschoss',
          roomType: RoomType.office,
          mapVersion: 'demo-1',
          sortOrder: 0,
        ),
      ]);
      api.chat = <TalkMessage>[other(7, 'Demo Treffen in K023-216')];
      await pumpChat(tester);
      expect(find.byIcon(AppIcons.place_outlined), findsOneWidget);
      final SemanticsHandle semantics = tester.ensureSemantics();
      final SemanticsNode node = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Demo Treffen in K023-216')),
      );
      expect(node.getSemanticsData().customSemanticsActionIds, isNotEmpty);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a long press on a reaction shows who reacted', (
      WidgetTester tester,
    ) async {
      api
        ..chat = <TalkMessage>[
          TalkMessage(
            id: 7,
            actorId: 'demo-other',
            authorName: 'Demo Person',
            timestamp: DateTime.now(),
            text: 'Demo Party',
            reactions: const <String, int>{'🎉': 2},
            ownReactions: const <String>{'🎉'},
          ),
        ]
        ..reactors = <String, List<TalkReactor>>{
          '🎉': const <TalkReactor>[
            TalkReactor(actorId: 'demo', displayName: 'Demo', isSelf: true),
            TalkReactor(actorId: 'demo-b', displayName: 'Demo Bernd'),
          ],
        };
      await pumpChat(tester);
      await tester.longPress(
        find.bySemanticsLabel('Reaktion 🎉, 2, auch von dir'),
      );
      await tester.pumpAndSettle();
      expect(api.calls, contains('reactions:demober1:7'));
      expect(find.text('Demo Bernd'), findsOneWidget);
      expect(find.text('Du'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('chat info', () {
    Future<void> openInfo(
      WidgetTester tester,
      String token,
      String name,
    ) async {
      await pumpScreen(
        tester,
        TalkChatScreen(token: token),
        overrides: overrides(),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(name).first);
      await tester.pumpAndSettle();
    }

    const List<TalkParticipant> demoPeople = <TalkParticipant>[
      TalkParticipant(
        attendeeId: 1,
        actorType: 'users',
        actorId: 'demo-friend',
        displayName: 'Demo Friend',
        participantType: 1,
      ),
      TalkParticipant(
        attendeeId: 2,
        actorType: 'users',
        actorId: 'demo-member',
        displayName: 'Demo Member',
        participantType: 3,
      ),
    ];

    testWidgets('the header opens the group info with members', (
      WidgetTester tester,
    ) async {
      api.people = demoPeople;
      await openInfo(tester, 'demober1', 'Demo Laufgruppe Bernburg');

      expect(find.text('Gruppeninfo'), findsOneWidget);
      expect(find.text('Demo.'), findsOneWidget);
      expect(find.textContaining('Standort:'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Demo Member'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2 Mitglieder'), findsOneWidget);
      expect(find.text('Demo Friend'), findsOneWidget);
      expect(find.text('Moderation'), findsOneWidget);
      // Only moderators change picture and description.
      expect(find.text('Gruppenbild ändern'), findsNothing);
      expect(find.text('Beschreibung bearbeiten'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('settings in the info change the chat', (
      WidgetTester tester,
    ) async {
      await openInfo(tester, 'demober1', 'Demo Laufgruppe Bernburg');
      await tester.tap(find.text('Favorit'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('favorite:demober1:true'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a moderator changes picture and description', (
      WidgetTester tester,
    ) async {
      api
        ..caps = TalkCapabilities(
          features: <String>{...demoTalkCapabilities.features, 'avatar'},
        )
        ..own = <TalkRoom>[
          demoRoom(
            'demober1',
            'Demo Laufgruppe Bernburg',
            description: 'Demo.\n\nStandort: Bernburg\nKategorie: Freizeit',
            participantType: 1,
          ),
        ];
      picker.next = _demoPng;
      await openInfo(tester, 'demober1', 'Demo Laufgruppe Bernburg');

      await tester.tap(find.text('Gruppenbild ändern'));
      await tester.pumpAndSettle();
      expect(api.calls, contains('setAvatar:demober1'));

      await tester.tap(find.text('Beschreibung bearbeiten'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Neu',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Speichern'));
      await tester.pumpAndSettle();
      expect(
        api.descriptions['demober1'],
        'Neu\n\nStandort: Bernburg\nKategorie: Freizeit',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a direct chat shows the status of the person', (
      WidgetTester tester,
    ) async {
      api.own = <TalkRoom>[
        ...api.own,
        demoRoom(
          'demodir1',
          'Demo Person',
          type: TalkRoomType.oneToOne,
          peerStatus: const TalkUserStatus(
            presence: TalkPresence.dnd,
            icon: '🎧',
            message: 'Demo: Konzentriert',
          ),
        ),
      ];
      await openInfo(tester, 'demodir1', 'Demo Person');

      expect(find.text('🎧 Demo: Konzentriert · Nicht stören'), findsOneWidget);
      // The mark on the picture says it in words as well.
      expect(find.bySemanticsLabel('Nicht stören'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a direct chat shows the person, without members', (
      WidgetTester tester,
    ) async {
      api.own = <TalkRoom>[
        ...api.own,
        demoRoom('demodir1', 'Demo Person', type: TalkRoomType.oneToOne),
      ];
      await openInfo(tester, 'demodir1', 'Demo Person');

      expect(find.text('Kontaktinfo'), findsOneWidget);
      expect(find.text('Direktchat'), findsOneWidget);
      expect(find.textContaining('Mitglied'), findsNothing);
      expect(find.text('Favorit'), findsOneWidget);
      expect(find.text('Chat verlassen'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('moderator sheet', () {
    testWidgets('names the new group inside the sheet, not in a snack bar', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => showCommunityModeratorSheet(
                context,
                'demober1',
                created: 'Demo-Gruppe wurde erstellt.',
              ),
              child: const Text('open'),
            ),
          ),
        ),
        overrides: overrides(),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      final Finder notice = find.text('Demo-Gruppe wurde erstellt.');
      expect(notice, findsOneWidget);
      expect(
        find.ancestor(of: notice, matching: find.byType(BottomSheet)),
        findsOneWidget,
      );
      expect(find.text('Später'), findsOneWidget);
    });

    // Search hits filled the sheet's fixed column past the room the keyboard
    // left, and Flutter drew its yellow-and-black overflow tape over it.
    for (final _KeyboardViewport viewport in _keyboardViewports) {
      testWidgets('search hits never overflow the sheet: ${viewport.name}', (
        WidgetTester tester,
      ) async {
        viewport.apply(tester);
        api.users = _demoSearchHits;
        await pumpScreen(
          tester,
          Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () => showCommunityModeratorSheet(
                  context,
                  'demober1',
                  created: 'Demo-Gruppe wurde erstellt.',
                ),
                child: const Text('open'),
              ),
            ),
          ),
          overrides: overrides(),
          textScaler: viewport.textScaler,
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Demo');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        _expectAboveKeyboard(tester, viewport, find.byType(TextField));

        // Every hit and the way out stay reachable by scrolling the sheet.
        await tester.ensureVisible(find.text('Später'));
        await tester.pumpAndSettle();
        _expectAboveKeyboard(tester, viewport, find.text('Später'));
        await tester.ensureVisible(find.text('Demo Person 6'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Demo Person 6'));
        await tester.pumpAndSettle();
        expect(api.calls, contains('addParticipant:demober1:demo-person-6'));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('person search', () {
    for (final _KeyboardViewport viewport in _keyboardViewports) {
      testWidgets('search hits never overflow the sheet: ${viewport.name}', (
        WidgetTester tester,
      ) async {
        viewport.apply(tester);
        api.users = _demoSearchHits;
        await pumpScreen(
          tester,
          Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () => showPersonSearch(context),
                child: const Text('open'),
              ),
            ),
          ),
          overrides: overrides(),
          textScaler: viewport.textScaler,
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Demo');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        _expectAboveKeyboard(tester, viewport, find.byType(TextField));
        await tester.ensureVisible(find.text('Demo Person 6'));
        await tester.pumpAndSettle();
        _expectAboveKeyboard(tester, viewport, find.text('Demo Person 6'));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('create form', () {
    Finder createButton() => find.widgetWithText(FilledButton, 'Erstellen');

    testWidgets('an optional group picture can be chosen and dropped', (
      WidgetTester tester,
    ) async {
      api.caps = TalkCapabilities(
        features: <String>{...demoTalkCapabilities.features, 'avatar'},
      );
      picker.next = _demoPng;
      await pumpScreen(
        tester,
        const CommunityGroupFormScreen(),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gruppenbild (optional)'), findsOneWidget);
      await tester.tap(find.text('Bild auswählen'));
      await tester.pumpAndSettle();
      expect(find.text('Gruppenbild ändern'), findsOneWidget);
      final SemanticsHandle semantics = tester.ensureSemantics();
      await tester.pump();
      expect(find.bySemanticsLabel('Gruppenbild ausgewählt'), findsOneWidget);
      semantics.dispose();
      await tester.tap(find.text('Gruppenbild entfernen'));
      await tester.pumpAndSettle();
      expect(find.text('Bild auswählen'), findsOneWidget);
    });

    testWidgets('without group pictures the form offers none', (
      WidgetTester tester,
    ) async {
      await pumpScreen(
        tester,
        const CommunityGroupFormScreen(),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Gruppenbild (optional)'), findsNothing);
    });

    testWidgets('the form opens without categories from the Campus API', (
      WidgetTester tester,
    ) async {
      // The categories endpoint answered 404 on a backend without the
      // community module; the form showed only an error and no way on.
      await pumpScreen(
        tester,
        const CommunityGroupFormScreen(),
        overrides: overrides(categoriesMissing: true),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Das hat nicht geklappt. Versuche es erneut.'),
        findsNothing,
      );
      expect(find.text('Name der Gruppe'), findsOneWidget);
    });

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
      expectFieldsSpaced(tester);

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

/// Demo people a person search finds: more than fit beside a keyboard.
final List<TalkUserSuggestion> _demoSearchHits = <TalkUserSuggestion>[
  for (int i = 1; i <= 6; i++)
    TalkUserSuggestion(id: 'demo-person-$i', label: 'Demo Person $i'),
];

/// A screen with the keyboard open, in logical pixels.
class _KeyboardViewport {
  const _KeyboardViewport(
    this.name,
    this.size,
    this.keyboard, {
    this.textScaler = TextScaler.noScaling,
  });

  final String name;
  final Size size;
  final double keyboard;
  final TextScaler textScaler;

  double get keyboardTop => size.height - keyboard;

  void apply(WidgetTester tester) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
  }
}

const List<_KeyboardViewport> _keyboardViewports = <_KeyboardViewport>[
  _KeyboardViewport('phone with keyboard', Size(390, 844), 336),
  _KeyboardViewport(
    'small phone, large keyboard, 200 % text',
    Size(320, 568),
    300,
    textScaler: TextScaler.linear(2),
  ),
];

void _expectAboveKeyboard(
  WidgetTester tester,
  _KeyboardViewport viewport,
  Finder finder,
) {
  final Rect rect = tester.getRect(finder);
  expect(rect.top, greaterThanOrEqualTo(0), reason: 'under the top edge');
  expect(
    rect.bottom,
    lessThanOrEqualTo(viewport.keyboardTop + 0.5),
    reason: 'behind the keyboard',
  );
}

/// Returns [next] as the chosen picture; `null` is a cancelled picker.
class _FakePicturePicker implements GroupPicturePicker {
  Uint8List? next;

  @override
  Future<Uint8List?> pickGroupPicture() async => next;
}

TalkAttachment _demoAttachment(String name) => TalkAttachment(
  file: TalkUploadFile(
    filename: name,
    mediaType: name.endsWith('.pdf') ? 'application/pdf' : 'image/jpeg',
    length: 4,
    openRead: () => Stream<Uint8List>.value(Uint8List(4)),
  ),
  localPath: '/demo/$name',
);

/// Says which demo paths carry a location; "removes" it by returning
/// [stripped].
class _FakePhotoLocation implements PhotoLocationTool {
  Set<String> located = <String>{};
  Uint8List stripped = Uint8List.fromList(<int>[1, 2, 3]);
  Object? error;
  final List<String> calls = <String>[];

  @override
  Future<bool> hasLocation(String path) async {
    calls.add('has:$path');
    return located.contains(path);
  }

  @override
  Future<Uint8List> withoutLocation(String path) async {
    calls.add('strip:$path');
    if (error case final Object e) throw e;
    return stripped;
  }
}

/// Returns the demo attachments set for each source; records what was asked.
class _FakeAttachmentPicker implements TalkAttachmentPicker {
  List<TalkAttachment> media = const <TalkAttachment>[];
  List<TalkAttachment> files = const <TalkAttachment>[];
  TalkAttachment? photo;
  Object? cameraError;

  /// What the camera screen ends with; by default the [photo], if any.
  ChatCameraResult? cameraResult;
  final List<String> asked = <String>[];

  Future<ChatCameraResult?> openCamera(BuildContext context) async {
    asked.add('camera');
    if (cameraError case final Object error) throw error;
    return cameraResult ??
        (photo == null ? null : ChatCameraShot(XFile('demo-shot.jpg')));
  }

  @override
  Future<TalkAttachment> photoFrom(XFile shot) async {
    asked.add('shot:${shot.name}');
    return photo!;
  }

  @override
  Future<List<TalkAttachment>> pickMedia() async {
    asked.add('media');
    return media;
  }

  @override
  Future<List<TalkAttachment>> pickFiles() async {
    asked.add('files');
    return files;
  }
}

/// A valid 1×1 PNG, so the avatar decodes in widget tests.
final Uint8List _demoPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// Records nothing; hands out a demo recording of three bytes.
class _FakeVoiceRecorder implements VoiceRecorder {
  Object? error;
  final List<String> calls = <String>[];

  @override
  Future<void> start() async {
    calls.add('start');
    if (error case final Object e) throw e;
  }

  @override
  Future<VoiceRecording> stop() async {
    calls.add('stop');
    return VoiceRecording(
      duration: const Duration(seconds: 3),
      length: 3,
      openRead: () =>
          Stream<Uint8List>.value(Uint8List.fromList(<int>[7, 7, 7])),
      discard: () async => calls.add('discard'),
    );
  }

  @override
  Future<void> cancel() async => calls.add('cancel');
}

/// Remembers what it was asked to play; [end] ends the playback.
class _FakeAudio implements AudioPlayback {
  final List<Uint8List> played = <Uint8List>[];
  final StreamController<void> _finished = StreamController<void>.broadcast();

  void end() => _finished.add(null);

  @override
  Stream<void> get finished => _finished.stream;

  /// What [position] reports; [probe] fails when [unplayable].
  Duration at = Duration.zero;
  bool unplayable = false;
  final List<Duration> seeks = <Duration>[];

  @override
  Future<void> play(Uint8List bytes) async => played.add(bytes);

  @override
  Future<Duration> probe(Uint8List bytes) async {
    if (unplayable) throw StateError('demo: not playable');
    return const Duration(seconds: 7);
  }

  @override
  Future<Duration> position() async => at;

  @override
  Future<void> seek(Duration to) async => seeks.add(to);

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {}
}
