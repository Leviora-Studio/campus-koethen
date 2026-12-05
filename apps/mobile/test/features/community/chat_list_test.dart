// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/chat_list.dart';
import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:flutter_test/flutter_test.dart';

/// Synthetic demo rooms only.
TalkRoom _room(
  String token,
  String name, {
  TalkRoomType type = TalkRoomType.group,
  int minutesAgo = 0,
  int unread = 0,
  bool favorite = false,
  bool archived = false,
}) => TalkRoom(
  token: token,
  type: type,
  displayName: name,
  description: '',
  listable: 0,
  participantType: 3,
  unreadMessages: unread,
  isFavorite: favorite,
  isArchived: archived,
  lastActivity: DateTime.utc(
    2026,
    12,
    5,
    12,
  ).subtract(Duration(minutes: minutesAgo)),
);

List<String> _tokens(Iterable<TalkRoom> rooms) =>
    rooms.map((TalkRoom r) => r.token).toList();

void main() {
  final List<TalkRoom> rooms = <TalkRoom>[
    _room('grp00001', 'Demo Lerngruppe', minutesAgo: 30),
    _room(
      'per00001',
      'Demo Person Anna',
      type: TalkRoomType.oneToOne,
      minutesAgo: 5,
      unread: 2,
    ),
    _room('grp00002', 'Demo Sport', type: TalkRoomType.public, minutesAgo: 60),
    _room(
      'per00002',
      'Demo Person Ben',
      type: TalkRoomType.formerOneToOne,
      minutesAgo: 90,
    ),
    _room('note0001', 'Notiz an mich', type: TalkRoomType.noteToSelf),
    _room('arch0001', 'Demo Archiv', minutesAgo: 10, archived: true),
  ];

  group('kinds', () {
    test('"Alle" shows everything that is not archived, newest first', () {
      expect(
        _tokens(
          filterChats(
            rooms,
            kind: ChatKind.all,
            query: '',
            options: const ChatListOptions(),
          ),
        ),
        <String>['note0001', 'per00001', 'grp00001', 'grp00002', 'per00002'],
      );
    });

    test('"Personen" shows one-to-one chats only', () {
      expect(
        _tokens(
          filterChats(
            rooms,
            kind: ChatKind.people,
            query: '',
            options: const ChatListOptions(),
          ),
        ),
        <String>['per00001', 'per00002'],
      );
    });

    test('"Gruppen" shows group chats only', () {
      expect(
        _tokens(
          filterChats(
            rooms,
            kind: ChatKind.groups,
            query: '',
            options: const ChatListOptions(),
          ),
        ),
        <String>['grp00001', 'grp00002'],
      );
    });
  });

  group('search', () {
    test('matches the name ignoring case and surrounding spaces', () {
      expect(
        _tokens(
          filterChats(
            rooms,
            kind: ChatKind.all,
            query: '  person ',
            options: const ChatListOptions(),
          ),
        ),
        <String>['per00001', 'per00002'],
      );
    });
  });

  group('options', () {
    test('sorts by name', () {
      expect(
        _tokens(
          filterChats(
            rooms,
            kind: ChatKind.groups,
            query: '',
            options: const ChatListOptions(sort: ChatSort.name),
          ),
        ),
        <String>['grp00001', 'grp00002'],
      );
    });

    test('unread first, then by activity', () {
      final List<TalkRoom> list = <TalkRoom>[
        _room('aaaa0001', 'A', minutesAgo: 1),
        _room('bbbb0001', 'B', minutesAgo: 50, unread: 1),
      ];
      expect(
        _tokens(
          filterChats(
            list,
            kind: ChatKind.all,
            query: '',
            options: const ChatListOptions(sort: ChatSort.unreadFirst),
          ),
        ),
        <String>['bbbb0001', 'aaaa0001'],
      );
    });

    test('favourites stay on top unless switched off', () {
      final List<TalkRoom> list = <TalkRoom>[
        _room('aaaa0001', 'A', minutesAgo: 1),
        _room('bbbb0001', 'B', minutesAgo: 50, favorite: true),
      ];
      expect(
        _tokens(
          filterChats(
            list,
            kind: ChatKind.all,
            query: '',
            options: const ChatListOptions(),
          ),
        ),
        <String>['bbbb0001', 'aaaa0001'],
      );
      expect(
        _tokens(
          filterChats(
            list,
            kind: ChatKind.all,
            query: '',
            options: const ChatListOptions(favoritesFirst: false),
          ),
        ),
        <String>['aaaa0001', 'bbbb0001'],
      );
    });

    test('only unread and archived chats on request', () {
      expect(
        _tokens(
          filterChats(
            rooms,
            kind: ChatKind.all,
            query: '',
            options: const ChatListOptions(unreadOnly: true),
          ),
        ),
        <String>['per00001'],
      );
      expect(
        filterChats(
          rooms,
          kind: ChatKind.all,
          query: '',
          options: const ChatListOptions(showArchived: true),
        ).map((TalkRoom r) => r.token),
        contains('arch0001'),
      );
    });

    test('knows whether it differs from the defaults', () {
      expect(const ChatListOptions().isDefault, isTrue);
      expect(const ChatListOptions(sort: ChatSort.name).isDefault, isFalse);
      expect(const ChatListOptions(unreadOnly: true).isDefault, isFalse);
    });

    test('round-trips its stored form; unknown values fall back', () {
      const ChatListOptions options = ChatListOptions(
        sort: ChatSort.unreadFirst,
        favoritesFirst: false,
        showArchived: true,
      );
      expect(
        ChatSort.fromStorage(options.sort.storageValue),
        ChatSort.unreadFirst,
      );
      expect(ChatSort.fromStorage('kaputt'), ChatSort.activity);
    });
  });

  group('sections', () {
    final ChatFolders folders = ChatFolders.empty
        .create('Studium', id: 'a')
        .create('Leute', id: 'b')
        .create('Leer', id: 'c')
        .add('grp00001', 'a')
        .add('per00001', 'a')
        .add('per00001', 'b')
        .toggleCollapsed('b');

    test('without sections there is one list without a heading', () {
      final List<ChatSectionView> sections = buildChatSections(
        rooms: rooms.take(2).toList(),
        folders: ChatFolders.empty,
        narrowed: false,
      );
      expect(sections, hasLength(1));
      expect(sections.single.id, isNull);
      expect(sections.single.showsHeading, isFalse);
    });

    test(
      'sections in order, a chat in each of its sections, the rest last',
      () {
        final List<ChatSectionView> sections = buildChatSections(
          rooms: filterChats(
            rooms,
            kind: ChatKind.all,
            query: '',
            options: const ChatListOptions(),
          ),
          folders: folders,
          narrowed: false,
        );
        expect(sections.map((ChatSectionView s) => s.id), <String?>[
          'a',
          'b',
          'c',
          ChatFolders.unfiledId,
        ]);
        expect(_tokens(sections[0].rooms), <String>['per00001', 'grp00001']);
        expect(_tokens(sections[1].rooms), <String>['per00001']);
        expect(sections[1].collapsed, isTrue);
        // An empty section stays visible in the plain view, to be filled.
        expect(sections[2].rooms, isEmpty);
        expect(_tokens(sections[3].rooms), <String>[
          'note0001',
          'grp00002',
          'per00002',
        ]);
        expect(sections[3].showsHeading, isTrue);
      },
    );

    test('a narrowed list hides sections left without chats', () {
      final List<ChatSectionView> sections = buildChatSections(
        rooms: filterChats(
          rooms,
          kind: ChatKind.groups,
          query: '',
          options: const ChatListOptions(),
        ),
        folders: folders,
        narrowed: true,
      );
      expect(sections.map((ChatSectionView s) => s.id), <String?>[
        'a',
        ChatFolders.unfiledId,
      ]);
      expect(_tokens(sections[0].rooms), <String>['grp00001']);
    });

    test('counts unread chats per kind for the tabs', () {
      expect(unreadChatCount(rooms, ChatKind.all), 1);
      expect(unreadChatCount(rooms, ChatKind.people), 1);
      expect(unreadChatCount(rooms, ChatKind.groups), 0);
    });
  });
}
