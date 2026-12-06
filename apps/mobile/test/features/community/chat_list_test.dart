// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/chat_list.dart';
import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_tags.dart';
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

    test('only unread chats on request', () {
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
      );
      expect(
        ChatSort.fromStorage(options.sort.storageValue),
        ChatSort.unreadFirst,
      );
      expect(ChatSort.fromStorage('kaputt'), ChatSort.activity);
    });
  });

  group('archive', () {
    final List<TalkRoom> shelf = <TalkRoom>[
      ...rooms,
      _room(
        'arch0002',
        'Demo Archiv Person',
        type: TalkRoomType.oneToOne,
        minutesAgo: 3,
        unread: 4,
        archived: true,
      ),
    ];

    List<String> scope(ChatScope scope, {String query = ''}) => _tokens(
      filterChats(
        shelf,
        kind: ChatKind.all,
        query: query,
        options: const ChatListOptions(),
        scope: scope,
      ),
    );

    test('the chat list leaves archived chats out', () {
      expect(scope(ChatScope.list), isNot(contains('arch0001')));
      expect(scope(ChatScope.list), isNot(contains('arch0002')));
    });

    test('a search in the chat list finds archived chats too', () {
      expect(scope(ChatScope.list, query: 'archiv'), <String>[
        'arch0002',
        'arch0001',
      ]);
    });

    test('the archive holds only archived chats, newest first', () {
      expect(scope(ChatScope.archive), <String>['arch0002', 'arch0001']);
      expect(scope(ChatScope.archive, query: 'person'), <String>['arch0002']);
    });

    test('everything means every chat', () {
      expect(scope(ChatScope.everything), hasLength(shelf.length));
    });

    test('the entry counts archived chats and those with news', () {
      expect(archiveSummary(shelf), (count: 2, unread: 1));
      expect(archiveSummary(rooms), (count: 1, unread: 0));
      expect(archiveSummary(rooms.where((TalkRoom r) => !r.isArchived)), (
        count: 0,
        unread: 0,
      ));
    });
  });

  group('sections', () {
    // Talk's tags: the two built-ins and three of the account's own.
    const List<TalkTag> tags = <TalkTag>[
      TalkTag(id: '1', name: 'Favorites', kind: TalkTagKind.favorites),
      TalkTag(id: '10', name: 'Studium', sortOrder: 1),
      TalkTag(id: '11', name: 'Leute', sortOrder: 2, collapsed: true),
      TalkTag(id: '12', name: 'Leer', sortOrder: 3),
      TalkTag(id: '2', name: 'Other', kind: TalkTagKind.other, sortOrder: 4),
    ];
    final List<TalkRoom> tagged = <TalkRoom>[
      for (final TalkRoom r in rooms)
        switch (r.token) {
          'grp00001' => r.copyWith(tagIds: <String>['10']),
          'per00001' => r.copyWith(tagIds: <String>['10', '11']),
          // A favourite sits under Favoriten, not under the rest.
          'grp00002' => r.copyWith(isFavorite: true),
          _ => r,
        },
    ];
    final ChatFolders folders = ChatFolders.fromTalk(tags, tagged);

    List<TalkRoom> visible(ChatKind kind) => filterChats(
      tagged,
      kind: kind,
      query: '',
      options: const ChatListOptions(),
    );

    test('without sections there is one list without a heading', () {
      final List<ChatSectionView> sections = buildChatSections(
        rooms: rooms.take(2).toList(),
        folders: ChatFolders.empty,
      );
      expect(sections, hasLength(1));
      expect(sections.single.id, isNull);
      expect(sections.single.showsHeading, isFalse);
    });

    test('only the built-in tags make no sections either', () {
      final List<ChatSectionView> sections = buildChatSections(
        rooms: visible(ChatKind.all),
        folders: ChatFolders.fromTalk(<TalkTag>[tags[0], tags[4]], tagged),
      );
      expect(sections.single.showsHeading, isFalse);
    });

    test('own tags without a chat make no sections either', () {
      final List<ChatSectionView> sections = buildChatSections(
        rooms: visible(ChatKind.all),
        folders: ChatFolders.fromTalk(tags, rooms),
      );
      expect(sections.single.showsHeading, isFalse);
    });

    test('Talk\'s order: favourites, own tags, then the rest', () {
      final List<ChatSectionView> sections = buildChatSections(
        rooms: visible(ChatKind.all),
        folders: folders,
      );
      // "Leer" holds no chat, so the list does not show it.
      expect(sections.map((ChatSectionView s) => s.id), <String?>[
        '1',
        '10',
        '11',
        '2',
      ]);
      expect(sections[0].kind, TalkTagKind.favorites);
      expect(sections[0].name, isNull);
      expect(_tokens(sections[0].rooms), <String>['grp00002']);
      expect(_tokens(sections[1].rooms), <String>['per00001', 'grp00001']);
      expect(sections[1].name, 'Studium');
      expect(sections[1].isUserSection, isTrue);
      expect(_tokens(sections[2].rooms), <String>['per00001']);
      expect(sections[2].collapsed, isTrue);
      expect(sections[3].kind, TalkTagKind.other);
      expect(_tokens(sections[3].rooms), <String>['note0001', 'per00002']);
      expect(sections[3].isUserSection, isFalse);
    });

    test('a tab or search hides sections left without chats', () {
      final List<ChatSectionView> sections = buildChatSections(
        rooms: visible(ChatKind.groups),
        folders: folders,
      );
      expect(sections.map((ChatSectionView s) => s.id), <String?>['1', '10']);
      expect(_tokens(sections[1].rooms), <String>['grp00001']);
    });

    test('counts every section\'s chats, an unused tag with none', () {
      expect(chatCountsBySection(tagged, folders), <String, int>{
        '1': 1,
        '10': 2,
        '11': 1,
        '12': 0,
        '2': 2,
      });
    });

    test('counts unread chats per kind for the tabs', () {
      expect(unreadChatCount(rooms, ChatKind.all), 1);
      expect(unreadChatCount(rooms, ChatKind.people), 1);
      expect(unreadChatCount(rooms, ChatKind.groups), 0);
    });
  });
}
