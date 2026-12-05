// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sections ("Abschnitte") of the chat list. In code they keep the older
/// name `ChatFolders`; they exist only on this device.
void main() {
  int nextId = 0;
  String id() => 'f${nextId++}';

  test('creates, renames and deletes sections; deleting unfiles chats', () {
    ChatFolders folders = ChatFolders.empty
        .create('Studium', id: id())
        .create('Freizeit', id: id());
    expect(folders.folders.map((ChatFolder f) => f.name), <String>[
      'Studium',
      'Freizeit',
    ]);
    final String studium = folders.folders.first.id;
    folders = folders.add('aaaa1111', studium).rename(studium, 'Uni');
    expect(folders.folders.first.name, 'Uni');
    expect(folders.foldersOf('aaaa1111'), <String>[studium]);
    folders = folders.delete(studium);
    expect(folders.folders.map((ChatFolder f) => f.name), <String>['Freizeit']);
    expect(folders.foldersOf('aaaa1111'), isEmpty);
  });

  test('rejects empty, too long and duplicate names', () {
    final ChatFolders folders = ChatFolders.empty.create('Studium', id: id());
    expect(
      () => folders.create('   ', id: id()),
      throwsA(isA<ChatFolderException>()),
    );
    expect(
      () => folders.create('x' * 61, id: id()),
      throwsA(isA<ChatFolderException>()),
    );
    expect(
      () => folders.create(' studium ', id: id()),
      throwsA(isA<ChatFolderException>()),
    );
    expect(
      () => folders.rename(folders.folders.first.id, ''),
      throwsA(isA<ChatFolderException>()),
    );
  });

  test('a chat can sit in several sections and leave each again', () {
    ChatFolders folders = ChatFolders.empty
        .create('Studium', id: 'a')
        .create('Freizeit', id: 'b');
    folders = folders.add('aaaa1111', 'b').add('aaaa1111', 'a');
    // Reported in section order, not in the order they were added.
    expect(folders.foldersOf('aaaa1111'), <String>['a', 'b']);
    folders = folders.remove('aaaa1111', 'a');
    expect(folders.foldersOf('aaaa1111'), <String>['b']);
    folders = folders.remove('aaaa1111', 'b');
    expect(folders.foldersOf('aaaa1111'), isEmpty);
    expect(folders.assignments, isEmpty);
  });

  test('setMembership replaces the sections of a chat', () {
    ChatFolders folders = ChatFolders.empty
        .create('Studium', id: 'a')
        .create('Freizeit', id: 'b')
        .add('aaaa1111', 'a');
    folders = folders.setMembership('aaaa1111', <String>{'b', 'unknown'});
    expect(folders.foldersOf('aaaa1111'), <String>['b']);
    folders = folders.setMembership('aaaa1111', const <String>{});
    expect(folders.foldersOf('aaaa1111'), isEmpty);
  });

  test('adding to an unknown section leaves the chat unfiled', () {
    final ChatFolders folders = ChatFolders.empty
        .create('Studium', id: id())
        .add('aaaa1111', 'nope');
    expect(folders.foldersOf('aaaa1111'), isEmpty);
  });

  test('sections move up and down and stop at the ends', () {
    ChatFolders folders = ChatFolders.empty
        .create('A', id: 'a')
        .create('B', id: 'b')
        .create('C', id: 'c');
    List<String> order() =>
        folders.folders.map((ChatFolder f) => f.id).toList();
    folders = folders.move('c', up: true);
    expect(order(), <String>['a', 'c', 'b']);
    folders = folders.move('a', up: true);
    expect(order(), <String>['a', 'c', 'b']);
    folders = folders.move('a', up: false);
    expect(order(), <String>['c', 'a', 'b']);
    folders = folders.move('b', up: false);
    expect(order(), <String>['c', 'a', 'b']);
  });

  test('sections collapse one by one or all at once', () {
    ChatFolders folders = ChatFolders.empty
        .create('A', id: 'a')
        .create('B', id: 'b');
    folders = folders.toggleCollapsed('a');
    expect(folders.isCollapsed('a'), isTrue);
    expect(folders.isCollapsed('b'), isFalse);
    folders = folders.setAllCollapsed(true);
    expect(folders.isCollapsed('b'), isTrue);
    // "Weitere Chats" collapses with the others.
    expect(folders.isCollapsed(ChatFolders.unfiledId), isTrue);
    folders = folders.setAllCollapsed(false);
    expect(folders.collapsed, isEmpty);
    folders = folders.toggleCollapsed('b').delete('b');
    expect(folders.collapsed, isEmpty);
  });

  test('prune drops chats that were left or deleted', () {
    ChatFolders folders = ChatFolders.empty.create('Studium', id: 'a');
    folders = folders.add('aaaa1111', 'a').add('bbbb2222', 'a');
    folders = folders.prune(<String>{'bbbb2222', 'cccc3333'});
    expect(folders.assignments.keys, <String>['bbbb2222']);
  });

  test('groups chats per section; a chat appears in each of its sections', () {
    ChatFolders folders = ChatFolders.empty
        .create('Studium', id: 'a')
        .create('Freizeit', id: 'b');
    folders = folders.add('aaaa1111', 'a').add('aaaa1111', 'b');
    final Map<String?, List<String>> grouped = folders.group(<String>[
      'aaaa1111',
      'bbbb2222',
    ]);
    expect(grouped['a'], <String>['aaaa1111']);
    expect(grouped['b'], <String>['aaaa1111']);
    expect(grouped[null], <String>['bbbb2222']);
  });

  test('round-trips through JSON and drops malformed data', () {
    ChatFolders folders = ChatFolders.empty
        .create('Studium', id: 'a')
        .create('Freizeit', id: 'b');
    folders = folders
        .add('aaaa1111', 'a')
        .add('aaaa1111', 'b')
        .toggleCollapsed('b');
    expect(ChatFolders.fromJson(folders.toJson()), folders);
    expect(ChatFolders.fromJson('kaputt'), ChatFolders.empty);
    expect(
      ChatFolders.fromJson(<String, Object?>{
        'v': 2,
        'folders': <Object?>[
          <String, Object?>{'id': 'f', 'name': ''},
          3,
        ],
        'assignments': <String, Object?>{
          'aaaa1111': <Object?>['missing'],
        },
        'collapsed': <Object?>['missing', 4],
      }),
      ChatFolders.empty,
    );
  });

  test('reads the single-folder format of earlier versions', () {
    final ChatFolders migrated = ChatFolders.fromJson(<String, Object?>{
      'v': 1,
      'folders': <Object?>[
        <String, Object?>{'id': 'a', 'name': 'Studium'},
      ],
      'assignments': <String, Object?>{'aaaa1111': 'a'},
    });
    expect(migrated.folders.single.name, 'Studium');
    expect(migrated.foldersOf('aaaa1111'), <String>['a']);
  });
}
