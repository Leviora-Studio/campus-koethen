// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'mail_folder.dart';

/// Where a folder of [role] stands when the person has not arranged it:
/// the folders used every day first, the ones that collect what is thrown
/// away last, the person's own folders in between in the server's order.
int _defaultRank(MailFolderRole role) => switch (role) {
  MailFolderRole.inbox => 0,
  MailFolderRole.drafts => 1,
  MailFolderRole.sent => 2,
  MailFolderRole.archive => 3,
  MailFolderRole.plain => 4,
  MailFolderRole.junk => 5,
  MailFolderRole.trash => 6,
};

/// [folders] in the person's own [order] (IMAP paths), then every folder
/// the order does not name — a new one, say — in the default order.
/// Paths of folders that no longer exist are skipped.
List<MailFolder> sortMailFolders(List<MailFolder> folders, List<String> order) {
  final Map<String, int> position = <String, int>{
    for (int i = 0; i < order.length; i++) order[i]: i,
  };
  final List<(int, MailFolder)> indexed = <(int, MailFolder)>[
    for (int i = 0; i < folders.length; i++) (i, folders[i]),
  ];
  indexed.sort(((int, MailFolder) a, (int, MailFolder) b) {
    final int? pa = position[a.$2.path];
    final int? pb = position[b.$2.path];
    if (pa != null && pb != null) return pa.compareTo(pb);
    if (pa != null) return -1;
    if (pb != null) return 1;
    final int byRole = _defaultRank(
      a.$2.role,
    ).compareTo(_defaultRank(b.$2.role));
    // Stable: the server's own order decides between equals.
    return byRole != 0 ? byRole : a.$1.compareTo(b.$1);
  });
  return <MailFolder>[for (final (int, MailFolder) e in indexed) e.$2];
}
