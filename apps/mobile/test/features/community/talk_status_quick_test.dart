// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:campus_koethen/features/community/presentation/talk_status_quick.dart';
import 'package:campus_koethen/features/community/presentation/talk_status_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';
import '../../support/pump_app.dart';

// Demo data only.

const TalkCapabilities _withStatus = TalkCapabilities(
  features: <String>{'chat-v2'},
  hasUserStatus: true,
  userStatusEmoji: true,
);

void main() {
  late FakeTalkApi api;

  setUp(() {
    api = FakeTalkApi()
      ..caps = _withStatus
      ..status = const TalkUserStatus(presence: TalkPresence.online);
  });

  List<Override> overrides() => <Override>[
    talkCredentialStoreProvider.overrideWithValue(
      InMemoryNextcloudCredentialStore()..value = demoTalkCredential,
    ),
    talkLocalStoreProvider.overrideWithValue(InMemoryTalkLocalStore()),
    talkApiProvider.overrideWithValue(api),
  ];

  Future<void> openSheet(WidgetTester tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Center(child: OwnStatusButton())),
      overrides: overrides(),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(OwnStatusButton));
    await tester.pumpAndSettle();
  }

  testWidgets('the button names the own state', (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Center(child: OwnStatusButton())),
      overrides: overrides(),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Mein Status: Online')), findsOne);
  });

  testWidgets('the emoji stays clear of the presence mark', (
    WidgetTester tester,
  ) async {
    api.status = const TalkUserStatus(
      presence: TalkPresence.online,
      icon: '☕',
      message: 'Demo: Pause',
    );
    await pumpScreen(
      tester,
      const Scaffold(body: Center(child: OwnStatusButton())),
      overrides: overrides(),
    );
    await tester.pumpAndSettle();

    final Rect emoji = tester.getRect(find.text('☕'));
    final Rect badge = tester.getRect(find.byType(PresenceBadge));
    final Rect overlap = emoji.intersect(badge);
    final double covered = overlap.isEmpty
        ? 0
        : overlap.width * overlap.height / (emoji.width * emoji.height);
    expect(
      covered,
      lessThan(0.1),
      reason: 'the mark may touch the emoji, not cover it',
    );
    // Both remain on the round button, the mark big enough to read.
    final Rect button = tester.getRect(find.byType(OwnStatusButton));
    expect(button.overlaps(badge), isTrue);
    expect(badge.width, greaterThanOrEqualTo(22));
  });

  testWidgets('one tap on a state sets it and closes the sheet', (
    WidgetTester tester,
  ) async {
    await openSheet(tester);
    expect(find.text('Nicht stören'), findsOneWidget);

    await tester.tap(find.text('Abwesend'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('setPresence:away'));
    expect(find.text('Nicht stören'), findsNothing);
  });

  testWidgets('one tap on a suggestion sets it by its id', (
    WidgetTester tester,
  ) async {
    await openSheet(tester);
    await tester.tap(find.text('Demo: In einer Besprechung'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'setPredefinedStatus:meeting');
  });

  testWidgets('an own message can be removed from the sheet', (
    WidgetTester tester,
  ) async {
    api.status = const TalkUserStatus(
      presence: TalkPresence.away,
      icon: '☕',
      message: 'Demo: Pause',
    );
    await openSheet(tester);
    expect(find.textContaining('Demo: Pause'), findsOneWidget);
    await tester.tap(find.byTooltip('Nachricht entfernen'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'clearStatusMessage');
  });
}
