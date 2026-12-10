// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:campus_koethen/core/cache/cache_providers.dart';
import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/features/community/application/community_controllers.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/application/talk_chat_controller.dart';
import 'package:campus_koethen/features/community/application/talk_chat_memory.dart';
import 'package:campus_koethen/features/community/application/talk_message_search.dart';
import 'package:campus_koethen/features/community/domain/community_directory.dart';
import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:campus_koethen/features/community/domain/community_tags.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_poll.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_tags.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';

// Demo data only.

FakeHttpAdapter _campusApi() => FakeHttpAdapter((RequestOptions o) {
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
    _ => FakeHttpResponse(envelope(null)),
  };
});

void main() {
  late InMemoryNextcloudCredentialStore credentials;
  late InMemoryTalkLocalStore local;
  late FakeTalkApi api;

  setUp(() {
    credentials = InMemoryNextcloudCredentialStore()
      ..value = demoTalkCredential;
    local = InMemoryTalkLocalStore();
    api = FakeTalkApi();
  });

  ProviderContainer container() {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        talkCredentialStoreProvider.overrideWithValue(credentials),
        talkLocalStoreProvider.overrideWithValue(local),
        talkPhotoStoreProvider.overrideWithValue(InMemoryTalkPhotoStore()),
        talkApiProvider.overrideWithValue(api),
        apiClientProvider.overrideWithValue(fakeApiClient(_campusApi())),
        contentCacheProvider.overrideWithValue(MemoryContentCache()),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('Campus API boundary', () {
    test('nothing of Talk reaches the Campus API', () async {
      api.own = <TalkRoom>[
        demoRoom('demo0001', 'Demo Geheimgruppe', description: 'Demo privat'),
      ];
      api.listed = <TalkRoom>[demoRoom('demo0002', 'Demo Offen')];
      final FakeHttpAdapter campus = _campusApi();
      final ProviderContainer c = ProviderContainer(
        overrides: [
          talkCredentialStoreProvider.overrideWithValue(credentials),
          talkLocalStoreProvider.overrideWithValue(local),
          talkPhotoStoreProvider.overrideWithValue(InMemoryTalkPhotoStore()),
          talkApiProvider.overrideWithValue(api),
          apiClientProvider.overrideWithValue(fakeApiClient(campus)),
          contentCacheProvider.overrideWithValue(MemoryContentCache()),
        ],
      );
      addTearDown(c.dispose);
      await c.read(communityDirectoryProvider.future);
      await c.read(communityGuidelinesProvider('de').future);

      expect(campus.requests, isNotEmpty);
      for (final RequestOptions o in campus.requests) {
        expect(o.method, 'GET', reason: o.path);
        expect(o.data, isNull, reason: o.path);
        expect(
          o.queryParameters.keys.toSet().difference(<String>{'locale'}),
          isEmpty,
          reason: o.path,
        );
        final String sent = '${o.uri} ${o.headers}';
        for (final String secret in <String>[
          demoTalkCredential.appPassword,
          demoTalkCredential.loginName,
          demoTalkCredential.userId,
          'demo0001',
          'demo0002',
          'Geheimgruppe',
          'Demo Offen',
        ]) {
          expect(sent, isNot(contains(secret)), reason: o.path);
        }
      }
    });
  });

  group('my chats', () {
    test('loads rooms from Talk and caches them encrypted', () async {
      api.own = <TalkRoom>[demoRoom('demo0001', 'Demo A', unread: 2)];
      final ProviderContainer c = container();
      final TalkRoomsState state = await c.read(
        talkRoomsControllerProvider.future,
      );
      expect(state.rooms.single.unreadMessages, 2);
      expect(state.fromCache, isFalse);
      expect(local.rooms?.single.token, 'demo0001');
    });

    test('falls back to the cache when Talk is unreachable', () async {
      local.rooms = <TalkRoom>[demoRoom('demo0001', 'Demo A')];
      api.error = const TalkFailure(TalkFailureKind.networkUnavailable);
      final ProviderContainer c = container();
      final TalkRoomsState state = await c.read(
        talkRoomsControllerProvider.future,
      );
      expect(state.fromCache, isTrue);
      expect(state.rooms.single.displayName, 'Demo A');
    });

    test('without login the list reports notConnected', () async {
      credentials.value = null;
      final ProviderContainer c = container();
      await expectLater(
        c.read(talkRoomsControllerProvider.future),
        throwsA(const TalkFailure(TalkFailureKind.notConnected)),
      );
      expect(api.calls, isEmpty);
    });

    test('leaving removes the room and its section', () async {
      api.tagList = <TalkTag>[
        ...api.tagList,
        const TalkTag(id: '100', name: 'Demo Studium', sortOrder: 1),
      ];
      api.own = <TalkRoom>[
        demoRoom('demo0001', 'Demo A').copyWith(tagIds: <String>['100']),
      ];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      await c.read(chatFoldersControllerProvider.future);
      expect(c.read(chatFoldersProvider).value?.foldersOf('demo0001'), <String>[
        '100',
      ]);
      await c.read(talkRoomsControllerProvider.notifier).leave('demo0001');
      expect(api.calls, contains('leave:demo0001'));
      expect(c.read(talkRoomsControllerProvider).value?.rooms, isEmpty);
      expect(c.read(chatFoldersProvider).value?.assignments, isEmpty);
    });

    test('deleting removes the group and its cache', () async {
      api.own = <TalkRoom>[
        demoRoom('demo0001', 'Demo A', canDelete: true),
        demoRoom('demo0002', 'Demo B'),
      ];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      await c.read(talkRoomsControllerProvider.notifier).delete('demo0001');
      expect(api.calls, contains('delete-room:demo0001'));
      expect(
        c.read(talkRoomsControllerProvider).value?.rooms.map((r) => r.token),
        <String>['demo0002'],
      );
      expect(local.rooms?.map((TalkRoom r) => r.token), <String>['demo0002']);
    });

    test('a refused deletion keeps the group', () async {
      api.own = <TalkRoom>[demoRoom('demo0001', 'Demo A', canDelete: true)];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      api.error = const TalkFailure(TalkFailureKind.permissionDenied);
      await expectLater(
        c.read(talkRoomsControllerProvider.notifier).delete('demo0001'),
        throwsA(const TalkFailure(TalkFailureKind.permissionDenied)),
      );
      expect(c.read(talkRoomsControllerProvider).value?.rooms, hasLength(1));
    });

    test('starting a direct chat adds it to the list once', () async {
      api.own = <TalkRoom>[demoRoom('demo0001', 'Demo A')];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      final TalkRoomsController rooms = c.read(
        talkRoomsControllerProvider.notifier,
      );
      final TalkRoom first = await rooms.startDirectChat('demo-person');
      expect(first.type, TalkRoomType.oneToOne);
      expect(api.calls, contains('createOneToOne:demo-person'));
      // Talk answers the same room again for an existing chat.
      await rooms.startDirectChat('demo-person');
      final List<TalkRoom> list = c
          .read(talkRoomsControllerProvider)
          .value!
          .rooms;
      expect(list.where((TalkRoom r) => r.token == first.token), hasLength(1));
      expect(local.rooms!.map((TalkRoom r) => r.token), contains(first.token));
    });

    test(
      'a direct chat started before the list arrived keeps the cached chats',
      () async {
        // E.g. from a scanned contact card, with the chat list never opened.
        final _SlowRoomsApi slow = _SlowRoomsApi();
        api = slow;
        api.own = <TalkRoom>[
          demoRoom('demo0001', 'Demo A'),
          demoRoom('demo0002', 'Demo B'),
        ];
        local.rooms = api.own;
        final ProviderContainer c = container();
        final TalkRoom room = await c
            .read(talkRoomsControllerProvider.notifier)
            .startDirectChat('demo-person');

        expect(local.rooms?.map((TalkRoom r) => r.token), <String>[
          'demo0001',
          'demo0002',
        ]);

        slow.release.complete();
        final TalkRoomsState state = await c.read(
          talkRoomsControllerProvider.future,
        );
        expect(
          state.rooms.map((TalkRoom r) => r.token),
          containsAll(<String>['demo0001', 'demo0002', room.token]),
        );
      },
    );

    test('leaving before the list arrived keeps the cached chats', () async {
      final _SlowRoomsApi slow = _SlowRoomsApi();
      api = slow;
      api.own = <TalkRoom>[
        demoRoom('demo0001', 'Demo A'),
        demoRoom('demo0002', 'Demo B'),
      ];
      local.rooms = api.own;
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.notifier).leave('demo0001');

      expect(local.rooms?.map((TalkRoom r) => r.token), <String>[
        'demo0001',
        'demo0002',
      ]);

      slow.release.complete();
      final TalkRoomsState state = await c.read(
        talkRoomsControllerProvider.future,
      );
      expect(state.rooms.map((TalkRoom r) => r.token), <String>['demo0002']);
    });

    test('a new group picture updates the room and its image', () async {
      api.own = <TalkRoom>[demoRoom('demo0001', 'Demo A', participantType: 1)];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      final Uint8List picture = Uint8List.fromList(<int>[1, 2, 3]);
      await c
          .read(talkRoomsControllerProvider.notifier)
          .setAvatar('demo0001', picture);
      final TalkRoom room = c
          .read(talkRoomsControllerProvider)
          .value!
          .rooms
          .single;
      expect(api.calls, contains('setAvatar:demo0001'));
      expect(room.isCustomAvatar, isTrue);
      expect(
        await c.read(
          talkAvatarProvider((token: room.token, version: room.avatarVersion!))
              .future,
        ),
        picture,
      );
    });

    test('removing the group picture clears the flag', () async {
      api.own = <TalkRoom>[demoRoom('demo0001', 'Demo A', participantType: 1)];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      final TalkRoomsController rooms = c.read(
        talkRoomsControllerProvider.notifier,
      );
      await rooms.setAvatar('demo0001', Uint8List.fromList(<int>[1]));
      await rooms.removeAvatar('demo0001');
      expect(api.calls, contains('deleteAvatar:demo0001'));
      expect(
        c.read(talkRoomsControllerProvider).value!.rooms.single.isCustomAvatar,
        isFalse,
      );
    });

    test('a picture that cannot be loaded shows no image', () async {
      final ProviderContainer c = container();
      api.error = const TalkFailure(TalkFailureKind.networkUnavailable);
      expect(
        await c.read(
          talkAvatarProvider((token: 'demo0001', version: 'v1')).future,
        ),
        isNull,
      );
    });

    test('favourite and notification level update the room', () async {
      api.own = <TalkRoom>[demoRoom('demo0001', 'Demo A')];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      final TalkRoomsController rooms = c.read(
        talkRoomsControllerProvider.notifier,
      );
      await rooms.setFavorite('demo0001', true);
      await rooms.setNotificationLevel('demo0001', TalkNotificationLevel.never);
      final TalkRoom room = c
          .read(talkRoomsControllerProvider)
          .value!
          .rooms
          .single;
      expect(room.isFavorite, isTrue);
      expect(room.notificationLevel, TalkNotificationLevel.never);
    });
  });

  group('sections as Talk tags', () {
    ChatFolders folders(ProviderContainer c) =>
        c.read(chatFoldersProvider).value!;

    Future<ProviderContainer> ready() async {
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      await c.read(chatFoldersControllerProvider.future);
      return c;
    }

    setUp(() {
      api.own = <TalkRoom>[
        demoRoom('demo0001', 'Demo A'),
        demoRoom('demo0002', 'Demo B'),
        demoRoom('demo0003', 'Demo C'),
      ];
    });

    test('are created and assigned in Talk and kept for offline', () async {
      final ProviderContainer c = await ready();
      final ChatFoldersController sections = c.read(
        chatFoldersControllerProvider.notifier,
      );
      final String id = await sections.create('  Demo   Studium ');
      expect(api.calls, contains('createTag:Demo Studium'));
      await sections.add('demo0001', id);
      expect(api.calls, contains('setRoomTags:demo0001:$id'));
      expect(folders(c).foldersOf('demo0001'), <String>[id]);
      expect(local.tags?.map((TalkTag t) => t.name), contains('Demo Studium'));
      expect(
        local.rooms?.firstWhere((r) => r.token == 'demo0001').tagIds,
        <String>[id],
      );
      // Talk keeps "other" behind the new tag.
      expect(folders(c).folders.last.kind, TalkTagKind.other);
    });

    test('a taken name is refused before Talk is asked', () async {
      final ProviderContainer c = await ready();
      final ChatFoldersController sections = c.read(
        chatFoldersControllerProvider.notifier,
      );
      await sections.create('Demo Studium');
      api.calls.clear();
      await expectLater(
        sections.create('demo studium'),
        throwsA(isA<ChatFolderException>()),
      );
      expect(api.calls, isEmpty);
    });

    test('a section collects several chats and releases others', () async {
      final ProviderContainer c = await ready();
      final ChatFoldersController sections = c.read(
        chatFoldersControllerProvider.notifier,
      );
      final String id = await sections.create('Demo Studium');
      await sections.add('demo0003', id);
      await sections.setChats(id, <String>{'demo0001', 'demo0002'});
      expect(folders(c).foldersOf('demo0001'), <String>[id]);
      expect(folders(c).foldersOf('demo0002'), <String>[id]);
      expect(folders(c).foldersOf('demo0003'), isEmpty);
    });

    test('collapsing, moving, renaming and deleting go to Talk', () async {
      final ProviderContainer c = await ready();
      final ChatFoldersController sections = c.read(
        chatFoldersControllerProvider.notifier,
      );
      final String a = await sections.create('Demo A');
      final String b = await sections.create('Demo B');
      await sections.add('demo0001', a);

      await sections.toggleCollapsed(a);
      expect(api.calls, contains('setTagCollapsed:$a:true'));
      expect(folders(c).isCollapsed(a), isTrue);

      await sections.move(b, up: true);
      expect(api.calls, contains('reorderTags:1,$b,$a,2'));
      expect(folders(c).custom.map((ChatFolder f) => f.id), <String>[b, a]);

      await sections.rename(a, 'Demo Neu');
      expect(api.calls, contains('renameTag:$a:Demo Neu'));
      expect(folders(c).folder(a)?.name, 'Demo Neu');

      await sections.delete(a);
      expect(api.calls, contains('deleteTag:$a'));
      expect(folders(c).folder(a), isNull);
      expect(folders(c).foldersOf('demo0001'), isEmpty);
    });

    test('a whole new order goes to Talk, unused tags included', () async {
      final ProviderContainer c = await ready();
      final ChatFoldersController sections = c.read(
        chatFoldersControllerProvider.notifier,
      );
      final String a = await sections.create('Demo A');
      final String b = await sections.create('Demo B');
      // Neither holds a chat; both keep their place for later.
      await sections.reorder(<String>['2', b, '1', a]);
      expect(api.calls, contains('reorderTags:2,$b,1,$a'));
      expect(folders(c).folders.map((ChatFolder f) => f.id), <String>[
        '2',
        b,
        '1',
        a,
      ]);
      // An order that leaves a tag out or adds one is not sent.
      api.calls.clear();
      for (final List<String> bad in <List<String>>[
        <String>['2', b, '1'],
        <String>['2', b, '1', a, '999'],
      ]) {
        await expectLater(sections.reorder(bad), throwsArgumentError);
      }
      expect(api.calls, isEmpty);
    });

    test('collapsing everything includes the built-in sections', () async {
      final ProviderContainer c = await ready();
      final ChatFoldersController sections = c.read(
        chatFoldersControllerProvider.notifier,
      );
      final String a = await sections.create('Demo A');
      await sections.setAllCollapsed(true);
      expect(folders(c).collapsed, <String>{'1', a, '2'});
      await sections.setAllCollapsed(false);
      expect(folders(c).collapsed, isEmpty);
    });

    test('a refused collapse is undone', () async {
      final ProviderContainer c = await ready();
      final ChatFoldersController sections = c.read(
        chatFoldersControllerProvider.notifier,
      );
      final String a = await sections.create('Demo A');
      api.failOn = 'setTagCollapsed';
      await expectLater(sections.toggleCollapsed(a), throwsA(anything));
      expect(folders(c).isCollapsed(a), isFalse);
    });

    test('offline the last tags are shown', () async {
      local.tags = const <TalkTag>[
        TalkTag(id: '100', name: 'Demo Gespeichert', sortOrder: 1),
      ];
      api.error = const TalkFailure(TalkFailureKind.networkUnavailable);
      final ProviderContainer c = container();
      await c.read(chatFoldersControllerProvider.future);
      expect(folders(c).custom.map((ChatFolder f) => f.name), <String>[
        'Demo Gespeichert',
      ]);
    });

    test('without the Talk feature there are no sections', () async {
      api.caps = TalkCapabilities(
        features: demoTalkCapabilities.features.difference(<String>{
          'conversation-tags',
        }),
      );
      final ProviderContainer c = await ready();
      expect(folders(c).available, isFalse);
      expect(api.calls, isNot(contains('tags')));
    });
  });

  group('moving the old local sections to Talk', () {
    LocalChatSections old() => LocalChatSections.fromJson(<String, Object?>{
      'v': 2,
      'folders': <Object?>[
        <String, Object?>{'id': 'a', 'name': 'Demo Studium'},
        <String, Object?>{'id': 'b', 'name': 'Demo Freizeit'},
      ],
      'assignments': <String, Object?>{
        'demo0001': <Object?>['a', 'b'],
        'demo0002': <Object?>['b'],
        'gone0001': <Object?>['a'],
      },
      'collapsed': <Object?>['b', ''],
    })!;

    setUp(() {
      // One tag of that name exists already (made in Talk on the web).
      api.tagList = <TalkTag>[
        ...api.tagList,
        const TalkTag(id: '50', name: 'demo studium', sortOrder: 1),
      ];
      api.own = <TalkRoom>[
        demoRoom('demo0001', 'Demo A').copyWith(tagIds: <String>['50']),
        demoRoom('demo0002', 'Demo B'),
      ];
      local.localSections = old();
    });

    test('reuses tags by name, merges chats, then forgets them', () async {
      final ProviderContainer c = container();
      await c.read(chatFoldersControllerProvider.future);
      final ChatFolders folders = c.read(chatFoldersProvider).value!;

      expect(api.calls, isNot(contains('createTag:Demo Studium')));
      expect(api.calls, contains('createTag:Demo Freizeit'));
      final String freizeit = folders.custom
          .firstWhere((ChatFolder f) => f.name == 'Demo Freizeit')
          .id;
      expect(api.calls, contains('setRoomTags:demo0001:50,$freizeit'));
      expect(api.calls, contains('setRoomTags:demo0002:$freizeit'));
      expect(api.calls.where((String x) => x.contains('gone0001')), isEmpty);
      expect(folders.isCollapsed(freizeit), isTrue);
      expect(folders.isCollapsed('2'), isTrue);
      expect(folders.isCollapsed('50'), isFalse);
      expect(local.localSections, isNull);
    });

    test('a failed move keeps them for the next start', () async {
      api.failOn = 'setRoomTags';
      final ProviderContainer c = container();
      await c.read(chatFoldersControllerProvider.future);
      expect(local.localSections, isNotNull);

      api.failOn = null;
      final ProviderContainer again = container();
      await again.read(chatFoldersControllerProvider.future);
      expect(local.localSections, isNull);
      // The tag made in the first attempt is reused, not made twice.
      expect(
        api.tagList.where((TalkTag t) => t.name == 'Demo Freizeit'),
        hasLength(1),
      );
    });

    test('with only cached chats nothing is moved yet', () async {
      local.rooms = api.own;
      api.failOn = 'rooms';
      final ProviderContainer c = container();
      await c.read(chatFoldersControllerProvider.future);
      expect(api.calls, isNot(contains(startsWith('setRoomTags'))));
      expect(local.localSections, isNotNull);
    });
  });

  group('directory', () {
    test('combines listed and own groups and marks membership', () async {
      api.listed = <TalkRoom>[
        demoRoom('demo0002', 'Schach', description: 'Standort: Köthen'),
        demoRoom('demo0003', 'Ohne Tags'),
      ];
      api.own = <TalkRoom>[
        demoRoom('demorec1', 'Lounge'),
        demoRoom('demo0004', 'Linux', description: 'Standort: Bernburg'),
      ];
      final ProviderContainer c = container();
      final CommunityDirectoryData data = await c.read(
        communityDirectoryProvider.future,
      );
      final Map<String, CommunityDirectoryEntry> byToken =
          <String, CommunityDirectoryEntry>{
            for (final CommunityDirectoryEntry e in data.entries)
              e.room.token: e,
          };
      expect(
        byToken.keys,
        unorderedEquals(<String>['demorec1', 'demo0002', 'demo0004']),
      );
      expect(byToken['demorec1']!.isRecommended, isTrue);
      expect(byToken['demorec1']!.isMember, isTrue);
      expect(byToken['demo0002']!.isMember, isFalse);
      expect(data.entries.first.room.token, 'demorec1');
    });

    test('join calls Talk and refreshes my chats', () async {
      api.listed = <TalkRoom>[
        demoRoom('demo0002', 'Schach', description: 'Standort: Köthen'),
      ];
      final ProviderContainer c = container();
      await c.read(talkRoomsControllerProvider.future);
      await c.read(communityGroupServiceProvider).join('demo0002');
      expect(api.calls, contains('join:demo0002'));
      final TalkRoomsState rooms = await c.read(
        talkRoomsControllerProvider.future,
      );
      expect(rooms.rooms.map((TalkRoom r) => r.token), contains('demo0002'));
    });
  });

  group('create and edit groups', () {
    const CommunityTagSelection koethen = CommunityTagSelection(
      locationSlugs: <String>{'koethen'},
      categorySlugs: <String>{'freizeit'},
    );

    test('a directory group gets the tag block and is listable', () async {
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      final TalkRoom room = await c
          .read(communityGroupServiceProvider)
          .create(
            name: 'Demo-Gruppe',
            description: 'Wir treffen uns.',
            inDirectory: true,
            selection: koethen,
            vocabulary: vocabulary,
          );
      expect(
        api.descriptions[room.token],
        'Wir treffen uns.\n\n'
        'Standort: Köthen\nKategorie: Freizeit',
      );
      expect(api.calls, contains('setListable:${room.token}:1'));
    });

    test('new groups get the community default permissions', () async {
      api.caps = TalkCapabilities(
        features: <String>{
          ...demoTalkCapabilities.features,
          'conversation-permissions',
          'react-permission',
        },
      );
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      final TalkRoom room = await c
          .read(communityGroupServiceProvider)
          .create(
            name: 'Demo-Gruppe',
            description: '',
            inDirectory: false,
            selection: koethen,
            vocabulary: vocabulary,
          );
      expect(api.calls, contains('setDefaultPermissions:${room.token}:405'));
    });

    test('without conversation permissions Talk keeps its defaults', () async {
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      await c
          .read(communityGroupServiceProvider)
          .create(
            name: 'Demo-Gruppe',
            description: '',
            inDirectory: false,
            selection: koethen,
            vocabulary: vocabulary,
          );
      expect(
        api.calls.where((String s) => s.startsWith('setDefaultPermissions')),
        isEmpty,
      );
    });

    test('a private group gets no tag block and stays unlisted', () async {
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      final TalkRoom room = await c
          .read(communityGroupServiceProvider)
          .create(
            name: 'Privat',
            description: 'Nur Einladung\n\nStandort: Köthen',
            inDirectory: false,
            selection: koethen,
            vocabulary: vocabulary,
          );
      expect(api.descriptions[room.token], 'Nur Einladung');
      expect(
        api.calls.where((String s) => s.startsWith('setListable')),
        isEmpty,
      );
    });

    test('a failure after creating reports the existing room', () async {
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      api.failOn = 'setDescription';
      final Object? error = await c
          .read(communityGroupServiceProvider)
          .create(
            name: 'Demo-Gruppe',
            description: '',
            inDirectory: true,
            selection: koethen,
            vocabulary: vocabulary,
          )
          .then<Object?>((_) => null, onError: (Object e) => e);
      // The room exists in Talk: the caller must not offer "create" again.
      expect(error, isA<CommunityGroupIncomplete>());
      final CommunityGroupIncomplete incomplete =
          error! as CommunityGroupIncomplete;
      expect(incomplete.room.displayName, 'Demo-Gruppe');
      expect(
        incomplete.cause,
        const TalkFailure(TalkFailureKind.networkUnavailable),
      );
      expect(
        api.calls.where((String s) => s.startsWith('createGroup')),
        hasLength(1),
      );
    });

    test('nothing is created without a location', () async {
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      await expectLater(
        c
            .read(communityGroupServiceProvider)
            .create(
              name: 'X',
              description: '',
              inDirectory: true,
              selection: const CommunityTagSelection(),
              vocabulary: vocabulary,
            ),
        throwsA(const TalkFailure(TalkFailureKind.noLocation)),
      );
      expect(
        api.calls.where((String s) => s.startsWith('createGroup')),
        isEmpty,
      );
    });

    test('moderators rewrite the tag block', () async {
      final TalkRoom room = demoRoom(
        'demo0005',
        'Demo',
        description: 'Text\n\nStandort: Köthen',
        participantType: 2,
      );
      api.own = <TalkRoom>[room];
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      await c
          .read(communityGroupServiceProvider)
          .updateTags(
            room,
            const CommunityTagSelection(allLocations: true),
            vocabulary,
          );
      expect(api.descriptions['demo0005'], 'Text\n\nStandort: Alle');
    });

    test('a moderator changes the text and keeps the tags', () async {
      final TalkRoom room = demoRoom(
        'demo0005',
        'Demo',
        description: 'Alt\n\nStandort: Köthen',
        participantType: 1,
      );
      api.own = <TalkRoom>[room];
      final ProviderContainer c = container();
      await c
          .read(communityGroupServiceProvider)
          .updateDescription(room, 'Neu');
      expect(api.descriptions['demo0005'], 'Neu\n\nStandort: Köthen');
    });

    test('non-moderators cannot change the description', () async {
      final TalkRoom room = demoRoom('demo0005', 'Demo');
      final ProviderContainer c = container();
      await expectLater(
        c.read(communityGroupServiceProvider).updateDescription(room, 'Neu'),
        throwsA(const TalkFailure(TalkFailureKind.permissionDenied)),
      );
    });

    test('a picture chosen in the form is set on the new group', () async {
      api.caps = TalkCapabilities(
        features: <String>{...demoTalkCapabilities.features, 'avatar'},
      );
      final ProviderContainer c = container();
      final CommunityVocabulary vocabulary = (await c.read(
        communityDirectoryProvider.future,
      )).vocabulary;
      final TalkRoom room = await c
          .read(communityGroupServiceProvider)
          .create(
            name: 'Demo-Gruppe',
            description: '',
            inDirectory: false,
            selection: koethen,
            vocabulary: vocabulary,
            picture: Uint8List.fromList(<int>[1, 2, 3]),
          );
      expect(api.calls, contains('setAvatar:${room.token}'));
      expect(api.avatars[room.token], <int>[1, 2, 3]);
    });

    test('non-moderators cannot rewrite tags', () async {
      final TalkRoom room = demoRoom('demo0005', 'Demo');
      final ProviderContainer c = container();
      await expectLater(
        c
            .read(communityGroupServiceProvider)
            .updateTags(
              room,
              const CommunityTagSelection(allLocations: true),
              const CommunityVocabulary(),
            ),
        throwsA(const TalkFailure(TalkFailureKind.permissionDenied)),
      );
    });

    test('a second moderator is added and promoted', () async {
      api.people = const <TalkParticipant>[
        TalkParticipant(
          attendeeId: 77,
          actorType: 'users',
          actorId: 'demo-friend',
          displayName: 'Demo Friend',
          participantType: 3,
        ),
      ];
      final ProviderContainer c = container();
      await c
          .read(communityGroupServiceProvider)
          .addModerator('demo0005', 'demo-friend');
      expect(
        api.calls,
        containsAllInOrder(<String>[
          'addParticipant:demo0005:demo-friend',
          'participants:demo0005',
          'promoteModerator:demo0005:77',
        ]),
      );
    });
  });

  group('chat', () {
    TalkMessage m(int id) => TalkMessage(
      id: id,
      actorId: 'demo',
      authorName: 'Demo',
      timestamp: DateTime.utc(2026, 12, 1),
      text: 'Demo $id',
    );

    test('loads, marks read, polls and sends', () async {
      api.chat = <TalkMessage>[m(2), m(1)];
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      final TalkChatState state = await c.read(
        talkChatControllerProvider('demo0001').future,
      );
      expect(state.messages.map((TalkMessage x) => x.id), <int>[1, 2]);
      await pumpEventQueue();
      expect(api.calls, contains('read:demo0001:2'));
      expect(api.calls, contains('poll:demo0001'));
      await c.read(talkChatControllerProvider('demo0001').notifier).send('Hi');
      expect(
        c
            .read(talkChatControllerProvider('demo0001'))
            .value!
            .messages
            .last
            .text,
        'Hi',
      );
      expect(local.messages['demo0001'], hasLength(3));
      sub.close();
    });

    test('a sent message does not move where the poll continues, so a message '
        'written meanwhile by someone else still arrives', () async {
      api.chat = <TalkMessage>[m(2), m(1)];
      final List<Completer<TalkChatPage>> polls = <Completer<TalkChatPage>>[];
      api.onPoll = (int? since) {
        final Completer<TalkChatPage> answer = Completer<TalkChatPage>();
        polls.add(answer);
        return answer.future;
      };
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await pumpEventQueue();
      expect(api.pollsSince, <int?>[2]);

      // While no poll waits at Talk (its answer is on the way, or the poll
      // backs off after a network error), someone else writes, then the
      // own message is sent.
      api.chat = <TalkMessage>[...api.chat, m(3)];
      await c.read(talkChatControllerProvider('demo0001').notifier).send('Hi');
      polls.single.complete(TalkChatPage.empty);
      await pumpEventQueue();

      expect(api.pollsSince.last, 2);
      polls.last.complete(
        TalkChatPage(
          messages: <TalkMessage>[
            for (final TalkMessage x in api.chat)
              if (x.id > api.pollsSince.last!) x,
          ],
        ),
      );
      await pumpEventQueue();
      expect(
        c
            .read(talkChatControllerProvider('demo0001'))
            .value!
            .messages
            .map((TalkMessage x) => x.id),
        containsAllInOrder(<int>[1, 2, 3, 1000]),
      );
      sub.close();
    });

    test(
      'each poll gets its own cancellation; leaving ends the one running',
      () async {
        // One shared cancellation would collect a callback per round for as
        // long as the chat stays open.
        final _PollCancellationsApi recording = _PollCancellationsApi();
        api = recording;
        api.chat = <TalkMessage>[m(1)];
        final List<Completer<TalkChatPage>> polls = <Completer<TalkChatPage>>[];
        api.onPoll = (int? since) {
          final Completer<TalkChatPage> answer = Completer<TalkChatPage>();
          polls.add(answer);
          return answer.future;
        };
        final ProviderContainer c = container();
        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        await c.read(talkChatControllerProvider('demo0001').future);
        await pumpEventQueue();
        polls.last.complete(TalkChatPage.empty);
        await pumpEventQueue();
        polls.last.complete(TalkChatPage.empty);
        await pumpEventQueue();

        expect(recording.cancellations, hasLength(3));
        expect(recording.cancellations.toSet(), hasLength(3));
        var ended = false;
        unawaited(recording.cancellations.last.then((_) => ended = true));
        sub.close();
        await pumpEventQueue();
        expect(ended, isTrue);
      },
    );

    test(
      'loading older messages keeps what the poll brought meanwhile',
      () async {
        api.chat = <TalkMessage>[for (int id = 200; id > 100; id--) m(id)];
        final List<Completer<TalkChatPage>> polls = <Completer<TalkChatPage>>[];
        api.onPoll = (int? since) {
          final Completer<TalkChatPage> answer = Completer<TalkChatPage>();
          polls.add(answer);
          return answer.future;
        };
        final ProviderContainer c = container();
        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        await c.read(talkChatControllerProvider('demo0001').future);
        await pumpEventQueue();

        api.holdOlder = Completer<void>();
        final Future<void> older = c
            .read(talkChatControllerProvider('demo0001').notifier)
            .loadOlder();
        await pumpEventQueue();
        polls.single.complete(TalkChatPage(messages: <TalkMessage>[m(201)]));
        await pumpEventQueue();
        api
          ..chat = <TalkMessage>[for (int id = 100; id > 0; id--) m(id)]
          ..holdOlder!.complete();
        await older;

        final List<int> ids = c
            .read(talkChatControllerProvider('demo0001'))
            .value!
            .messages
            .map((TalkMessage x) => x.id)
            .toList();
        expect(ids.first, 1);
        expect(ids.last, 201);
        expect(local.messages['demo0001']!.last.id, 201);
        sub.close();
      },
    );

    test('older messages that arrive after the chat was reloaded are not '
        'joined to it with a gap', () async {
      local.messages['demo0001'] = <TalkMessage>[
        for (int id = 201; id <= 300; id++) m(id),
      ];
      api
        ..chat = <TalkMessage>[for (int id = 500; id > 400; id--) m(id)]
        ..holdOlder = Completer<void>();
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      // Scrolled up before the refresh behind the cached messages is back.
      final Future<void> older = c
          .read(talkChatControllerProvider('demo0001').notifier)
          .loadOlder();
      await pumpEventQueue();
      expect(
        c.read(talkChatControllerProvider('demo0001')).value!.messages.first.id,
        401,
      );
      api
        ..chat = <TalkMessage>[for (int id = 200; id > 100; id--) m(id)]
        ..holdOlder!.complete();
      await older;

      final List<int> ids = c
          .read(talkChatControllerProvider('demo0001'))
          .value!
          .messages
          .map((TalkMessage x) => x.id)
          .toList();
      expect(ids, <int>[for (int id = 401; id <= 500; id++) id]);
      sub.close();
    });

    test('older messages joined while the reload is being stored leave the '
        'cache as the chat shows it', () async {
      // Hive applies writes in the order they were made; the reload's own
      // write is still under way when the older page arrives.
      final _OrderedWritesStore ordered = _OrderedWritesStore();
      local = ordered;
      local.messages['demo0001'] = <TalkMessage>[
        for (int id = 51; id <= 150; id++) m(id),
      ];
      api.chat = <TalkMessage>[for (int id = 160; id > 60; id--) m(id)];
      final Completer<void> reloadWrite = Completer<void>();
      ordered.holdNextWrite = reloadWrite;
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await pumpEventQueue();

      api.chat = <TalkMessage>[for (int id = 50; id > 0; id--) m(id)];
      final Future<void> older = c
          .read(talkChatControllerProvider('demo0001').notifier)
          .loadOlder();
      await pumpEventQueue();
      expect(ordered.holdNextWrite, isNull, reason: 'the reload is storing');
      reloadWrite.complete();
      await older;
      await pumpEventQueue();

      final List<int> shown = c
          .read(talkChatControllerProvider('demo0001'))
          .value!
          .messages
          .map((TalkMessage x) => x.id)
          .toList();
      expect(shown.last, 160);
      expect(local.messages['demo0001']!.map((TalkMessage x) => x.id), shown);
      sub.close();
    });

    group('expired messages', () {
      TalkMessage expiring(int id, DateTime at) => TalkMessage(
        id: id,
        actorId: 'demo',
        authorName: 'Demo',
        timestamp: DateTime.utc(2026, 12, 1),
        text: 'Demo $id',
        expiresAt: at,
      );
      final DateTime past = DateTime.utc(2020);
      final DateTime future = DateTime.utc(2100);

      test('are neither shown from the cache nor kept in it', () async {
        local.messages['demo0001'] = <TalkMessage>[
          expiring(1, past),
          expiring(2, future),
          m(3),
        ];
        api.error = const TalkFailure(TalkFailureKind.networkUnavailable);
        final ProviderContainer c = container();
        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        final TalkChatState opened = await c.read(
          talkChatControllerProvider('demo0001').future,
        );
        expect(opened.messages.map((TalkMessage x) => x.id), <int>[2, 3]);
        await pumpEventQueue();

        api.error = null;
        await c
            .read(talkChatControllerProvider('demo0001').notifier)
            .send('Hi');
        expect(local.messages['demo0001']!.map((TalkMessage x) => x.id), <int>[
          2,
          3,
          1000,
        ]);
        sub.close();
      });

      test('are not shown when Talk still lists them', () async {
        api.chat = <TalkMessage>[m(3), expiring(2, past), m(1)];
        final ProviderContainer c = container();
        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        final TalkChatState state = await c.read(
          talkChatControllerProvider('demo0001').future,
        );
        expect(state.messages.map((TalkMessage x) => x.id), <int>[1, 3]);
        expect(local.messages['demo0001']!.map((TalkMessage x) => x.id), <int>[
          1,
          3,
        ]);
        sub.close();
      });
    });

    test('shows cached messages when Talk is unreachable', () async {
      local.messages['demo0001'] = <TalkMessage>[m(1)];
      api.error = const TalkFailure(TalkFailureKind.networkUnavailable);
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await pumpEventQueue();
      final TalkChatState state = c
          .read(talkChatControllerProvider('demo0001'))
          .value!;
      expect(state.fromCache, isTrue);
      expect(state.messages.single.id, 1);
      sub.close();
    });

    test('opens with the cached messages, then shows what Talk has', () async {
      local.messages['demo0001'] = <TalkMessage>[m(1)];
      api.chat = <TalkMessage>[m(2), m(1)];
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      final TalkChatState first = await c.read(
        talkChatControllerProvider('demo0001').future,
      );
      // No waiting for Talk: what the device knows is there at once.
      expect(first.messages.map((TalkMessage x) => x.id), <int>[1]);
      await pumpEventQueue();
      final TalkChatState fresh = c
          .read(talkChatControllerProvider('demo0001'))
          .value!;
      expect(fresh.messages.map((TalkMessage x) => x.id), <int>[1, 2]);
      expect(fresh.fromCache, isFalse);
      expect(api.calls, contains('read:demo0001:2'));
      expect(api.calls, contains('poll:demo0001'));
      sub.close();
    });

    test('a chat opened again this session is there without loading', () async {
      api.chat = <TalkMessage>[m(1)];
      final ProviderContainer c = container();
      ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await pumpEventQueue();
      sub.close();
      await pumpEventQueue();

      sub = c.listen(talkChatControllerProvider('demo0001'), (_, _) {});
      final AsyncValue<TalkChatState> reopened = c.read(
        talkChatControllerProvider('demo0001'),
      );
      expect(reopened.isLoading, isFalse);
      expect(reopened.value!.messages.single.id, 1);
      sub.close();
    });

    test('a refused session on refresh is shown, not the cache', () async {
      local.messages['demo0001'] = <TalkMessage>[m(1)];
      api.error = const TalkFailure(TalkFailureKind.sessionExpired);
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await pumpEventQueue();
      expect(c.read(talkChatControllerProvider('demo0001')).hasError, isTrue);
      sub.close();
    });

    test('edit replaces the message', () async {
      api.chat = <TalkMessage>[m(1)];
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await c
          .read(talkChatControllerProvider('demo0001').notifier)
          .edit(1, 'Neu');
      final TalkMessage edited = c
          .read(talkChatControllerProvider('demo0001'))
          .value!
          .messages
          .single;
      expect(edited.text, 'Neu');
      expect(edited.edited, isTrue);
      sub.close();
    });

    test('sends silently only where Talk knows it', () async {
      api.chat = <TalkMessage>[m(1)];
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      final TalkChatController chat = c.read(
        talkChatControllerProvider('demo0001').notifier,
      );
      await expectLater(
        chat.send('Leise', silent: true),
        throwsA(isA<TalkFailure>()),
      );
      api.caps = TalkCapabilities(
        features: <String>{...demoTalkCapabilities.features, 'silent-send'},
      );
      c.invalidate(talkCapabilitiesProvider);
      await chat.send('Leise', silent: true);
      expect(api.calls, contains('send:demo0001:silent'));
      sub.close();
    });

    test(
      'keeps where the unread messages began while marking them read',
      () async {
        api
          ..own = <TalkRoom>[
            demoRoom(
              'demo0001',
              'Demo',
              unread: 2,
            ).copyWith(lastReadMessage: 1),
          ]
          ..chat = <TalkMessage>[m(1), m(2), m(3)];
        final ProviderContainer c = container();
        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        await c.read(talkChatControllerProvider('demo0001').future);
        await pumpEventQueue();
        final TalkChatState state = c
            .read(talkChatControllerProvider('demo0001'))
            .value!;
        expect(state.lastReadAtOpen, 1);
        expect(state.unreadAtOpen, 2);
        expect(api.calls, contains('read:demo0001:3'));
        sub.close();
      },
    );

    test('opens with the read ticks the device last saw', () async {
      local
        ..messages['demo0001'] = <TalkMessage>[m(1), m(2)]
        ..commonRead['demo0001'] = 2;
      api.error = const TalkFailure(TalkFailureKind.networkUnavailable);
      final ProviderContainer c = container();
      final TalkChatState first = await c.read(
        talkChatControllerProvider('demo0001').future,
      );
      // No waiting for Talk: the ticks are there with the messages.
      expect(first.lastCommonRead, 2);
    });

    test('keeps the read ticks when Talk does not repeat them', () async {
      local
        ..messages['demo0001'] = <TalkMessage>[m(1)]
        ..commonRead['demo0001'] = 1;
      api.chat = <TalkMessage>[m(2), m(1)];
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await pumpEventQueue();
      final TalkChatState fresh = c
          .read(talkChatControllerProvider('demo0001'))
          .value!;
      expect(fresh.messages.map((TalkMessage x) => x.id), <int>[1, 2]);
      expect(fresh.lastCommonRead, 1);
      sub.close();
    });

    test('stores how far everyone has read with the messages', () async {
      api
        ..chat = <TalkMessage>[m(1), m(2)]
        ..lastCommonRead = 2;
      final ProviderContainer c = container();
      await c.read(talkChatControllerProvider('demo0001').future);
      expect(local.commonRead['demo0001'], 2);
    });

    test('a chat opened again keeps its read ticks', () async {
      api
        ..chat = <TalkMessage>[m(1)]
        ..lastCommonRead = 1;
      final ProviderContainer c = container();
      ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await pumpEventQueue();
      sub.close();
      await pumpEventQueue();

      sub = c.listen(talkChatControllerProvider('demo0001'), (_, _) {});
      final AsyncValue<TalkChatState> reopened = c.read(
        talkChatControllerProvider('demo0001'),
      );
      expect(reopened.value!.lastCommonRead, 1);
      sub.close();
    });

    group('ahead of opening', () {
      TalkRoom active(DateTime at) => TalkRoom(
        token: 'demo0001',
        type: TalkRoomType.group,
        displayName: 'Demo Gruppe',
        lastActivity: at,
      );

      test('loads a chat with news without marking it read', () async {
        api
          ..own = <TalkRoom>[active(DateTime.utc(2026, 12, 2))]
          ..chat = <TalkMessage>[m(1)];
        final ProviderContainer c = container();
        await c.read(talkRoomsControllerProvider.future);
        await pumpEventQueue();
        expect(api.calls, contains('messages:demo0001'));
        expect(api.calls.where((String x) => x.startsWith('read:')), isEmpty);
        expect(local.messages['demo0001'], hasLength(1));

        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        final AsyncValue<TalkChatState> opened = c.read(
          talkChatControllerProvider('demo0001'),
        );
        expect(opened.isLoading, isFalse);
        expect(opened.value!.messages.single.id, 1);
        sub.close();
      });

      test('a chat the device already has is not loaded again', () async {
        local.messages['demo0001'] = <TalkMessage>[m(1)];
        local.complete['demo0001'] = true;
        api.own = <TalkRoom>[active(DateTime.utc(2026, 12, 1))];
        final ProviderContainer c = container();
        await c.read(talkRoomsControllerProvider.future);
        await pumpEventQueue();
        expect(api.calls, isNot(contains('messages:demo0001')));

        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        expect(
          c.read(talkChatControllerProvider('demo0001')).isLoading,
          isFalse,
        );
        sub.close();
      });

      test(
        'older history comes to the device until the chat is complete',
        () async {
          // Kept like a messenger keeps chats: not only the last page.
          local.messages['demo0001'] = <TalkMessage>[
            for (int id = 301; id <= 400; id++) m(id),
          ];
          api
            ..own = <TalkRoom>[active(DateTime.utc(2026, 12, 1))]
            ..chat = <TalkMessage>[for (int id = 1; id <= 400; id++) m(id)];
          final ProviderContainer c = container();
          await c.read(talkRoomsControllerProvider.future);
          await pumpEventQueue();

          expect(
            local.messages['demo0001']!.map((TalkMessage x) => x.id),
            <int>[for (int id = 1; id <= 400; id++) id],
          );
          expect(local.complete['demo0001'], isTrue);
        },
      );

      test('runs once at a time; the newest list waits its turn', () async {
        final _HeldMessagesApi held = _HeldMessagesApi();
        api = held;
        api
          ..own = <TalkRoom>[active(DateTime.utc(2026, 12, 2))]
          ..chat = <TalkMessage>[m(1)];
        final ProviderContainer c = container();
        await c.read(talkRoomsControllerProvider.future);
        await pumpEventQueue();
        expect(held.running, 1);

        // The chat list asks again every few seconds on a slow network.
        final TalkRoomsController rooms = c.read(
          talkRoomsControllerProvider.notifier,
        );
        await rooms.sync();
        await rooms.sync();
        await pumpEventQueue();
        expect(held.mostAtOnce, 1);

        held.hold.complete();
        await pumpEventQueue();
        expect(held.mostAtOnce, 1);
        expect(
          api.calls.where((String x) => x == 'messages:demo0001'),
          hasLength(2),
          reason: 'the first round, then one for the newest list',
        );
      });

      test('keeps no expired message, cached or new', () async {
        TalkMessage expired(int id) => TalkMessage(
          id: id,
          actorId: 'demo',
          authorName: 'Demo',
          timestamp: DateTime.utc(2026, 11, 30),
          text: 'Demo $id',
          expiresAt: DateTime.utc(2020),
        );
        local.messages['demo0001'] = <TalkMessage>[expired(1)];
        api
          ..own = <TalkRoom>[active(DateTime.utc(2026, 12, 2))]
          ..chat = <TalkMessage>[m(3), expired(2)];
        final ProviderContainer c = container();
        await c.read(talkRoomsControllerProvider.future);
        await pumpEventQueue();

        expect(api.calls, contains('messages:demo0001'));
        expect(local.messages['demo0001']!.map((TalkMessage x) => x.id), <int>[
          3,
        ]);
      });
    });

    test('remembers how far everyone has read', () async {
      api
        ..chat = <TalkMessage>[m(1), m(2)]
        ..lastCommonRead = 1;
      final ProviderContainer c = container();
      final TalkChatState state = await c.read(
        talkChatControllerProvider('demo0001').future,
      );
      expect(state.lastCommonRead, 1);
    });

    test('reminders and reaction details go to Talk', () async {
      api
        ..chat = <TalkMessage>[m(1)]
        ..caps = TalkCapabilities(
          features: <String>{
            ...demoTalkCapabilities.features,
            'remind-me-later',
          },
        );
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      final TalkChatController chat = c.read(
        talkChatControllerProvider('demo0001').notifier,
      );
      final DateTime at = DateTime.utc(2026, 12, 7, 7);
      await chat.setReminder(1, at);
      expect(await chat.reminder(1), at);
      await chat.deleteReminder(1);
      expect(await chat.reminder(1), isNull);
      api.reactors = <String, List<TalkReactor>>{
        '👍': <TalkReactor>[
          const TalkReactor(actorId: 'demo', displayName: 'Demo'),
        ],
      };
      expect((await chat.reactionDetails(1)).keys, <String>['👍']);
      expect(
        api.calls,
        containsAll(<String>[
          'setReminder:demo0001:1',
          'reminder:demo0001:1',
          'deleteReminder:demo0001:1',
          'reactions:demo0001:1',
        ]),
      );
      sub.close();
    });

    test('a reminder needs the capability', () async {
      api.chat = <TalkMessage>[m(1)];
      final ProviderContainer c = container();
      await c.read(talkChatControllerProvider('demo0001').future);
      await expectLater(
        c
            .read(talkChatControllerProvider('demo0001').notifier)
            .setReminder(1, DateTime.utc(2026, 12, 7)),
        throwsA(isA<TalkFailure>()),
      );
      expect(api.calls, isNot(contains(startsWith('setReminder'))));
    });

    test('reacting to a poll keeps the poll', () async {
      api.chat = <TalkMessage>[
        TalkMessage(
          id: 1,
          actorId: 'demo',
          authorName: 'Demo',
          timestamp: DateTime.utc(2026, 12, 1),
          text: 'Demo-Umfrage',
          poll: const TalkPollRef(id: 3, question: 'Demo-Umfrage'),
        ),
      ];
      final ProviderContainer c = container();
      final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
        talkChatControllerProvider('demo0001'),
        (_, _) {},
      );
      await c.read(talkChatControllerProvider('demo0001').future);
      await c
          .read(talkChatControllerProvider('demo0001').notifier)
          .react(1, '🎉', add: true);
      final TalkMessage after = c
          .read(talkChatControllerProvider('demo0001'))
          .value!
          .messages
          .single;
      expect(after.poll?.id, 3);
      expect(after.reactions, <String, int>{'🎉': 1});
      sub.close();
    });

    test(
      'leaving a chat deletes its cached messages and in-memory copy',
      () async {
        api.own = <TalkRoom>[demoRoom('demo0001', 'Demo A')];
        local
          ..messages['demo0001'] = <TalkMessage>[m(1), m(2)]
          ..complete['demo0001'] = true
          ..commonRead['demo0001'] = 2;
        final ProviderContainer c = container();
        c.read(talkChatMemoryProvider)['demo0001'] = TalkChatMemo(
          messages: <TalkMessage>[m(1), m(2)],
          lastCommonRead: 2,
          complete: true,
        );
        await c.read(talkRoomsControllerProvider.future);
        await c.read(talkRoomsControllerProvider.notifier).leave('demo0001');

        expect(local.messages['demo0001'], isNull);
        expect(local.commonRead['demo0001'], isNull);
        expect(c.read(talkChatMemoryProvider)['demo0001'], isNull);
      },
    );

    test(
      'detects same-second new messages via lastMessageId in background sync',
      () async {
        local.messages['demo0001'] = <TalkMessage>[m(1)];
        local.complete['demo0001'] = true;
        api
          ..own = <TalkRoom>[
            TalkRoom(
              token: 'demo0001',
              type: TalkRoomType.group,
              displayName: 'Demo Gruppe',
              // Exact same timestamp as m(1), but newer lastMessageId.
              lastActivity: m(1).timestamp,
              lastMessageId: 2,
            ),
          ]
          ..chat = <TalkMessage>[m(2), m(1)];
        final ProviderContainer c = container();
        await c.read(talkRoomsControllerProvider.future);
        await pumpEventQueue();

        expect(api.calls, contains('messages:demo0001'));
        expect(local.messages['demo0001']!.map((TalkMessage x) => x.id), <int>[
          1,
          2,
        ]);
      },
    );

    test(
      'background sync skips a chat currently open in TalkChatController',
      () async {
        local.messages['demo0001'] = <TalkMessage>[m(1)];
        local.complete['demo0001'] = true;
        api
          ..own = <TalkRoom>[
            TalkRoom(
              token: 'demo0001',
              type: TalkRoomType.group,
              displayName: 'Demo Gruppe',
              lastActivity: DateTime.utc(2026, 12, 2),
              lastMessageId: 2,
            ),
          ]
          ..chat = <TalkMessage>[m(1)];
        final ProviderContainer c = container();
        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        await c.read(talkChatControllerProvider('demo0001').future);
        await pumpEventQueue();
        api.calls.clear();

        await c.read(talkRoomsControllerProvider.future);
        await pumpEventQueue();

        expect(api.calls, isNot(contains('messages:demo0001')));
        sub.close();
      },
    );

    test(
      'TalkSearchIndex ignores stale in-flight reads after invalidation',
      () async {
        final Completer<void> gate = Completer<void>();
        final _SlowReadStore slowStore = _SlowReadStore(gate);
        slowStore.messages['demo0001'] = <TalkMessage>[
          TalkMessage(
            id: 1,
            actorId: 'demo',
            authorName: 'Demo',
            timestamp: DateTime.utc(2026, 12, 1),
            text: 'Veralteter Treffer',
          ),
        ];
        final TalkSearchIndex index = TalkSearchIndex();
        final Future<Map<String, List<dynamic>>> pending = index.entries(
          <String>['demo0001'],
          memory: const <String, TalkChatMemo>{},
          store: slowStore,
        );
        // Invalidate while the initial cache read is still in flight.
        index.invalidate('demo0001');
        slowStore.messages['demo0001'] = <TalkMessage>[
          TalkMessage(
            id: 2,
            actorId: 'demo',
            authorName: 'Demo',
            timestamp: DateTime.utc(2026, 12, 2),
            text: 'Aktueller Treffer',
          ),
        ];
        gate.complete();
        await pending;

        final Map<String, List<dynamic>> fresh = await index.entries(
          <String>['demo0001'],
          memory: const <String, TalkChatMemo>{},
          store: slowStore,
        );
        expect(fresh['demo0001']!.single.id, 2);
      },
    );

    test(
      '_refresh does not resurrect messages removed by history_cleared',
      () async {
        api = _ClearedHistoryApi();
        local.messages['demo0001'] = <TalkMessage>[m(50), m(60), m(75), m(100)];
        local.complete['demo0001'] = true;
        final ProviderContainer c = container();
        final ProviderSubscription<AsyncValue<TalkChatState>> sub = c.listen(
          talkChatControllerProvider('demo0001'),
          (_, _) {},
        );
        await c.read(talkChatControllerProvider('demo0001').future);
        await pumpEventQueue();

        final List<int> ids = c
            .read(talkChatControllerProvider('demo0001'))
            .requireValue
            .messages
            .map((TalkMessage msg) => msg.id)
            .toList();
        expect(ids, <int>[76, 100, 101]);
        expect(
          local.messages['demo0001']!.map((TalkMessage msg) => msg.id).toList(),
          <int>[76, 100, 101],
        );
        sub.close();
      },
    );
  });
}

