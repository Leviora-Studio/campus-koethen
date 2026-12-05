// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('round trips the selected data locally, including Unicode', () {
    final card = ContactCard({
      ContactField.name: 'Demo · Köthen 📚',
      ContactField.study: 'Demo',
      ContactField.profile: 'https://example.org/demo',
      ContactField.webex: 'https://webex.com/meet/demo',
    });
    final selected = card.select({ContactField.name, ContactField.webex});
    final decoded = ContactCard.decode(selected.encode());
    expect(decoded.fields, selected.fields);
    expect(decoded.talkId, isNull);
    expect(decoded.imageLink, isNull);
  });

  test('image and chat can each be shared independently', () {
    const link = 'https://cloud.hs-anhalt.de/s/DemoToken';
    expect(
      ContactCard.decode(ContactCard({}, talkId: 'demo').encode()).talkId,
      'demo',
    );
    final decoded = ContactCard.decode(
      ContactCard({}, imageLink: link).encode(),
    );
    expect(decoded.imageLink, link);
    expect(decoded.talkId, isNull);
  });

  test('rejects malformed, oversized, foreign and unsafe data', () {
    for (final raw in <String>[
      '',
      'ordinary QR',
      'CKC:1:{',
      'CKC:2:{"name":"Demo"}',
      'CKC:1:{}',
      'CKC:1:{"name":true}',
      'CKC:1:{"secret":"Demo"}',
      'CKC:1:{"talk":"../demo"}',
      'CKC:1:{"talk":"demo\\n"}',
      'CKC:1:{"profile":"javascript:alert(1)"}',
      'CKC:1:{"profile":"https://demo@example.org"}',
      'CKC:1:{"profile":"https://@example.org"}',
      'CKC:1:{"webex":"https://webex.com.example.org/meet/demo"}',
      'CKC:1:{"image":"https://cloud.hs-anhalt.de:444/s/DemoToken"}',
      'CKC:1:{"image":"https://cloud.hs-anhalt.de/s/DemoToken?q=1"}',
      'CKC:1:{"image":"https://cloud.hs-anhalt.de/s/%2F"}',
      'CKC:1:{"image":"https://cloud.hs-anhalt.de/remote.php/dav/files/demo"}',
      'CKC:1:{"name":"${'x' * 2000}"}',
    ]) {
      expect(() => ContactCard.decode(raw), throwsFormatException, reason: raw);
    }
  });
}
