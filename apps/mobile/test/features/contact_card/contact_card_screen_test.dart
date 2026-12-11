// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/core/theme/app_icons.dart';
import 'package:campus_koethen/core/theme/app_theme.dart';
import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_providers.dart';
import 'package:campus_koethen/features/contact_card/contact_card_screen.dart';
import 'package:campus_koethen/features/contact_card/contact_card_store.dart';
import 'package:campus_koethen/features/contact_card/contact_image_service.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_contact_image.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/layout_audit.dart';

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
    expect(find.text('My contact card'), findsNothing);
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
    // Sharing makes a QR code to scan, not a share sheet: its icon says so.
    final share = find.ancestor(
      of: find.text('Share card'),
      matching: find.byType(FilledButton),
    );
    expect(
      find.descendant(of: share, matching: find.byIcon(AppIcons.qr_code)),
      findsOneWidget,
    );
    expect(find.byIcon(AppIcons.ios_share), findsNothing);
    await tester.ensureVisible(find.text('Edit card'));
    await tester.tap(find.text('Edit card'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(5));
    expectFieldsSpaced(tester);
  });
  testWidgets('an empty own card opens the editor when tapped', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactProfileProvider.overrideWith(
            (ref) async => (card: ContactCard({}), picture: null),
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

    await tester.tap(find.text('Set up your contact card'));
    await tester.pumpAndSettle();

    expect(find.byType(TextFormField), findsNWidgets(5));
  });
  testWidgets('both destinations are equally tall, with room around icons', (
    tester,
  ) async {
    await _openOverview(tester, _SavedCardStore([]));

    final saved = find.ancestor(
      of: find.text('Saved cards'),
      matching: find.byType(ListTile),
    );
    final shares = find.ancestor(
      of: find.text('View profile picture shares'),
      matching: find.byType(ListTile),
    );
    // The one without a second line is no flatter than the other.
    expect(tester.getSize(shares).height, tester.getSize(saved).height);
    final tile = tester.getRect(shares);
    final icon = tester.getRect(
      find.descendant(of: shares, matching: find.byType(DecoratedBox)).first,
    );
    expect(icon.top - tile.top, greaterThanOrEqualTo(12));
    expect(tile.bottom - icon.bottom, greaterThanOrEqualTo(12));
  });
  testWidgets('saved cards are visible together and open directly', (
    tester,
  ) async {
    final store = _SavedCardStore([
      SavedContact(
        id: 'demo-1',
        card: ContactCard({
          ContactField.name: 'Demo · First',
          ContactField.study: 'Demo · Design',
        }),
      ),
      SavedContact(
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
    expect(find.byType(PageView), findsNothing);
    expect(find.text('Demo · First').hitTestable(), findsOneWidget);
    expect(find.text('Demo · Second').hitTestable(), findsOneWidget);
    expect(store.pictureReads, contains('demo-1'));
    final firstRow = find.widgetWithText(ListTile, 'Demo · First');
    final height = tester.getSize(firstRow).height;
    expect(height, inInclusiveRange(48, 112));
    expect(
      tester.getTopLeft(firstRow).dy,
      lessThan(tester.getTopLeft(find.text('Demo · Second')).dy),
    );

    await tester.tap(find.text('Demo · Second'));
    await tester.pumpAndSettle();
    expect(find.text('Open in Webex'), findsOneWidget);
    await tester.ensureVisible(find.text('Delete contact card'));
    await tester.tap(find.text('Delete contact card'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete contact card'));
    await tester.pumpAndSettle();

    expect(find.text('1 card'), findsOneWidget);
    expect(find.text('Demo · First'), findsOneWidget);
    expect(find.text('Demo · Second'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved cards can be found by a case-insensitive search', (
    tester,
  ) async {
    final store = _SavedCardStore([
      SavedContact(
        id: 'demo-1',
        card: ContactCard({ContactField.name: 'Demo · First'}),
      ),
      SavedContact(
        id: 'demo-2',
        card: ContactCard({
          ContactField.name: 'Demo · Second',
          ContactField.study: 'Demo · Design',
        }),
      ),
    ]);
    await _openOverview(tester, store);
    await tester.ensureVisible(find.text('Saved cards'));
    await tester.tap(find.text('Saved cards'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search cards'),
      '  dEsIgN ',
    );
    await tester.pumpAndSettle();
    expect(find.text('Demo · Second'), findsOneWidget);
    expect(find.text('Demo · First'), findsNothing);
    await tester.enterText(find.byType(TextField), 'unknown');
    await tester.pumpAndSettle();
    expect(find.text('No matching cards'), findsOneWidget);
  });

  testWidgets('saved cards come newest first and can be sorted by name', (
    tester,
  ) async {
    final store = _SavedCardStore([
      SavedContact(
        id: 'demo-1',
        card: ContactCard({ContactField.name: 'Demo · Anna'}),
        savedAt: DateTime.utc(2026, 12, 1),
      ),
      SavedContact(
        id: 'demo-2',
        card: ContactCard({ContactField.name: 'Demo · Zora'}),
        savedAt: DateTime.utc(2026, 12, 3),
      ),
      SavedContact(
        id: 'demo-3',
        card: ContactCard({ContactField.name: 'Demo · Mia'}),
        savedAt: DateTime.utc(2026, 12, 2),
      ),
    ]);
    await _openOverview(tester, store);
    await tester.ensureVisible(find.text('Saved cards'));
    await tester.tap(find.text('Saved cards'));
    await tester.pumpAndSettle();

    List<String> order() {
      final names = ['Demo · Anna', 'Demo · Mia', 'Demo · Zora'];
      return names..sort(
        (a, b) => tester
            .getTopLeft(find.text(a))
            .dy
            .compareTo(tester.getTopLeft(find.text(b)).dy),
      );
    }

    expect(order(), ['Demo · Zora', 'Demo · Mia', 'Demo · Anna']);

    await tester.tap(find.byTooltip('Sort cards'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CheckedPopupMenuItem<ContactSort>>(
            find.widgetWithText(
              CheckedPopupMenuItem<ContactSort>,
              'Newest first',
            ),
          )
          .checked,
      isTrue,
    );
    await tester.tap(find.text('Name (A–Z)'));
    await tester.pumpAndSettle();
    expect(order(), ['Demo · Anna', 'Demo · Mia', 'Demo · Zora']);

    await tester.tap(find.byTooltip('Sort cards'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first'));
    await tester.pumpAndSettle();
    expect(order(), ['Demo · Anna', 'Demo · Mia', 'Demo · Zora']);
    await tester.tap(find.byTooltip('Sort cards'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name (Z–A)'));
    await tester.pumpAndSettle();
    expect(order(), ['Demo · Zora', 'Demo · Mia', 'Demo · Anna']);
  });

  testWidgets('assign a local category and filter the saved cards', (
    tester,
  ) async {
    final store = _SavedCardStore([
      SavedContact(
        id: 'demo-1',
        card: ContactCard({ContactField.name: 'Demo · First'}),
      ),
      SavedContact(
        id: 'demo-2',
        card: ContactCard({ContactField.name: 'Demo · Second'}),
      ),
    ]);
    await _openOverview(tester, store);
    await tester.ensureVisible(find.text('Saved cards'));
    await tester.tap(find.text('Saved cards'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demo · First'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assign category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Demo · Project');
    await tester.tap(find.text('Save category'));
    await tester.pumpAndSettle();
    expect((await store.readContacts()).first.category, 'Demo · Project');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter by category'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<Object>, 'Demo · Project'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Demo · First'), findsOneWidget);
    expect(find.text('Demo · Second'), findsNothing);
    expect(find.byType(PageView), findsNothing);
    await tester.enterText(find.byType(TextField), 'Second');
    await tester.pumpAndSettle();
    expect(find.text('No matching cards'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Demo · First'), findsOneWidget);
  });

  testWidgets(
    'picture shares have a separate compact, confirmed management view',
    (tester) async {
      final futureDate = DateTime.now().year + 1;
      await _openOverview(
        tester,
        _SavedCardStore([]),
        publications: [
          ContactImageRecord(
            owner: 'demo',
            filename: 'contact-card-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.png',
            expiry: ContactImageExpiry.parse('$futureDate-03-01'),
          ),
          const ContactImageRecord(
            owner: 'demo',
            filename: 'contact-card-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.png',
          ),
        ],
      );
      expect(find.text('Cleanup pending'), findsNothing);
      expect(find.textContaining('Picture link expires'), findsNothing);
      await tester.ensureVisible(find.text('View profile picture shares'));
      await tester.tap(find.text('View profile picture shares'));
      await tester.pumpAndSettle();

      expect(find.text('Picture shares'), findsOneWidget);
      expect(find.text('Cleanup pending'), findsOneWidget);
      expect(find.textContaining('Picture link expires'), findsOneWidget);
      final firstRow = find.widgetWithText(ListTile, 'Cleanup pending');
      expect(tester.getSize(firstRow).height, lessThanOrEqualTo(64));
      final endShare = find.byTooltip('End picture share');
      expect(endShare, findsNWidgets(2));
      await tester.tap(endShare.first);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Cleanup pending'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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
        SavedContact(
          id: 'demo',
          card: ContactCard({
            ContactField.name: 'Demo · ${'Kontakt' * 8}',
            ContactField.study: 'Demo · ${'Studiengang ' * 8}'.trim(),
          }),
        ),
        SavedContact(
          id: 'demo-2',
          card: ContactCard({ContactField.name: 'Demo · Second'}),
        ),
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
    final secondCard = find.widgetWithText(ListTile, 'Demo · Second');
    await tester.scrollUntilVisible(
      secondCard,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.getSize(secondCard).height, greaterThanOrEqualTo(48));
    await tester.tap(secondCard);
    await tester.pumpAndSettle();
    expect(find.text('Demo · Second'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _openOverview(
  WidgetTester tester,
  _SavedCardStore store, {
  double textScale = 1,
  ThemeMode themeMode = ThemeMode.light,
  List<ContactImageRecord> publications = const [],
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
        contactImagePublicationsProvider.overrideWith(
          (ref) async => publications,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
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
  Future<void> setCategory(String id, String label) async {
    final index = cards.indexWhere((card) => card.id == id);
    final existing = cards[index];
    cards[index] = SavedContact(
      id: id,
      card: existing.card,
      category: label.isEmpty ? null : label,
      savedAt: existing.savedAt,
    );
  }

  @override
  Future<void> deleteContact(String id) async =>
      cards.removeWhere((card) => card.id == id);
}