/// Holds the chat list back until [release], as a slow network would.
class _SlowRoomsApi extends FakeTalkApi {
  final Completer<void> release = Completer<void>();

  @override
  Future<List<TalkRoom>> rooms(NextcloudCredential c) async {
    await release.future;
    return super.rooms(c);
  }
}

/// Holds every request for a chat's newest messages until [hold] completes
/// and counts how many were waiting at once.
class _HeldMessagesApi extends FakeTalkApi {
  final Completer<void> hold = Completer<void>();
  int running = 0;
  int mostAtOnce = 0;

  @override
  Future<TalkChatPage> messages(
    NextcloudCredential c,
    String token, {
    int? lastKnownMessageId,
    bool lookIntoFuture = false,
    int limit = 100,
    Future<void>? canceled,
  }) async {
    if (lookIntoFuture || lastKnownMessageId != null) {
      return super.messages(
        c,
        token,
        lastKnownMessageId: lastKnownMessageId,
        lookIntoFuture: lookIntoFuture,
        limit: limit,
        canceled: canceled,
      );
    }
    running++;
    if (running > mostAtOnce) mostAtOnce = running;
    try {
      await hold.future;
      return await super.messages(c, token, limit: limit);
    } finally {
      running--;
    }
  }
}

/// Notes the cancellation each long poll was given.
class _PollCancellationsApi extends FakeTalkApi {
  final List<Future<void>> cancellations = <Future<void>>[];

