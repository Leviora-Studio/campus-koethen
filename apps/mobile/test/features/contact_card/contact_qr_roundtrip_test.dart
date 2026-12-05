// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/rendering.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ZXing renders and reads the selected fields locally, with Unicode',
    () async {
      final original = ContactCard(
        {
          ContactField.name: 'Demo · Köthen 📚',
          ContactField.study: 'Ü' * 120,
          ContactField.profile: 'https://example.org/${'x' * 300}',
          ContactField.webex: 'https://webex.com/meet/${'y' * 280}',
        },
        talkId: 'demo',
        imageLink: 'https://cloud.hs-anhalt.de/s/DemoToken',
      );
      final png = await BarcodeStyle.classic.encodePng(
        original.encode(),
        size: 640,
      );
      final barcode = await const BarcodeReader(
        formats: {BarcodeFormat.qrCode},
      ).read(png);
      expect(barcode, isNotNull);
      final scanned = ContactCard.decode(barcode!.text);
      expect(scanned.fields, original.fields);
      expect(scanned.imageLink, original.imageLink);
      expect(scanned.talkId, original.talkId);
    },
  );
}
