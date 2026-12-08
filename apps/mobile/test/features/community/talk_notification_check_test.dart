// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:campus_koethen/features/community/application/talk_notification_check.dart';
import 'package:campus_koethen/features/community/data/secure_talk_notification_cursor.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_talk.dart';

// Demo data only, shaped like the Nextcloud notifications API.
TalkNotification _n(int id, String token) => TalkNotification(
  id: id,
  roomToken: token,
  subject: 'Demo Person hat in Demo-Gruppe geschrieben',
  message: 'Demo-Inhalt $id',
  objectType: 'chat',
);

/// Keeps only the newest ids, as the keychain cursor does.
class _BoundedCursor extends InMemoryTalkNotificationCursor {
  @override
  Future<void> write(List<int> ids) async {
    const int max = SecureTalkNotificationCursor.maxIds;
    notified = ids.length > max ? ids.sublist(ids.length - max) : ids;
  }
}

void main() {
  late InMemoryTalkNotificationCursor store;
  late List<TalkRoom> rooms;
  late int roomFetches;
  late List<TalkNotificationContent> shown;

  setUp(() {
    store = InMemoryTalkNotificationCursor();
    rooms = <TalkRoom>[
      demoRoom('demoopen', 'Offen'),
      TalkRoom(
        token: 'demosens',
        type: TalkRoomType.group,
        displayName: 'Sensibel',
        isSensitive: true,
      ),
    ];
    roomFetches = 0;
    shown = <TalkNotificationContent>[];
  });

  Future<List<TalkRoom>> fetchRooms() async {
    roomFetches++;
    return rooms;
  }

  Future<void> noWithdrawal(int id) async => fail('Unexpected withdrawal: $id');

  Future<int> run(List<TalkNotification> pending, {int maxPerRun = 5}) =>
      checkTalkNotifications(
        fetch: () async => pending,
        fetchRooms: fetchRooms,
        seen: store,
        isCurrent: () async => true,
        notify: (TalkNotificationContent c) async => shown.add(c),
        withdraw: noWithdrawal,
        genericTitle: 'GENERIC-TITLE',
        genericBody: 'GENERIC-BODY',
        maxPerRun: maxPerRun,
      );

  test('the first run only records a baseline and shows nothing', () async {
    expect(await run(<TalkNotification>[_n(1, 'demoopen')]), 0);
    expect(shown, isEmpty);
    expect(store.notified, <int>[1]);
  });

  test('new notifications are shown once', () async {
    store.notified = <int>[1];
    final List<TalkNotification> pending = <TalkNotification>[
      _n(1, 'demoopen'),
      _n(2, 'demoopen'),
    ];
    expect(await run(pending), 1);
    expect(shown.single.title, contains('Demo-Gruppe'));
    expect(shown.single.body, 'Demo-Inhalt 2');
    expect(shown.single.token, 'demoopen');
    expect(await run(pending), 0);
    expect(shown, hasLength(1));
  });

  test(
    'sensitive and unknown conversations get only the generic text',
    () async {
      store.notified = <int>[];
      await run(<TalkNotification>[_n(3, 'demosens'), _n(4, 'demounkn')]);
      expect(shown, hasLength(2));
      for (final TalkNotificationContent c in shown) {
        expect(c.title, 'GENERIC-TITLE');
        expect(c.body, 'GENERIC-BODY');
        expect(c.body, isNot(contains('Demo-Inhalt')));
      }
    },
  );

  test('a burst is capped but every id is remembered', () async {
    store.notified = <int>[];
    await run(<TalkNotification>[
      for (int i = 10; i < 20; i++) _n(i, 'demoopen'),
    ], maxPerRun: 3);
    expect(shown.map((TalkNotificationContent c) => c.body), <String>[
      'Demo-Inhalt 17',
      'Demo-Inhalt 18',
      'Demo-Inhalt 19',
    ]);
    expect(store.notified, containsAll(<int>[for (int i = 10; i < 20; i++) i]));
  });

  test(
    'more pending hints than the cursor keeps are not shown again',
    () async {
      // The keychain cursor keeps only the newest ids; the hints it let go of
      // are still pending on the server.
      store = _BoundedCursor();
      final List<TalkNotification> pending = <TalkNotification>[
        for (int i = 1; i <= 600; i++) _n(i, 'demoopen'),
      ];
      expect(await run(pending), 0);

      final List<TalkNotification> withNew = <TalkNotification>[
        ...pending,
        _n(601, 'demoopen'),
      ];
      expect(await run(withNew), 1);
      expect(shown.single.body, 'Demo-Inhalt 601');
      expect(await run(withNew), 0);
      expect(await run(withNew), 0);
      expect(shown, hasLength(1));
    },
  );

  test('the ids of hints no longer pending are let go', () async {
    store.notified = <int>[1, 2, 3];
    expect(
      await run(<TalkNotification>[_n(3, 'demoopen'), _n(4, 'demoopen')]),
      1,
    );
    expect(store.notified, <int>[3, 4]);
  });

  test('a failed fetch changes nothing', () async {
    store.notified = <int>[1];
    await expectLater(
      checkTalkNotifications(
        fetch: () async => throw StateError('offline'),
        fetchRooms: fetchRooms,
        seen: store,
        isCurrent: () async => true,
        notify: (TalkNotificationContent c) async => shown.add(c),
        withdraw: noWithdrawal,
        genericTitle: 'T',
        genericBody: 'B',
      ),
      throwsStateError,
    );
    expect(store.notified, <int>[1]);
    expect(shown, isEmpty);
  });

  test('the room list is asked for only when there is something new', () async {
    store.notified = <int>[1];
    await run(<TalkNotification>[_n(1, 'demoopen')]);
    expect(roomFetches, 0);

    store.notified = null;
    await run(<TalkNotification>[_n(2, 'demoopen')]);
    expect(roomFetches, 0, reason: 'a baseline run shows nothing');
  });

  test(
    'a failed room list falls back to the generic text, never the content',
    () async {
      store.notified = <int>[];
      await checkTalkNotifications(
        fetch: () async => <TalkNotification>[_n(5, 'demoopen')],
        fetchRooms: () async => throw StateError('offline'),
        seen: store,
        isCurrent: () async => true,
        notify: (TalkNotificationContent c) async => shown.add(c),
        withdraw: noWithdrawal,
        genericTitle: 'GENERIC-TITLE',
        genericBody: 'GENERIC-BODY',
      );
      expect(shown.single.title, 'GENERIC-TITLE');
      expect(shown.single.body, 'GENERIC-BODY');
      expect(store.notified, <int>[5]);
    },
  );

  test(
    'a run whose account was signed out meanwhile writes and shows nothing',
    () async {
      // The background engine read the app password before the person signed
      // out in the app; the logout already deleted the remembered ids.
      store.notified = <int>[1];
      final int count = await checkTalkNotifications(
        fetch: () async => <TalkNotification>[_n(2, 'demoopen')],
        fetchRooms: fetchRooms,
        seen: store,
        isCurrent: () async => false,
        notify: (TalkNotificationContent c) async => shown.add(c),
        withdraw: noWithdrawal,
        genericTitle: 'T',
        genericBody: 'B',
      );
      expect(count, 0);
      expect(shown, isEmpty);
      expect(store.notified, <int>[1], reason: 'nothing written');
      expect(store.clears, 0);
    },
  );

  test('a baseline is not recreated after a sign-out either', () async {
    store.notified = null;
    await checkTalkNotifications(
      fetch: () async => <TalkNotification>[_n(2, 'demoopen')],
      fetchRooms: fetchRooms,
      seen: store,
      isCurrent: () async => false,
      notify: (TalkNotificationContent c) async => shown.add(c),
      withdraw: noWithdrawal,
      genericTitle: 'T',
      genericBody: 'B',
    );
    expect(store.notified, isNull);
  });

  test('a sign-out while the ids were written removes them again', () async {
    store.notified = <int>[1];
    int checks = 0;
    final int count = await checkTalkNotifications(
      fetch: () async => <TalkNotification>[_n(2, 'demoopen')],
      fetchRooms: fetchRooms,
      seen: store,
      // Signed in when the run decides to write, gone right after.
      isCurrent: () async => ++checks == 1,
      notify: (TalkNotificationContent c) async => shown.add(c),
      withdraw: noWithdrawal,
      genericTitle: 'T',
      genericBody: 'B',
    );
    expect(count, 0);
    expect(shown, isEmpty);
    expect(store.notified, isNull);
    expect(store.clears, 1);
  });

  test(
    'a sign-out during delivery withdraws the hint and stops the rest',
    () async {
      store.notified = <int>[1];
      bool signedIn = true;
      final List<int> withdrawn = <int>[];
      final int count = await checkTalkNotifications(
        fetch: () async => <TalkNotification>[
          _n(2, 'demoopen'),
          _n(3, 'demoopen'),
          _n(4, 'demoopen'),
        ],
        fetchRooms: fetchRooms,
        seen: store,
        isCurrent: () async => signedIn,
        notify: (TalkNotificationContent c) async {
          shown.add(c);
          // The person signs out while the first hint is being shown.
          signedIn = false;
        },
        withdraw: (int id) async => withdrawn.add(id),
        genericTitle: 'T',
        genericBody: 'B',
      );
      expect(count, 0);
      expect(shown, hasLength(1));
      expect(withdrawn, <int>[shown.single.notificationId]);
    },
  );

  test('notification ids are stable and in their own range', () {
    expect(talkNotificationSystemId(42), talkNotificationSystemId(42));
    expect(talkNotificationSystemId(42), isNot(talkNotificationSystemId(43)));
    expect(talkNotificationSystemId(42), greaterThanOrEqualTo(0));
  });

  // A source guard: Hive keeps one copy of a box per isolate and does not
  // lock the file, so the headless background engine must never open the
  // Talk cache the app itself may have open at the same time.
  test('the background task opens no Hive box', () {
    for (final String path in <String>[
      'lib/features/community/data/talk_notification_runtime.dart',
      'lib/features/community/application/talk_notification_check.dart',
    ]) {
      final List<String> imports = File(path)
          .readAsLinesSync()
          .where((String line) => line.trimLeft().startsWith('import '))
          .map((String line) => line.toLowerCase())
          .toList();
      expect(imports, isNotEmpty, reason: path);
      for (final String forbidden in <String>[
        'encrypted_talk_cache',
        'talk_local_store',
        'encrypted_box',
        'hive',
      ]) {
        expect(
          imports.where((String line) => line.contains(forbidden)),
          isEmpty,
          reason: '$path imports $forbidden',
        );
      }
    }
  });
}
