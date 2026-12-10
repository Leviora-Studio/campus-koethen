// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/core/documents/document_share_service.dart';
import 'package:campus_koethen/core/documents/document_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

String _shownText(WidgetTester tester) =>
    tester.widget<SelectableText>(find.byType(SelectableText)).data!;

void main() {
  group('a text file', () {
    testWidgets('is shown whole when it is short', (WidgetTester tester) async {
      await pumpScreen(
        tester,
        DocumentViewerScreen(
          document: AppDocument(
            filename: 'demo.txt',
            mediaType: 'text/plain',
            bytes: utf8.encode('Demo-Zeile 1\nDemo-Zeile 2 – äöü'),
          ),
        ),
      );

      expect(_shownText(tester), 'Demo-Zeile 1\nDemo-Zeile 2 – äöü');
      expect(find.textContaining('nur den Anfang'), findsNothing);
    });

    testWidgets('from someone else, of letters with no place to break, opens '
        'at once with its beginning', (WidgetTester tester) async {
      // A mail attachment, Talk or Moodle file of any sender: the line
      // breaker searches an unbreakable run again for every line it cuts,
      // and the viewer took a mebibyte in one paragraph — 53 seconds.
      final String text = 'ä${'A' * (400 * 1024)}';
      final Stopwatch watch = Stopwatch()..start();
      await pumpScreen(
        tester,
        DocumentViewerScreen(
          document: AppDocument(
            filename: 'demo.txt',
            mediaType: 'text/plain',
            bytes: utf8.encode(text),
          ),
        ),
      );

      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      final String shown = _shownText(tester).replaceAll('​', '');
      expect(shown.length, lessThan(text.length));
      expect(text.startsWith(shown), isTrue);
      expect(
        find.text('Die Vorschau zeigt nur den Anfang dieser Datei.'),
        findsOneWidget,
      );
    });

    testWidgets('is never cut inside a character', (WidgetTester tester) async {
      final String text = '€' * (200 * 1024);
      await pumpScreen(
        tester,
        DocumentViewerScreen(
          document: AppDocument(
            filename: 'demo.txt',
            mediaType: 'text/plain',
            bytes: utf8.encode(text),
          ),
        ),
      );

      final String shown = _shownText(tester).replaceAll('​', '');
      expect(shown, isNot(contains('�')));
      expect(text.startsWith(shown), isTrue);
    });
  });

  testWidgets('a share that fails says so instead of failing silently', (
    WidgetTester tester,
  ) async {
    await pumpScreen(
      tester,
      DocumentViewerScreen(
        document: AppDocument(
          filename: 'demo.txt',
          mediaType: 'text/plain',
          bytes: utf8.encode('Demo'),
        ),
        shareService: DocumentShareService(
          temporaryDirectory: () async =>
              throw const FileSystemException('Demo: kein Speicherplatz'),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Teilen oder speichern'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.text('Das Dokument konnte nicht geteilt werden.'),
      findsOneWidget,
    );
  });

  testWidgets('sanitises BiDi and traversal sequences in the viewer title', (
    WidgetTester tester,
  ) async {
    await pumpScreen(
      tester,
      DocumentViewerScreen(
        document: AppDocument(
          filename: '../invoice_\u202Efdp.exe',
          mediaType: 'text/plain',
          bytes: utf8.encode('Demo'),
        ),
      ),
    );

    expect(find.text('invoice_fdp.exe'), findsOneWidget);
    expect(find.textContaining('\u202E'), findsNothing);
  });
}
