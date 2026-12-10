// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('round trips the selected data locally, including Unicode', () {
    final card = ContactCard({
      ContactField.name: 'Demo · Köthen 📚',
      ContactField.study: 'Demo',
      ContactField.webex: 'https://webex.com/meet/demo',
    });
    final selected = card.select({ContactField.name, ContactField.webex});
    final decoded = ContactCard.decode(selected.encode());
    expect(decoded.fields, selected.fields);
    expect(decoded.talkId, isNull);
    expect(decoded.imageLink, isNull);
  });

  test('round trips a Webex one-to-one app link', () {
    for (final demoLink in [
      'webexteams://im?email=demo@example.invalid',
      'webexteams://im?email=demo%2Btest%40example.invalid',
    ]) {
      final card = ContactCard({ContactField.webex: demoLink});
      final scanned = ContactCard.decode(card.encode());
      expect(scanned.fields[ContactField.webex], demoLink);
    }
  });

  test('a Webex web link whose path does not decode is not accepted', () {
    // The form validator asks accepts() directly: it must answer, not throw.
    for (final demoLink in [
      'https://demo.webex.com/%FF',
      'https://webex.com/meet/k%F6then',
    ]) {
      expect(ContactField.webex.accepts(demoLink), isFalse, reason: demoLink);
    }
    expect(ContactField.webex.accepts('https://webex.com/meet/demo'), isTrue);
  });

  test('Webex app links accept only the one-to-one email action', () {
    for (final demoLink in [
      'webexteams://im?space=demo',
      'webexteams://meet?email=demo@example.invalid',
      'webexteams://im:80?email=demo@example.invalid',
      'webexteams://other@im?email=demo@example.invalid',
      'webexteams://im/?email=demo@example.invalid',
      'webexteams://im?email=demo@example.invalid&space=demo',
      'webexteams://im?email=demo@example.invalid&email=demo@example.invalid',
      'webexteams://im?email=demo@example.invalid#demo',
      'webexteams://im?email=demo%0A@example.invalid',
      'webexteams://im?email=demo%26space@example.invalid',
      'webexteams://im?email=demo%FF@example.invalid',
      'webexteams://im?email=demo%ZZ@example.invalid',
    ]) {
      expect(
        () => ContactCard({ContactField.webex: demoLink}),
        throwsFormatException,
        reason: demoLink,
      );
    }
  });

  test('legacy profile links are discarded when importing and sharing', () {
    final imported = ContactCard.decode(
      'CKC:1:{"name":"Demo","profile":"https://example.invalid/demo"}',
    );
    expect(imported.fields, {ContactField.name: 'Demo'});
    expect(imported.encode(), 'CKC:1:{"name":"Demo"}');
    expect(
      () => ContactCard.decode(
        'CKC:1:{"profile":"https://example.invalid/demo"}',
      ),
      throwsFormatException,
    );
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
      'CKC:1:{"email":"evil?subject=x@example.org"}',
      'CKC:1:{"email":"a,b@example.org"}',
      'CKC:1:{"email":"a<b@example.org"}',
      'CKC:1:{"name":"${'x' * 2000}"}',
      'CKC:1:{"email":"a@b.de,victim@evil.example"}',
      'CKC:1:{"email":"a@b.de;victim@evil.example"}',
      'CKC:1:{"email":"<a@b.de>"}',
      'CKC:1:{"email":"a%2Cb@c.de"}',
    ]) {
      expect(() => ContactCard.decode(raw), throwsFormatException, reason: raw);
    }
  });
}
