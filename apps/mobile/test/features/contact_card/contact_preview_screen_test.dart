// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/app/app_routes.dart';
import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_providers.dart';
import 'package:campus_koethen/features/contact_card/contact_chat.dart';
import 'package:campus_koethen/features/contact_card/contact_card_store.dart';
import 'package:campus_koethen/features/contact_card/contact_preview_screen.dart';
import 'package:campus_koethen/features/mail/presentation/compose_draft.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('a scanned card only starts Talk after an explicit tap', (
    tester,
  ) async {
    var calls = 0;
    final store = _ContactStore();
    final card = ContactCard.decode(
      'CKC:1:{"name":"Demo","talk":"demo","image":"https://cloud.hs-anhalt.de/s/DemoToken"}',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactCardStoreProvider.overrideWithValue(store),
          contactChatActionProvider.overrideWithValue((id) async {
            expect(id, 'demo');
            calls++;
            return const ContactChatNeedsLogin();
          }),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ContactPreviewScreen(card: card),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Demo'), findsOneWidget);
    expect(find.text('Load profile picture'), findsOneWidget);
    expect(find.textContaining('unverified'), findsNothing);
    expect(calls, 0);
    await tester.ensureVisible(find.text('Save card'));
    await tester.tap(find.text('Save card'));
    await tester.pumpAndSettle();
    expect(store.saved?.talkId, 'demo');
    expect(store.saved?.imageLink, card.imageLink);
    expect(store.picture, isNull);
    expect(calls, 0);
    await tester.ensureVisible(find.text('Chat in Campus Köthen'));
    await tester.tap(find.text('Chat in Campus Köthen'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Connect Nextcloud Talk'), findsOneWidget);
    expect(find.text('Demo'), findsOneWidget);
  });
  testWidgets('the address and email action open a prefilled in-app draft', (
    tester,
  ) async {
    const demoAddress = 'demo@example.invalid';
    ComposeDraft? draft;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ContactPreviewScreen(
            card: ContactCard({
              ContactField.name: 'Demo',
              ContactField.email: demoAddress,
            }),
          ),
        ),
        GoRoute(
          path: AppRoutes.mailCompose,
          builder: (_, state) {
            draft = state.extra as ComposeDraft?;
            return const Scaffold();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(draft, isNull);
    await tester.tap(find.text(demoAddress));
    await tester.pumpAndSettle();
    expect(draft?.to, [demoAddress]);
    router.pop();
    await tester.pumpAndSettle();
    draft = null;
    await tester.tap(find.text('Write email'));
    await tester.pumpAndSettle();
    expect(draft?.to, [demoAddress]);
  });

  testWidgets('the Webex address opens only after tapping it', (tester) async {
    const link = 'https://webex.com/meet/demo';
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ContactPreviewScreen(
            card: ContactCard({
              ContactField.name: 'Demo',
              ContactField.webex: link,
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text(link));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'launch');
    expect(calls.single.arguments['url'], link);
    expect(calls.single.arguments['useWebView'], isFalse);
    await tester.tap(find.text('Open in Webex'));
    await tester.pumpAndSettle();
    expect(calls.length, 2);
  });

  testWidgets('contact actions share one size and leave space between them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ContactPreviewScreen(
            card: ContactCard({
              ContactField.name: 'Demo',
              ContactField.email: 'demo@example.invalid',
              ContactField.webex: 'https://webex.com/meet/demo',
            }, talkId: 'demo'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final actions = [
      for (final label in [
        'Write email',
        'Chat in Campus Köthen',
        'Open in Webex',
      ])
        find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton,
          ),
        ),
    ];
    final size = tester.getSize(actions.first);
    expect(size.height, closeTo(48, 1));
    for (final (index, action) in actions.indexed) {
      expect(tester.getSize(action), size);
      if (index > 0) {
        expect(
          tester.getTopLeft(action).dy -
              tester.getBottomLeft(actions[index - 1]).dy,
          greaterThanOrEqualTo(12),
        );
      }
    }
    expect(find.byIcon(Icons.open_in_new), findsNothing);
    expect(find.byIcon(Icons.arrow_forward), findsNothing);
  });

  testWidgets('a contact card remains scrollable at 320 dp and 200% text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: ContactPreviewScreen(
            card: ContactCard({
              ContactField.name: 'Demo · ${'Kontakt' * 8}',
              ContactField.study: 'Demo · ${'Studiengang ' * 8}'.trim(),
              ContactField.webex: 'https://webex.com/meet/${'demo' * 59}',
            }, talkId: 'demo'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save card'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });
}

class _ContactStore extends ContactCardStore {
  _ContactStore() : super(EncryptedBox(boxName: 'demo', keyStorageKey: 'demo'));

  ContactCard? saved;
  Uint8List? picture;

  @override
  Future<void> saveContact(
    String id,
    ContactCard card,
    Uint8List? picture, {
    DateTime? now,
  }) async {
    saved = card;
    this.picture = picture;
  }
}