  @override
  Future<TalkChatPage> messages(
    NextcloudCredential c,
    String token, {
    int? lastKnownMessageId,
    bool lookIntoFuture = false,
    int limit = 100,
    Future<void>? canceled,
  }) {
    if (lookIntoFuture && canceled != null) cancellations.add(canceled);
    return super.messages(
      c,
      token,
      lastKnownMessageId: lastKnownMessageId,
      lookIntoFuture: lookIntoFuture,
      limit: limit,
      canceled: canceled,
    );
  }
}

/// Applies message writes one after the other, in the order they were made,
/// as Hive does; [holdNextWrite] keeps the next one (and all behind it)
/// waiting.
class _OrderedWritesStore extends InMemoryTalkLocalStore {
  Completer<void>? holdNextWrite;
  Future<void> _tail = Future<void>.value();

  @override
  Future<void> writeMessages(
    String token,
    List<TalkMessage> value, {
    bool? historyComplete,
  }) {
    final Completer<void>? hold = holdNextWrite;
    holdNextWrite = null;
    final Future<void> done = _tail.then((_) async {
      if (hold != null) await hold.future;
      messages[token] = value;
      if (historyComplete != null) complete[token] = historyComplete;
    });
    _tail = done;
    return done;
  }
}

class _SlowReadStore extends InMemoryTalkLocalStore {
  _SlowReadStore(this.gate);

