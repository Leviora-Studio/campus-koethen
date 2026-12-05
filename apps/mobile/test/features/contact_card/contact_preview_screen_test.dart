// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_providers.dart';
import 'package:campus_koethen/features/contact_card/contact_chat.dart';
import 'package:campus_koethen/features/contact_card/contact_card_store.dart';
import 'package:campus_koethen/features/contact_card/contact_preview_screen.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
    Uint8List? picture,
  ) async {
    saved = card;
    this.picture = picture;
  }
}
