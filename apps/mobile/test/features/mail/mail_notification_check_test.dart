// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/mail/domain/mail_notification_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'establishes a baseline and announces each later UID only once',
    () async {
      final _Inbox inbox = _Inbox();
      await inbox.check(lastUid: 10, uids: <int>[8, 9, 10]);
      expect(inbox.delivered, isEmpty);

      await inbox.check(lastUid: 14, uids: <int>[14, 12, 11, 12, 13]);
      await inbox.check(lastUid: 14, uids: <int>[11, 12, 13, 14]);
      expect(inbox.delivered, <int>[11, 12, 13, 14]);

      await inbox.check(lastUid: 15, uids: <int>[11, 12, 13, 14, 15]);
      expect(inbox.delivered, <int>[11, 12, 13, 14, 15]);
    },
  );

  test('a run with a backlog announces only the newest five', () async {
    // Background refresh may not run for a weekend; thirty identical banners,
    // each with a sound on iOS, help no one.
    final _Inbox inbox = _Inbox()..cursor = (uidValidity: 1, lastUid: 10);
    await inbox.check(
      lastUid: 40,
      uids: <int>[for (int uid = 11; uid <= 40; uid++) uid],
    );
    expect(inbox.delivered, <int>[36, 37, 38, 39, 40]);
    expect(inbox.cursor?.lastUid, 40);

    await inbox.check(
      lastUid: 40,
      uids: <int>[for (int uid = 11; uid <= 40; uid++) uid],
    );
    expect(inbox.delivered, hasLength(5));
  });

  test('restarts silently when the mailbox UID validity changes', () async {
    final _Inbox inbox = _Inbox()..cursor = (uidValidity: 1, lastUid: 100);
    await inbox.check(validity: 2, lastUid: 5, uids: <int>[4, 5]);
    await inbox.check(validity: 2, lastUid: 6, uids: <int>[6]);
    expect(inbox.delivered, <int>[6]);
  });

  test('a partial failure retries only the outstanding messages', () async {
    final _Inbox inbox = _Inbox()
      ..cursor = (uidValidity: 1, lastUid: 2)
      ..failOn = 4;
    await expectLater(
      inbox.check(lastUid: 5, uids: <int>[3, 4, 5]),
      throwsStateError,
    );
    expect(inbox.cursor?.lastUid, 3);
    inbox.failOn = null;
    await inbox.check(lastUid: 5, uids: <int>[3, 4, 5]);
    expect(inbox.delivered, <int>[3, 4, 5]);
  });

  test(
    'disabling during fetch prevents both delivery and cursor writes',
    () async {
      final _Inbox inbox = _Inbox()..cursor = (uidValidity: 1, lastUid: 2);
      await inbox.check(lastUid: 3, uids: <int>[3], disableDuringFetch: true);
      expect(inbox.delivered, isEmpty);
      expect(inbox.cursor?.lastUid, 2);
    },
  );
}

class _Inbox {
  MailNotificationCursor? cursor;
  final List<int> delivered = <int>[];
  int? failOn;
  bool enabled = true;

  Future<void> check({
    int validity = 1,
    required int lastUid,
    required List<int> uids,
    bool disableDuringFetch = false,
  }) => checkMailNotifications(
    readCursor: () async => cursor,
    readInbox: (_) async {
      if (disableDuringFetch) enabled = false;
      return MailNotificationChanges(
        cursor: (uidValidity: validity, lastUid: lastUid),
        newUids: uids,
      );
    },
    isCurrent: () async => enabled,
    saveCursor: (MailNotificationCursor next) async => cursor = next,
    notify: (MailNotificationCursor delivery) async {
      final int uid = delivery.lastUid;
      if (uid == failOn) throw StateError('test delivery failure');
      delivered.add(uid);
    },
  );
}
