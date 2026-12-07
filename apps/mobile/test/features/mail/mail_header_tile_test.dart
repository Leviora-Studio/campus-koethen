// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/mail_list_density.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/mail/domain/mail_message.dart';
import 'package:campus_koethen/features/mail/presentation/mail_header_tile.dart';
import 'package:campus_koethen/features/mail/presentation/mail_list_density_choice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pump_app.dart';

const String _preview = 'Demo-Vorschau der Nachricht';

Future<void> _pump(WidgetTester tester, MailListDensity density) async {
  final InMemoryKeyValueStore store = InMemoryKeyValueStore();
  await store.setString(PreferenceKeys.mailListDensity, density.storageValue);
  await pumpScreen(
    tester,
    const Scaffold(
      body: MailHeaderTile(
        header: MailMessageHeader(
          id: '1',
          subject: 'Demo-Betreff',
          from: MailAddress(email: 'demo@hs-anhalt.de', name: 'Demo'),
          date: null,
          isSeen: true,
          hasAttachments: false,
        ),
        locale: 'de',
        preview: _preview,
      ),
    ),
    keyValueStore: store,
  );
}

void main() {
  testWidgets('a compact list shows sender and subject only', (
    WidgetTester tester,
  ) async {
    await _pump(tester, MailListDensity.compact);

    expect(find.text('Demo-Betreff'), findsOneWidget);
    expect(find.text(_preview), findsNothing);
  });

  for (final MailListDensity density in <MailListDensity>[
    MailListDensity.standard,
    MailListDensity.comfortable,
  ]) {
    testWidgets('a ${density.name} list shows '
        '${density.previewLines} lines of the text', (
      WidgetTester tester,
    ) async {
      await _pump(tester, density);

      final Text preview = tester.widget<Text>(find.text(_preview));
      expect(preview.maxLines, density.previewLines);
    });
  }

  testWidgets('the choice in the settings sets the list and keeps it', (
    WidgetTester tester,
  ) async {
    final InMemoryKeyValueStore store = InMemoryKeyValueStore();
    final ProviderContainer container = await pumpScreen(
      tester,
      const Scaffold(body: MailListDensityChoice()),
      keyValueStore: store,
    );
    await tester.pumpAndSettle();

    expect(find.text('Vorschau in der Mail-Liste'), findsOneWidget);
    await tester.tap(find.text('Großzügig'));
    await tester.pumpAndSettle();

    expect(
      container.read(settingsProvider).mailListDensity,
      MailListDensity.comfortable,
    );
    expect(store.getString(PreferenceKeys.mailListDensity), 'comfortable');
  });
}
