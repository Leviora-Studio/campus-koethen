// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_providers.dart';
import 'package:campus_koethen/features/contact_card/contact_chat.dart';
import 'package:campus_koethen/features/contact_card/contact_share_screen.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_account_controller.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:flutter/material.dart';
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
    'QR uses only selected fields and drops the Talk ID on account change',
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
                card: ContactCard({ContactField.name: 'Demo'}),
                picture: Uint8List(1),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .map((item) => item.value),
        everyElement(false),
      );

      await tester.tap(find.text('Display name'));
      await tester.tap(find.text('Include chat contact'));
      await tester.tap(find.text('Generate QR code'));
      await tester.pump();
      var code = tester.widget<BarcodeView>(find.byType(BarcodeView));
      var card = ContactCard.decode(code.data!);
      expect(card.fields[ContactField.name], 'Demo');
      expect(card.talkId, 'talk-demo');
      expect(card.imageLink, isNull);

      container.read(_sessionProvider.notifier).changeAccount();
      await tester.pump();
      code = tester.widget<BarcodeView>(find.byType(BarcodeView));
      card = ContactCard.decode(code.data!);
      expect(card.fields[ContactField.name], 'Demo');
      expect(card.talkId, isNull);
    },
  );
}
