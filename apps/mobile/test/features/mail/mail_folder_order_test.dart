// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/mail/data/mail_cache.dart';
import 'package:campus_koethen/features/mail/domain/mail_folder.dart';
import 'package:campus_koethen/features/mail/domain/mail_folder_order.dart';
import 'package:flutter_test/flutter_test.dart';

const MailFolder _inbox = MailFolder.inbox();
const MailFolder _sent = MailFolder(
  path: 'Sent',
  name: 'Sent',
  role: MailFolderRole.sent,
);
const MailFolder _drafts = MailFolder(
  path: 'Drafts',
  name: 'Drafts',
  role: MailFolderRole.drafts,
);
const MailFolder _trash = MailFolder(
  path: 'Trash',
  name: 'Trash',
  role: MailFolderRole.trash,
);
const MailFolder _junk = MailFolder(
  path: 'Junk',
  name: 'Junk',
  role: MailFolderRole.junk,
);
const MailFolder _archive = MailFolder(
  path: 'Archive',
  name: 'Archive',
  role: MailFolderRole.archive,
);
const MailFolder _projects = MailFolder(path: 'Projekte', name: 'Projekte');
const MailFolder _seminar = MailFolder(path: 'Seminar', name: 'Seminar');

List<String> _paths(List<MailFolder> folders) =>
    folders.map((MailFolder f) => f.path).toList();

void main() {
  group('sortMailFolders', () {
    test('without an own order, special folders lead in a fixed order and '
        'the others keep the server order between them and junk/trash', () {
      final List<MailFolder> server = <MailFolder>[
        _trash,
        _projects,
        _sent,
        _junk,
        _inbox,
        _seminar,
        _archive,
        _drafts,
      ];
      expect(_paths(sortMailFolders(server, const <String>[])), <String>[
        'INBOX',
        'Drafts',
        'Sent',
        'Archive',
        'Projekte',
        'Seminar',
        'Junk',
        'Trash',
      ]);
    });

    test(
      'an own order comes first, unknown folders follow in default order',
      () {
        final List<MailFolder> server = <MailFolder>[
          _inbox,
          _sent,
          _projects,
          _seminar,
          _trash,
        ];
        expect(
          _paths(sortMailFolders(server, const <String>['Seminar', 'INBOX'])),
          <String>['Seminar', 'INBOX', 'Sent', 'Projekte', 'Trash'],
        );
      },
    );

    test('paths of folders that no longer exist are ignored', () {
      expect(
        _paths(
          sortMailFolders(
            <MailFolder>[_inbox, _sent],
            const <String>['Gone', 'Sent'],
          ),
        ),
        <String>['Sent', 'INBOX'],
      );
    });
  });

  group('folder order in the cache', () {
    test('memory cache keeps the order until it is cleared', () async {
      final MemoryMailCache cache = MemoryMailCache();
      expect(await cache.readFolderOrder(), isEmpty);
      await cache.saveFolderOrder(const <String>['Sent', 'INBOX']);
      expect(await cache.readFolderOrder(), <String>['Sent', 'INBOX']);
      await cache.clear();
      expect(await cache.readFolderOrder(), isEmpty);
    });
  });
}