  final Completer<void> gate;
  bool _gated = true;

  @override
  Future<List<TalkMessage>?> readMessages(String token) async {
    if (_gated) {
      _gated = false;
      final List<TalkMessage>? snapshot = messages[token];
      await gate.future;
      return snapshot;
    }
    return super.readMessages(token);
  }
}

class _ClearedHistoryApi extends FakeTalkApi {
  @override
  Future<TalkChatPage> messages(
    NextcloudCredential c,
    String token, {
    int? lastKnownMessageId,
    bool lookIntoFuture = false,
    int limit = 100,
    Future<void>? canceled,
  }) async {
    if (lookIntoFuture) {
      return super.messages(
        c,
        token,
        lastKnownMessageId: lastKnownMessageId,
        lookIntoFuture: true,
        limit: limit,
        canceled: canceled,
      );
    }
    return TalkChatPage(
      messages: <TalkMessage>[
        TalkMessage(
          id: 76,
          actorId: 'demo',
          authorName: 'Demo',
          timestamp: DateTime.utc(2026, 12, 2, 1),
          text: 'Nach Clear',
        ),
        TalkMessage(
          id: 101,
          actorId: 'demo',
          authorName: 'Demo',
          timestamp: DateTime.utc(2026, 12, 2, 2),
          text: 'Neueste',
        ),
      ],
      entryCount: 2,
      clearedBefore: 76,
      lastGiven: 76,
    );
  }
}
