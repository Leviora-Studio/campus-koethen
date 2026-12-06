// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_tags.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_talk.dart';

/// Sections ("Abschnitte") of the chat list are Talk's conversation tags.
/// In code they keep the older name `ChatFolders`.
void main() {
  const List<TalkTag> tags = <TalkTag>[
    TalkTag(id: '20', name: 'Demo Freizeit', sortOrder: 2, collapsed: true),
    TalkTag(id: '1', name: 'Favorites', kind: TalkTagKind.favorites),
    TalkTag(id: '10', name: 'Demo Studium', sortOrder: 1),
    TalkTag(id: '2', name: 'Other', kind: TalkTagKind.other, sortOrder: 3),
  ];

  group('from Talk', () {
    test('keeps Talk order, kinds and collapsed state', () {
      final ChatFolders folders = ChatFolders.fromTalk(
        tags,
        const <TalkRoom>[],
      );
      expect(folders.folders.map((ChatFolder f) => f.id), <String>[
        '1',
        '10',
        '20',
        '2',
      ]);
      expect(folders.folders.first.kind, TalkTagKind.favorites);
      expect(folders.custom.map((ChatFolder f) => f.name), <String>[
        'Demo Studium',
        'Demo Freizeit',
      ]);
      expect(folders.isCollapsed('20'), isTrue);
      expect(folders.isCollapsed('10'), isFalse);
      // Sections show once one of them holds a chat.
      expect(folders.hasSections, isFalse);
      expect(
        ChatFolders.fromTalk(tags, <TalkRoom>[
          demoRoom('aaaa1111', 'Demo A').copyWith(tagIds: <String>['10']),
        ]).hasSections,
        isTrue,
      );
      expect(folders.available, isTrue);
    });

    test('reads each chat\'s own tags, in section order', () {
      final ChatFolders folders = ChatFolders.fromTalk(tags, <TalkRoom>[
        demoRoom('aaaa1111', 'Demo A').copyWith(tagIds: <String>['20', '10']),
        // A built-in or unknown id is no custom section of the chat.
        demoRoom('bbbb2222', 'Demo B').copyWith(tagIds: <String>['1', '99']),
      ]);
      expect(folders.foldersOf('aaaa1111'), <String>['10', '20']);
      expect(folders.foldersOf('bbbb2222'), isEmpty);
    });

    test('without custom tags there are no sections', () {
      final ChatFolders folders = ChatFolders.fromTalk(<TalkTag>[
        tags[1],
        tags[3],
      ], const <TalkRoom>[]);
      expect(folders.hasSections, isFalse);
    });

    test('a missing "other" tag is added at the end', () {
      final ChatFolders folders = ChatFolders.fromTalk(<TalkTag>[
        tags[2],
      ], const <TalkRoom>[]);
      expect(folders.folders.last.kind, TalkTagKind.other);
      expect(folders.folders.last.id, ChatFolders.unfiledId);
    });
  });

  group('names', () {
    final ChatFolders folders = ChatFolders.fromTalk(tags, const <TalkRoom>[]);

    test('are trimmed and checked against the other sections', () {
      expect(folders.checkName('  Demo   Sport '), 'Demo Sport');
      for (final String bad in <String>['   ', 'x' * 61, ' demo studium ']) {
        expect(
          () => folders.checkName(bad),
          throwsA(isA<ChatFolderException>()),
        );
      }
      // Renaming a section to its own name is fine.
      expect(folders.checkName('Demo Studium', exceptId: '10'), 'Demo Studium');
    });

    test('Talk\'s limit of custom tags is kept', () {
      final ChatFolders full = ChatFolders.fromTalk(<TalkTag>[
        for (int i = 0; i < kMaxCustomTalkTags; i++)
          TalkTag(id: '${100 + i}', name: 'Demo $i', sortOrder: i),
      ], const <TalkRoom>[]);
      expect(
        () => full.checkNew('Demo neu'),
        throwsA(
          isA<ChatFolderException>().having(
            (ChatFolderException e) => e.reason,
            'reason',
            ChatFolderFailure.tooMany,
          ),
        ),
      );
    });
  });

  test('moving a section returns the new order of every tag', () {
    final ChatFolders folders = ChatFolders.fromTalk(tags, const <TalkRoom>[]);
    expect(folders.orderAfterMove('20', up: true), <String>[
      '1',
      '20',
      '10',
      '2',
    ]);
    expect(folders.orderAfterMove('1', up: true), isNull);
    expect(folders.orderAfterMove('2', up: false), isNull);
  });

  group('the old local sections', () {
    test('are read once for the move to Talk', () {
      final LocalChatSections? old = LocalChatSections.fromJson(
        <String, Object?>{
          'v': 2,
          'folders': <Object?>[
            <String, Object?>{'id': 'a', 'name': 'Demo Studium'},
            <String, Object?>{'id': 'b', 'name': 'Demo Freizeit'},
            <String, Object?>{'id': '', 'name': 'kaputt'},
          ],
          'assignments': <String, Object?>{
            'aaaa1111': <Object?>['a', 'b'],
            'bbbb2222': 'b',
            'cccc3333': <Object?>['unbekannt'],
          },
          'collapsed': <Object?>['b', ''],
        },
      );
      expect(old, isNotNull);
      expect(old!.names, <String>['Demo Studium', 'Demo Freizeit']);
      expect(old.namesOf('aaaa1111'), <String>[
        'Demo Studium',
        'Demo Freizeit',
      ]);
      expect(old.namesOf('bbbb2222'), <String>['Demo Freizeit']);
      expect(old.namesOf('cccc3333'), isEmpty);
      expect(old.collapsedNames, <String>{'Demo Freizeit'});
      expect(old.unfiledCollapsed, isTrue);
    });

    test('nothing usable is nothing to move', () {
      expect(LocalChatSections.fromJson(null), isNull);
      expect(LocalChatSections.fromJson(<String, Object?>{'v': 9}), isNull);
      expect(
        LocalChatSections.fromJson(<String, Object?>{
          'v': 2,
          'folders': <Object?>[],
        }),
        isNull,
      );
    });
  });
}
