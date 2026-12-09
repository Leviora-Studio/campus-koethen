// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/canteen/presentation/canteen_card_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

const MethodChannel _channel = MethodChannel('campus_koethen/mensa_card');

Future<void> _openSheet(WidgetTester tester) async {
  await pumpScreen(
    tester,
    Builder(
      builder: (BuildContext context) => TextButton(
        onPressed: () => showCanteenCardSheet(context),
        child: const Text('open'),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the stored balance can be deleted from the sheet', (
    WidgetTester tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'canteen.card.last_balance.v1':
          '{"cents":1234,"readAt":"2026-06-01T10:00:00.000Z"}',
    });
    await _openSheet(tester);
    expect(find.textContaining('12,34'), findsOneWidget);

    await tester.tap(find.text('Gespeichertes Guthaben löschen'));
    await tester.pumpAndSettle();

    expect(find.textContaining('12,34'), findsNothing);
    expect(find.text('Gespeichertes Guthaben löschen'), findsNothing);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  testWidgets('a cancel the platform refuses is no unhandled error', (
    WidgetTester tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final TestDefaultBinaryMessenger messenger =
        tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    messenger.setMockMethodCallHandler(_channel, (MethodCall call) async {
      if (call.method == 'cancel') throw PlatformException(code: 'notRunning');
      // The scan never answers: the sheet stays in its scanning state.
      return Future<Object?>.delayed(const Duration(days: 1));
    });
    await _openSheet(tester);

    await tester.tap(find.text('Karte scannen'));
    await tester.pump();
    await tester.tap(find.text('Scan abbrechen'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    // Let the pending scan timer of the fake go.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(days: 2));
  });
}
