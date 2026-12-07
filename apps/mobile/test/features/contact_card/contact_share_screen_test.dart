// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_providers.dart';
import 'package:campus_koethen/features/contact_card/contact_chat.dart';
import 'package:campus_koethen/features/contact_card/contact_share_screen.dart';
import 'package:campus_koethen/features/contact_card/contact_image_service.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_account_controller.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_contact_image.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/rendering.dart';

final _sessionProvider = NotifierProvider<_Session, TalkContactSession?>(
  _Session.new,
);

class _Session extends Notifier<TalkContactSession?> {
  @override
  TalkContactSession build() => (userId: 'talk-demo', generation: 1);

  void changeAccount() => state = (userId: 'other-demo', generation: 2);
}

class _FileAccount extends NextcloudAccountController {
  @override
  Future<NextcloudAccount?> build() async =>
      const NextcloudAccount(userId: 'files-demo', loginName: 'files-demo');
}

void main() {
  testWidgets(
    'fields are selected by default, the chat contact only on request',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          contactTalkSessionProvider.overrideWith(
            (ref) => ref.watch(_sessionProvider),
          ),
          nextcloudAccountControllerProvider.overrideWith(_FileAccount.new),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ContactShareScreen(
              profile: (
                card: ContactCard({
                  ContactField.name: 'Demo',
                  ContactField.study: 'Demo · Mathematics',
                }),
                picture: Uint8List(1),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final CheckboxListTile chat = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'Include chat contact'),
      );
      // The Talk user ID lets anyone holding the QR code start a chat. It is
      // shared only when the owner ticks it for this card.
      expect(chat.value, isFalse);
      expect(chat.onChanged, isNotNull);
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .where((item) => item != chat)
            .map((item) => item.value),
        everyElement(true),
      );

      await tester.tap(find.text('Degree programme'));
      await tester.tap(find.text('Include profile picture'));
      await tester.tap(find.text('Generate QR code'));
      await tester.pump();
      expect(
        ContactCard.decode(
          tester.widget<BarcodeView>(find.byType(BarcodeView)).data!,
        ).talkId,
        isNull,
      );

      await tester.tap(find.text('Include chat contact'));
      await tester.tap(find.text('Generate QR code'));
      await tester.pump();
      var code = tester.widget<BarcodeView>(find.byType(BarcodeView));
      var card = ContactCard.decode(code.data!);
      expect(card.fields, {ContactField.name: 'Demo'});
      expect(card.talkId, 'talk-demo');
      expect(card.imageLink, isNull);

      container.read(_sessionProvider.notifier).changeAccount();
      await tester.pump();
      code = tester.widget<BarcodeView>(find.byType(BarcodeView));
      card = ContactCard.decode(code.data!);
      expect(card.fields, {ContactField.name: 'Demo'});
      expect(card.talkId, isNull);
    },
  );
  testWidgets('a preselected picture is published only after confirmation', (
    tester,
  ) async {
    final publisher = _ImagePublisher();
    await _openImageShare(tester, publisher);
    await tester.pumpAndSettle();
    expect(publisher.uploads, 0);

    await tester.tap(find.text('Generate QR code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(publisher.uploads, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(publisher.uploads, 0);
    expect(find.byType(BarcodeView), findsNothing);

    await tester.tap(find.text('Generate QR code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Share picture'));
    await tester.pump();
    expect(publisher.uploads, 1);
    final code = tester.widget<BarcodeView>(find.byType(BarcodeView));
    expect(ContactCard.decode(code.data!).imageLink, _ImagePublisher.link);
  });
  for (final (kind, message) in [
    (NextcloudFailureKind.uploadFailed, 'The file could not be uploaded.'),
    (NextcloudFailureKind.shareFailed, 'The public link could not be created.'),
  ]) {
    testWidgets('keeps the QR available and describes picture failure: $kind', (
      tester,
    ) async {
      final publisher = _ImagePublisher(failure: NextcloudFailure(kind));
      await _openImageShare(tester, publisher);
      await tester.tap(find.text('Generate QR code'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Share picture'));
      await tester.pump();
      expect(find.textContaining(message), findsOneWidget);
      final code = tester.widget<BarcodeView>(find.byType(BarcodeView));
      final card = ContactCard.decode(code.data!);
      expect(card.fields, {ContactField.name: 'Demo'});
      expect(card.imageLink, isNull);
    });
  }
}

Future<void> _openImageShare(
  WidgetTester tester,
  _ImagePublisher publisher,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        contactTalkSessionProvider.overrideWithValue(null),
        nextcloudAccountControllerProvider.overrideWith(_FileAccount.new),
        contactImageServiceProvider.overrideWithValue(publisher),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ContactShareScreen(
          profile: (
            card: ContactCard({ContactField.name: 'Demo'}),
            picture: Uint8List(1),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _ImagePublisher implements ContactImageService {
  _ImagePublisher({this.failure});

  final NextcloudFailure? failure;

  static const link = 'https://cloud.hs-anhalt.de/s/DemoToken';

  var uploads = 0;

  @override
  Future<NextcloudContactShare> publish(Uint8List png) async {
    uploads++;
    if (failure case final error?) throw error;
    return NextcloudContactShare(
      link: Uri.parse(link),
      expiry: ContactImageExpiry.afterCreation(DateTime.now()),
      shareId: 7,
    );
  }

  @override
  Future<void> cleanup() async {}

  @override
  Future<void> remove(ContactImageRecord record) =>
      throw UnsupportedError('Unexpected removal');

  @override
  Future<Uint8List> download(Uri link) =>
      throw UnsupportedError('Unexpected download');
}
