// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/theme/app_dimensions.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/domain/talk_capabilities.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:campus_koethen/features/community/domain/talk_user_status.dart';
import 'package:campus_koethen/features/community/presentation/talk_status_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';
import '../../support/pump_app.dart';
import '../../support/layout_audit.dart';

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

  Future<void> pump(WidgetTester tester) async {
    await pumpScreen(tester, const TalkStatusScreen(), overrides: overrides());
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      AppSpacing.xxxl,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('changes the state at once, with a word for each', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    expect(find.text('Mein Status'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Andere sehen dich als offline'), findsOneWidget);
    // Busy needs Nextcloud 30.
    expect(find.text('Beschäftigt'), findsNothing);
    expectFieldsSpaced(tester);

    await tapVisible(tester, find.text('Nicht stören'));
    expect(api.calls, contains('setPresence:dnd'));
    expect(api.status.presence, TalkPresence.dnd);
  });

  testWidgets('a suggestion fills the message and is saved by its id', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    await tapVisible(tester, find.text('Demo: In einer Besprechung'));
    expect(
      find.widgetWithText(TextField, 'Demo: In einer Besprechung'),
      findsOneWidget,
    );
    expect(find.text('1 Stunde'), findsWidgets);

    await tapVisible(tester, find.text('Nachricht speichern'));
    expect(api.calls.last, 'setPredefinedStatus:meeting');
    expect(find.text('Status gespeichert'), findsOneWidget);
  });

  testWidgets('an own message is saved; a changed suggestion is own', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    await tapVisible(tester, find.text('Demo: In einer Besprechung'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Demo: In einer Besprechung'),
      'Demo: Lerngruppe',
    );
    await tapVisible(tester, find.text('Nachricht speichern'));
    expect(api.calls.last, 'setStatusMessage:📅Demo: Lerngruppe');
  });

  testWidgets('the message can be removed', (WidgetTester tester) async {
    api.status = const TalkUserStatus(
      presence: TalkPresence.away,
      icon: '☕',
      message: 'Demo: Pause',
    );
    await pump(tester);
    expect(find.widgetWithText(TextField, 'Demo: Pause'), findsOneWidget);

    await tapVisible(tester, find.text('Nachricht entfernen'));
    expect(api.calls.last, 'clearStatusMessage');
    expect(find.widgetWithText(TextField, 'Demo: Pause'), findsNothing);
    expect(api.status.presence, TalkPresence.away);
  });

  testWidgets('a failed change says so and keeps the state', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    api
      ..failOn = 'setPresence'
      ..error = const TalkFailure(TalkFailureKind.networkUnavailable);
    await tapVisible(tester, find.text('Abwesend'));
    expect(
      find.text('Der Status konnte nicht geändert werden.'),
      findsOneWidget,
    );
    expect(api.status.presence, TalkPresence.online);
    final RadioGroup<TalkPresence> group = tester.widget(
      find.byType(RadioGroup<TalkPresence>),
    );
    expect(group.groupValue, TalkPresence.online);
  });

  testWidgets('says that others on the Nextcloud see the status', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    expect(
      find.textContaining('Andere Personen dort sehen ihn'),
      findsOneWidget,
    );
  });
}
