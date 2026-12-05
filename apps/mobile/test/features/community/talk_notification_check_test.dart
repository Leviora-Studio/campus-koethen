// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/application/talk_notification_check.dart';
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

void main() {
  late InMemoryTalkLocalStore store;
  late List<TalkNotificationContent> shown;

  setUp(() {
    store = InMemoryTalkLocalStore()
      ..rooms = <TalkRoom>[
        demoRoom('demoopen', 'Offen'),
        TalkRoom(
          token: 'demosens',
          type: TalkRoomType.group,
          displayName: 'Sensibel',
          isSensitive: true,
        ),
      ];
    shown = <TalkNotificationContent>[];
  });

  Future<int> run(List<TalkNotification> pending, {int maxPerRun = 5}) =>
      checkTalkNotifications(
        fetch: () async => pending,
        store: store,
        notify: (TalkNotificationContent c) async => shown.add(c),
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

  test('a failed fetch changes nothing', () async {
    store.notified = <int>[1];
    await expectLater(
      checkTalkNotifications(
        fetch: () async => throw StateError('offline'),
        store: store,
        notify: (TalkNotificationContent c) async => shown.add(c),
        genericTitle: 'T',
        genericBody: 'B',
      ),
      throwsStateError,
    );
    expect(store.notified, <int>[1]);
    expect(shown, isEmpty);
  });

  test('notification ids are stable and in their own range', () {
    expect(talkNotificationSystemId(42), talkNotificationSystemId(42));
    expect(talkNotificationSystemId(42), isNot(talkNotificationSystemId(43)));
    expect(talkNotificationSystemId(42), greaterThanOrEqualTo(0));
  });
}
