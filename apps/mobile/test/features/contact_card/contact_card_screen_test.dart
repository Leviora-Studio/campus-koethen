// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/core/theme/app_theme.dart';
import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_providers.dart';
import 'package:campus_koethen/features/contact_card/contact_card_screen.dart';
import 'package:campus_koethen/features/contact_card/contact_card_store.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the overview shows each filled-in field of the own card', (
    tester,
  ) async {
    final card = ContactCard.decode(
      'CKC:1:{"name":"Demo · Kontaktkarte","study":"Demo · Mathematik",'
      '"profile":"https://example.invalid/demo","webex":"https://webex.com/meet/demo"}',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactProfileProvider.overrideWith(
            (ref) async => (card: card, picture: null),
          ),
          savedContactsProvider.overrideWith((ref) async => []),
          contactImagePublicationsProvider.overrideWith((ref) async => []),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ContactCardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Contact cards'), findsOneWidget);
    final panel = find.byType(Card);
    expect(panel, findsOneWidget);
    for (final value in [
      'Demo · Kontaktkarte',
      'Demo · Mathematik',
      'https://webex.com/meet/demo',
    ]) {
      expect(
        find.descendant(of: panel, matching: find.text(value)),
        findsOneWidget,
      );
    }
    expect(find.text('https://example.invalid/demo'), findsNothing);
    expect(find.text('Phone number'), findsNothing);
    expect(find.text('E-mail'), findsNothing);
    await tester.ensureVisible(find.text('Edit card'));
    await tester.tap(find.text('Edit card'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(5));
  });
  testWidgets('browse saved cards separately and open or delete a card', (
    tester,
  ) async {
    final store = _SavedCardStore([
      (
        id: 'demo-1',
        card: ContactCard({
          ContactField.name: 'Demo · First',
          ContactField.study: 'Demo · Design',
        }),
      ),
      (
        id: 'demo-2',
        card: ContactCard({
          ContactField.name: 'Demo · Second',
          ContactField.webex: 'https://webex.com/meet/demo',
        }),
      ),
    ]);
    await _openOverview(tester, store);

    expect(find.text('Demo · Owner'), findsOneWidget);
    expect(find.text('Demo · First'), findsNothing);
    expect(find.text('Demo · Second'), findsNothing);
    expect(find.text('2 cards'), findsOneWidget);
    await tester.ensureVisible(find.text('Saved cards'));
    await tester.tap(find.text('Saved cards'));
    await tester.pumpAndSettle();
    expect(find.text('Card 1 of 2'), findsOneWidget);
    expect(store.pictureReads, contains('demo-1'));

    await tester.drag(find.byType(PageView), const Offset(-550, 0));
    await tester.pumpAndSettle();
    expect(find.text('Card 2 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous card'));
    await tester.pumpAndSettle();
    expect(find.text('Card 1 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next card'));
    await tester.pumpAndSettle();
    expect(find.text('Card 2 of 2'), findsOneWidget);

    await tester.tap(find.text('Demo · Second'));
    await tester.pumpAndSettle();
    expect(find.text('Open in Webex'), findsOneWidget);
    await tester.ensureVisible(find.text('Delete contact card'));
    await tester.tap(find.text('Delete contact card'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete contact card'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Next card'), findsNothing);
    expect(find.text('Demo · First'), findsOneWidget);
    expect(find.text('Demo · Second'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty wallet is reachable and offers scanning', (
    tester,
  ) async {
    await _openOverview(tester, _SavedCardStore([]));
    await tester.ensureVisible(find.text('Saved cards'));
    await tester.tap(find.text('Saved cards'));
    await tester.pumpAndSettle();
    expect(find.text('No saved cards yet'), findsOneWidget);
    expect(find.text('Scan QR code'), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
  });

  testWidgets('the wallet works at 320 dp and 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openOverview(
      tester,
      _SavedCardStore([
        (
          id: 'demo',
          card: ContactCard({
            ContactField.name: 'Demo · ${'Kontakt' * 8}',
            ContactField.study: 'Demo · ${'Studiengang ' * 8}'.trim(),
          }),
        ),
        (id: 'demo-2', card: ContactCard({ContactField.name: 'Demo · Second'})),
      ]),
      textScale: 2,
      themeMode: ThemeMode.dark,
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -420));
    await tester.pumpAndSettle();
    final savedCards = find.text('Saved cards').hitTestable();
    expect(savedCards, findsOneWidget);
    await tester.tap(savedCards);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Card 1 of 2'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    final targetSize = tester.getSize(find.byTooltip('Next card'));
    expect(targetSize.width, greaterThanOrEqualTo(48));
    expect(targetSize.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _openOverview(
  WidgetTester tester,
  _SavedCardStore store, {
  double textScale = 1,
  ThemeMode themeMode = ThemeMode.light,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        contactProfileProvider.overrideWith(
          (ref) async => (
            card: ContactCard({ContactField.name: 'Demo · Owner'}),
            picture: null,
          ),
        ),
        contactCardStoreProvider.overrideWithValue(store),
        contactImagePublicationsProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ContactCardScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _SavedCardStore extends ContactCardStore {
  _SavedCardStore(this.cards)
    : super(EncryptedBox(boxName: 'demo', keyStorageKey: 'demo'));

  final List<SavedContact> cards;
  final List<String> pictureReads = [];

  @override
  Future<List<SavedContact>> readContacts() async => List.of(cards);

  @override
  Future<Uint8List?> readPicture(String id) async {
    pictureReads.add(id);
    return null;
  }

  @override
  Future<void> deleteContact(String id) async =>
      cards.removeWhere((card) => card.id == id);
}
