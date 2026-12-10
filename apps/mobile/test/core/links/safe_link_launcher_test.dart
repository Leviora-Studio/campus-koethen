// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/links/safe_link_launcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SafeLinkLauncher.isAllowed', () {
    test('allows valid https, mailto and tel URIs', () {
      for (final String ok in <String>[
        'https://example.org',
        'https://example.org/path?q=1#sec',
        'mailto:info@hs-anhalt.de',
        'mailto:info@hs-anhalt.de?subject=Hallo&body=Test&cc=team@example.org',
        'tel:+493496110',
        'tel:+49 3496 110',
        'tel:(03496) 67-1000',
      ]) {
        expect(SafeLinkLauncher.isAllowed(ok), isTrue, reason: ok);
      }
    });

    test('rejects disallowed schemes, userinfo, and hostless https', () {
      for (final String bad in <String>[
        'http://example.org',
        'javascript:alert(1)',
        'data:text/html,demo',
        'file:///etc/passwd',
        'campuskoethen://open',
        'https:///no-host',
        'https://hs-anhalt.de@evil.example/login',
        'https://user:pass@example.org/',
        'https://@example.org/',
        'https://:@example.org/',
      ]) {
        expect(SafeLinkLauncher.isAllowed(bad), isFalse, reason: bad);
      }
    });

    test('rejects control characters and Unicode BiDi overrides', () {
      for (final String bad in <String>[
        'https://example.org/path\r\nInjected: 1',
        'https://example.org/path\u0000null',
        'https://example.org/\u202Egpj.exe',
        'https://example.org/\u2066spoof',
        'https://example.org/\u0085c1',
        'https://example.org/\u2028line-sep',
        'mailto:info@hs-anhalt.de\nBcc:evil@example.org',
        'mailto:info:bad@hs-anhalt.de',
        'mailto:info&bad@hs-anhalt.de',
      ]) {
        expect(SafeLinkLauncher.isAllowed(bad), isFalse, reason: bad);
      }
    });

    test('rejects MMI/USSD/DTMF and malformed tel URIs', () {
      for (final String bad in <String>[
        'tel:*#06#',
        'tel:*21*0123456789#',
        'tel:+493496110,1234',
        'tel:+493496110;ext=123',
        'tel://+493496110',
        'tel:+493496110?foo=bar',
        'tel:+493496110#frag',
        'tel:+++',
        'tel:',
      ]) {
        expect(SafeLinkLauncher.isAllowed(bad), isFalse, reason: bad);
      }
    });

    test('rejects unsafe mailto parameters and malformed mailto URIs', () {
      for (final String bad in <String>[
        'mailto:info@hs-anhalt.de?attach=/etc/passwd',
        'mailto:info@hs-anhalt.de?attachment=/tmp/secret',
        'mailto:info@hs-anhalt.de?bcc=leak@evil.example',
        'mailto:info@hs-anhalt.de?ATTACH=/tmp/secret',
        'mailto:not-an-email',
        'mailto:',
        'mailto://info@hs-anhalt.de',
        'mailto:info@hs-anhalt.de#frag',
        'mailto:info@hs-anhalt.de%0D%0ABcc:evil@example.org',
        'mailto:info@hs-anhalt.de%2Cevil@example.org',
        'mailto:info@hs-anhalt.de%E2%80%AE',
        'mailto:info@hs-anhalt.de?subject=Hi%0D%0ABcc:evil@example.org',
        'mailto:info@hs-anhalt.de?cc=not-an-email',
        'mailto:info@hs-anhalt.de?cc=team@example.org%0ABcc:evil@example.org',
        'mailto:info@hs-anhalt.de?body=Hi%00Null',
        'mailto:info@hs-anhalt.de?body=Hi%E2%80%AEspoof',
      ]) {
        expect(SafeLinkLauncher.isAllowed(bad), isFalse, reason: bad);
      }
    });

    test('rejects percent-encoded controls, BiDi overrides and backslashes in https', () {
      for (final String bad in <String>[
        'https://example.org/%0D%0AInjected',
        'https://example.org/?q=%00null',
        'https://example.org/%E2%80%AEgpj.exe',
        'https://evil.example\\@hs-anhalt.de/',
      ]) {
        expect(SafeLinkLauncher.isAllowed(bad), isFalse, reason: bad);
      }
    });

    test('judges percent escapes that are not UTF-8 without throwing', () {
      // Older sites still link with Latin-1 escapes (`k%F6then`). Decoded as
      // UTF-8 they are malformed, which must not surface as an exception in
      // whoever renders the mail, chat message or contact holding the link.
      for (final String ok in <String>[
        'https://example.org/k%F6then',
        'https://example.org/suche?q=%E4pfel',
        'https://example.org/%FF',
      ]) {
        expect(SafeLinkLauncher.isAllowed(ok), isTrue, reason: ok);
      }
      // A stray byte must not hide an encoded control or direction override.
      for (final String bad in <String>[
        'https://example.org/%FF%0D%0AInjected',
        'https://example.org/%FF?q=%00',
        'https://example.org/%E4%E2%80%AEgpj.exe',
      ]) {
        expect(SafeLinkLauncher.isAllowed(bad), isFalse, reason: bad);
      }
    });
  });

  group('telUri', () {
    test('keeps only an optional leading plus and digits', () {
      expect(telUri('+49 (3496) 67-1000')?.toString(), 'tel:+493496671000');
      expect(telUri('03496+67')?.toString(), 'tel:0349667');
      expect(telUri('*#06#'), isNull);
    });
  });
}
