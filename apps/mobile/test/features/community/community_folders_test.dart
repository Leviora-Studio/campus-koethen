// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int nextId = 0;
  String id() => 'f${nextId++}';

  test('creates, renames and deletes folders; deleting unfiles its chats', () {
    ChatFolders folders = ChatFolders.empty
        .create('Studium', id: id())
        .create('Freizeit', id: id());
    expect(folders.folders.map((ChatFolder f) => f.name), <String>[
      'Studium',
      'Freizeit',
    ]);
    final String studium = folders.folders.first.id;
    folders = folders.assign('aaaa1111', studium).rename(studium, 'Uni');
    expect(folders.folders.first.name, 'Uni');
    expect(folders.folderOf('aaaa1111'), studium);
    folders = folders.delete(studium);
    expect(folders.folders.map((ChatFolder f) => f.name), <String>['Freizeit']);
    expect(folders.folderOf('aaaa1111'), isNull);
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

  test('assigning to an unknown folder or null leaves the chat unfiled', () {
    final ChatFolders folders = ChatFolders.empty
        .create('Studium', id: id())
        .assign('aaaa1111', 'nope');
    expect(folders.folderOf('aaaa1111'), isNull);
  });

  test('prune drops chats that were left or deleted', () {
    ChatFolders folders = ChatFolders.empty.create('Studium', id: id());
    final String folder = folders.folders.single.id;
    folders = folders.assign('aaaa1111', folder).assign('bbbb2222', folder);
    folders = folders.prune(<String>{'bbbb2222', 'cccc3333'});
    expect(folders.assignments, <String, String>{'bbbb2222': folder});
  });

  test('groups chats into folders and "without folder"', () {
    ChatFolders folders = ChatFolders.empty.create('Studium', id: id());
    final String folder = folders.folders.single.id;
    folders = folders.assign('aaaa1111', folder);
    final Map<String?, List<String>> grouped = folders.group(<String>[
      'aaaa1111',
      'bbbb2222',
      'cccc3333',
    ]);
    expect(grouped[folder], <String>['aaaa1111']);
    expect(grouped[null], <String>['bbbb2222', 'cccc3333']);
  });

  test('round-trips through JSON and drops malformed data', () {
    ChatFolders folders = ChatFolders.empty.create('Studium', id: id());
    folders = folders.assign('aaaa1111', folders.folders.single.id);
    expect(ChatFolders.fromJson(folders.toJson()), folders);
    expect(ChatFolders.fromJson('kaputt'), ChatFolders.empty);
    expect(
      ChatFolders.fromJson(<String, Object?>{
        'v': 1,
        'folders': <Object?>[
          <String, Object?>{'id': 'f', 'name': ''},
          3,
        ],
        'assignments': <String, Object?>{'aaaa1111': 'missing'},
      }),
      ChatFolders.empty,
    );
  });
}
