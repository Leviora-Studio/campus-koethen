// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/application/talk_status_controller.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';

// Demo data only.

const TalkCapabilities _withStatus = TalkCapabilities(
  features: <String>{'chat-v2'},
  hasUserStatus: true,
  userStatusEmoji: true,
);

void main() {
  late InMemoryNextcloudCredentialStore credentials;
  late FakeTalkApi api;

  setUp(() {
    credentials = InMemoryNextcloudCredentialStore()
      ..value = demoTalkCredential;
    api = FakeTalkApi()..caps = _withStatus;
  });

  ProviderContainer container() {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        talkCredentialStoreProvider.overrideWithValue(credentials),
        talkLocalStoreProvider.overrideWithValue(InMemoryTalkLocalStore()),
        talkApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('without the user_status app there is no status and no call', () async {
    api.caps = demoTalkCapabilities;
    final ProviderContainer c = container();
    expect(await c.read(talkOwnStatusProvider.future), isNull);
    expect(api.calls, isNot(contains('ownStatus')));
  });

  test('reads the own status and changes the state', () async {
    api.status = const TalkUserStatus(
      presence: TalkPresence.online,
      icon: '📚',
      message: 'Demo: Lerngruppe',
    );
    final ProviderContainer c = container();
    final TalkUserStatus? first = await c.read(talkOwnStatusProvider.future);
    expect(first?.presence, TalkPresence.online);

    await c.read(talkOwnStatusProvider.notifier).setPresence(TalkPresence.dnd);
    expect(api.calls, contains('setPresence:dnd'));
    expect(c.read(talkOwnStatusProvider).value?.presence, TalkPresence.dnd);
    // The message stays.
    expect(c.read(talkOwnStatusProvider).value?.message, 'Demo: Lerngruppe');
  });

  test('an own message is trimmed and gets its clear time', () async {
    final ProviderContainer c = container();
    await c.read(talkOwnStatusProvider.future);
    final DateTime now = DateTime(2026, 12, 6, 14);

    await c
        .read(talkOwnStatusProvider.notifier)
        .setMessage(
          icon: '☕',
          message: '  Demo: Kaffeepause  ',
          clear: TalkStatusClear.thirtyMinutes,
          now: now,
        );
    expect(api.calls.last, 'setStatusMessage:☕Demo: Kaffeepause');
    expect(
      c.read(talkOwnStatusProvider).value?.clearAt,
      DateTime(2026, 12, 6, 14, 30),
    );
  });

  test('an empty message clears it instead of setting nothing', () async {
    api.status = const TalkUserStatus(
      presence: TalkPresence.away,
      message: 'Demo: Alt',
    );
    final ProviderContainer c = container();
    await c.read(talkOwnStatusProvider.future);

    await c
        .read(talkOwnStatusProvider.notifier)
        .setMessage(icon: '', message: '   ', clear: TalkStatusClear.never);
    expect(api.calls.last, 'clearStatusMessage');
    expect(c.read(talkOwnStatusProvider).value?.hasMessage, isFalse);
    expect(c.read(talkOwnStatusProvider).value?.presence, TalkPresence.away);
  });

  test('a ready-made message is sent by its id', () async {
    final ProviderContainer c = container();
    await c.read(talkOwnStatusProvider.future);

    await c
        .read(talkOwnStatusProvider.notifier)
        .setPredefined(
          demoPredefinedStatuses.first,
          clear: TalkStatusClear.oneHour,
          now: DateTime(2026, 12, 6, 9),
        );
    expect(api.calls.last, 'setPredefinedStatus:meeting');
    expect(c.read(talkOwnStatusProvider).value?.predefinedId, 'meeting');
    // Nextcloud answers by id only; the emoji of the choice is shown.
    expect(c.read(talkOwnStatusProvider).value?.icon, '📅');
    expect(
      c.read(talkOwnStatusProvider).value?.clearAt,
      DateTime(2026, 12, 6, 10),
    );
  });

  test('a failed change keeps the last status and reports why', () async {
    api.status = const TalkUserStatus(presence: TalkPresence.online);
    final ProviderContainer c = container();
    await c.read(talkOwnStatusProvider.future);
    api
      ..failOn = 'setPresence'
      ..error = const TalkFailure(TalkFailureKind.networkUnavailable);

    await expectLater(
      c.read(talkOwnStatusProvider.notifier).setPresence(TalkPresence.away),
      throwsA(const TalkFailure(TalkFailureKind.networkUnavailable)),
    );
    expect(c.read(talkOwnStatusProvider).value?.presence, TalkPresence.online);
  });

  test('ready-made messages are loaded only with the app on', () async {
    final ProviderContainer c = container();
    expect(
      await c.read(talkPredefinedStatusesProvider.future),
      demoPredefinedStatuses,
    );
    api.caps = demoTalkCapabilities;
    final ProviderContainer off = container();
    expect(await off.read(talkPredefinedStatusesProvider.future), isEmpty);
  });

  test('a ready-made message keeps its emoji when the state changes', () async {
    api.status = const TalkUserStatus(
      presence: TalkPresence.online,
      predefinedId: 'meeting',
    );
    final ProviderContainer c = container();
    // Read without its emoji, as Nextcloud may answer: completed by its id.
    expect((await c.read(talkOwnStatusProvider.future))?.icon, '📅');

    await c.read(talkOwnStatusProvider.notifier).setPresence(TalkPresence.dnd);
    final TalkUserStatus? now = c.read(talkOwnStatusProvider).value;
    expect(now?.presence, TalkPresence.dnd);
    expect(now?.icon, '📅');
    expect(now?.message, isNotEmpty);
  });

  test('reads again a status changed elsewhere', () async {
    final ProviderContainer c = container();
    await c.read(talkOwnStatusProvider.future);
    api.status = const TalkUserStatus(
      presence: TalkPresence.busy,
      predefinedId: 'meeting',
    );
    await c.read(talkOwnStatusProvider.notifier).refresh();
    expect(c.read(talkOwnStatusProvider).value?.presence, TalkPresence.busy);
    expect(c.read(talkOwnStatusProvider).value?.icon, '📅');
  });

  // Nextcloud answers a ready-made message by its id, so the answer waits
  // for the list of ready-made messages. Another Talk session beginning in
  // that moment got the previous account's status shown.
  for (final String call in <String>['setPresence', 'refresh']) {
    test(
      'a status from before an account change is not shown ($call)',
      () async {
        api.status = const TalkUserStatus(
          presence: TalkPresence.online,
          icon: '📅',
          message: 'Demo: Altes Konto',
          predefinedId: 'meeting',
        );
        final ProviderContainer c = container();
        c.listen(talkOwnStatusProvider, (_, _) {});
        await c.read(talkOwnStatusProvider.future);
        final Completer<void> hold = Completer<void>();
        api
          ..gatedCall = 'predefinedStatuses'
          ..callGate = hold;
        // As the status screen does, which shows the ready-made messages.
        c.listen(talkPredefinedStatusesProvider, (_, _) {});
        final TalkOwnStatusController controller = c.read(
          talkOwnStatusProvider.notifier,
        );
        if (call == 'refresh') {
          // A read answers like a change: by the id only.
          api.status = const TalkUserStatus(
            presence: TalkPresence.dnd,
            predefinedId: 'meeting',
          );
        }

        final Future<void> pending = call == 'refresh'
            ? controller.refresh()
            : controller.setPresence(TalkPresence.dnd);
        await pumpEventQueue();
        expect(api.calls.last, 'predefinedStatuses');
        api
          ..gatedCall = null
          ..status = const TalkUserStatus(presence: TalkPresence.away);
        c.read(talkSessionGenerationProvider.notifier).advance();
        final TalkUserStatus? fresh = await c
            .read(talkOwnStatusProvider.future)
            .timeout(const Duration(seconds: 10));
        expect(fresh?.presence, TalkPresence.away);

        hold.complete();
        await pending.timeout(const Duration(seconds: 10));
        final TalkUserStatus? shown = c.read(talkOwnStatusProvider).value;
        expect(shown?.presence, TalkPresence.away);
        expect(shown?.message, isNull);
      },
    );
  }
}
