// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/documents/document_viewer_screen.dart';
import 'package:campus_koethen/features/mail/domain/mail_image_source.dart';
import 'package:campus_koethen/features/mail/domain/mail_message.dart';
import 'package:campus_koethen/features/mail/presentation/mail_attachment_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import "package:campus_koethen/core/theme/app_dimensions.dart";
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../support/crafted_images.dart';
import '../../support/pump_app.dart';

/// A valid 1×1 transparent PNG, so Image.memory decodes without error.
const List<int> _pngBytes = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];

void main() {
  group('MailAttachmentView', () {
    testWidgets('an image attachment is one row with a small thumbnail', (
      WidgetTester tester,
    ) async {
      final attachment = MailAttachment(
        filename: 'foto.png',
        mediaType: 'image/png',
        bytes: Uint8List.fromList(_pngBytes),
        sizeBytes: _pngBytes.length,
      );

      await pumpScreen(
        tester,
        Scaffold(body: MailAttachmentView(attachment: attachment)),
      );
      await tester.pumpAndSettle();

      expect(find.text('foto.png'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.byIcon(AppIcons.ios_share), findsOneWidget);
      // The picture sits small in the row; the full size opens on a tap.
      expect(
        tester.getSize(find.byType(Image)).height,
        lessThanOrEqualTo(AppSizes.listAvatar),
      );
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a picture too large to decode gets no thumbnail', (
      WidgetTester tester,
    ) async {
      final Uint8List bytes = hugePng(8000, 8000);
      final attachment = MailAttachment(
        filename: 'bombe.png',
        mediaType: 'image/png',
        bytes: bytes,
        sizeBytes: bytes.length,
      );

      await pumpScreen(
        tester,
        Scaffold(body: MailAttachmentView(attachment: attachment)),
      );
      await tester.pumpAndSettle();

      expect(find.text('bombe.png'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(AppIcons.image_outlined), findsOneWidget);
    });

    testWidgets('a picture decoded whole before it is scaled down gets a '
        'thumbnail only when small: a JPEG is decoded small', (
      WidgetTester tester,
    ) async {
      // A PNG is decoded at full size, whatever size is asked for; a JPEG
      // straight at a fraction of it. Nine megapixels of PNG are 36 MiB.
      final Uint8List png = hugePng(3000, 3000);
      final Uint8List jpeg = Uint8List.fromList(<int>[
        0xFF, 0xD8, // start of image
        0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x0B, 0xB8, 0x0F, 0xA0, 0x01, 0, 0, 0,
      ]);
      expect(mailPicturePixels(jpeg), 4000 * 3000);

      await pumpScreen(
        tester,
        Scaffold(
          body: Column(
            children: <Widget>[
              MailAttachmentView(
                attachment: MailAttachment(
                  filename: 'bildschirm.png',
                  mediaType: 'image/png',
                  bytes: png,
                  sizeBytes: png.length,
                ),
              ),
              MailAttachmentView(
                attachment: MailAttachment(
                  filename: 'foto.jpg',
                  mediaType: 'image/jpeg',
                  bytes: jpeg,
                  sizeBytes: jpeg.length,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'bildschirm.png'),
          matching: find.byType(Image),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'foto.jpg'),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
      expect(mailThumbnailAllowed(hugePng(2000, 2000)), isTrue);
    });

    testWidgets('shows understandable placeholder for corrupt image bytes', (
      WidgetTester tester,
    ) async {
      final attachment = MailAttachment(
        filename: 'corrupted.png',
        mediaType: 'image/png',
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
        sizeBytes: 5,
      );

      await pumpScreen(
        tester,
        Scaffold(body: MailAttachmentView(attachment: attachment)),
      );
      await tester.pumpAndSettle();

      expect(find.text('corrupted.png'), findsOneWidget);
      expect(find.byIcon(AppIcons.broken_image_outlined), findsOneWidget);
      // No large notice block: the row's badge says it.
      expect(
        find.text('Für diesen Anhang ist keine Vorschau möglich.'),
        findsNothing,
      );
    });

    testWidgets('shows non-image attachments without inline preview', (
      WidgetTester tester,
    ) async {
      const attachment = MailAttachment(
        filename: 'dokument.pdf',
        mediaType: 'application/pdf',
        sizeBytes: 1024,
      );

      await pumpScreen(
        tester,
        const Scaffold(body: MailAttachmentView(attachment: attachment)),
      );
      await tester.pumpAndSettle();

      expect(find.text('dokument.pdf'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(AppIcons.description_outlined), findsOneWidget);
      // The type as people know it, not the raw media type.
      expect(find.textContaining('PDF ·'), findsOneWidget);
      expect(find.textContaining('application/pdf'), findsNothing);
    });

    test('names attachment types the way people know them', () {
      String label(String filename, String type) => mailAttachmentTypeLabel(
        MailAttachment(filename: filename, mediaType: type),
      );

      expect(label('Bericht.docx', 'application/octet-stream'), 'DOCX');
      expect(label('2', 'image/jpeg'), 'JPEG');
      expect(label('anhang', 'application/vnd.ms-excel'), 'MS-EXCEL');
      expect(
        label('daten', 'application/octet-stream'),
        'application/octet-stream',
      );
    });

    testWidgets('tapping downloaded attachment opens document viewer', (
      WidgetTester tester,
    ) async {
      final attachment = MailAttachment(
        filename: 'foto.png',
        mediaType: 'image/png',
        bytes: Uint8List.fromList(_pngBytes),
        sizeBytes: _pngBytes.length,
      );

      await pumpScreen(
        tester,
        Scaffold(body: MailAttachmentView(attachment: attachment)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('foto.png'));
      await tester.pumpAndSettle();

      expect(find.byType(DocumentViewerScreen), findsOneWidget);
    });

    testWidgets('a picture too large to decode opens as one without a '
        'preview', (WidgetTester tester) async {
      // Opened on purpose, a picture may be as large as a phone's camera
      // takes it; 9000 × 9000 pixels from a 20 KB PNG are no photo.
      final Uint8List bytes = hugePng(9000, 9000);
      final attachment = MailAttachment(
        filename: 'bombe.png',
        mediaType: 'image/png',
        bytes: bytes,
        sizeBytes: bytes.length,
      );

      await pumpScreen(
        tester,
        Scaffold(body: MailAttachmentView(attachment: attachment)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('bombe.png'));
      await tester.pumpAndSettle();
      final Finder unavailable = find.text(
        'Für diese Datei ist keine Vorschau möglich.',
      );
      await decodeUntil(tester, unavailable);

      expect(find.byType(DocumentViewerScreen), findsOneWidget);
      expect(unavailable, findsOneWidget);
    });

    testWidgets('a missing download callback shows a retryable failure', (
      WidgetTester tester,
    ) async {
      const attachment = MailAttachment(
        filename: 'nicht_geladen.pdf',
        mediaType: 'application/pdf',
        sizeBytes: 1024,
      );

      await pumpScreen(
        tester,
        const Scaffold(body: MailAttachmentView(attachment: attachment)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('nicht_geladen.pdf'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Der Anhang konnte nicht geladen werden. Bitte versuche es erneut.',
        ),
        findsOneWidget,
      );
    });
  });
}
