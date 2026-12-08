// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/features/mail/domain/mail_message.dart';
import 'package:campus_koethen/features/mail/presentation/reply_quote.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _png = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, //
]);

ReplyQuote _quote({String? html, Map<String, Uint8List>? images}) => ReplyQuote(
  attribution: 'Am 5. Dez. schrieb Demo <Stura>:',
  original: MailMessageDetail(
    id: '1',
    subject: 'Demo',
    from: const MailAddress(email: 'demo@hs-anhalt.de'),
    to: const <MailAddress>[],
    date: null,
    body: 'Zeile eins\nZeile zwei',
    html: html,
    inlineImages: images ?? const <String, Uint8List>{},
  ),
);

void main() {
  group('ReplyQuote.html', () {
    test('sets the reply as escaped text above the quoted original', () {
      final String html = _quote(
        html: '<html><body><p>Original <b>fett</b></p></body></html>',
      ).html('Danke & <Gruß>\nzweite Zeile');

      expect(html, contains('Danke &amp; &lt;Gruß&gt;<br>zweite Zeile'));
      expect(html, contains('Am 5. Dez. schrieb Demo &lt;Stura&gt;:'));
      expect(html, contains('<blockquote type="cite"'));
      expect(html, contains('<p>Original <b>fett</b></p>'));
      expect(
        html.indexOf('Danke'),
        lessThan(html.indexOf('<blockquote')),
        reason: 'the answer comes first, the history below it',
      );
    });

    test('quotes an original too deep to parse safely as its text', () {
      final String html = _quote(
        html: <String>[
          for (int i = 0; i < 600; i++) '<div><b data-n="$i"></div>',
        ].join(),
      ).html('Danke');

      expect(html, contains('Zeile eins<br>Zeile zwei'));
      expect(html, isNot(contains('data-n')));
    });

    test('quotes a plain-text original line by line', () {
      final String html = _quote().html('Danke');

      expect(html, contains('Zeile eins<br>Zeile zwei'));
    });

    test('carries no script, form or embedded frame of the original', () {
      final String html = _quote(
        html:
            '<body><p>Text</p><script>alert(1)</script>'
            '<iframe src="https://x.example"></iframe><form></form></body>',
      ).html('');

      expect(html, contains('<p>Text</p>'));
      expect(html, isNot(contains('script')));
      expect(html, isNot(contains('iframe')));
      expect(html, isNot(contains('<form')));
    });
  });

  group('ReplyQuote embedded pictures', () {
    test('keeps every picture the original shows, by its content id', () {
      final ReplyQuote quote = _quote(
        html: '<body><img src="cid:Banner@Demo"><p>Text</p></body>',
        images: <String, Uint8List>{'banner@demo': _png},
      );

      expect(quote.html(''), contains('src="cid:banner@demo"'));
      final List<OutgoingInlineImage> images = quote.inlineImages;
      expect(images, hasLength(1));
      expect(images.single.contentId, 'banner@demo');
      expect(images.single.mediaType, 'image/png');
      expect(images.single.bytes, _png);
    });

    test('drops a picture whose bytes the message did not carry', () {
      final ReplyQuote quote = _quote(
        html: '<body><img src="cid:missing@demo"><p>Text</p></body>',
      );

      expect(quote.html(''), isNot(contains('cid:missing@demo')));
      expect(quote.inlineImages, isEmpty);
    });

    test('sends no picture the original does not show', () {
      final ReplyQuote quote = _quote(
        html: '<body><p>Text</p></body>',
        images: <String, Uint8List>{'unused@demo': _png},
      );

      expect(quote.inlineImages, isEmpty);
    });
  });

  group('a forwarded message', () {
    ReplyQuote forward({String? html}) => ReplyQuote(
      attribution: '---------- Weitergeleitete Nachricht ----------\nVon: Demo',
      forwarded: true,
      original: MailMessageDetail(
        id: '1',
        subject: 'Demo',
        from: const MailAddress(email: 'demo@hs-anhalt.de'),
        to: const <MailAddress>[],
        date: null,
        body: 'Zeile eins\nZeile zwei',
        html: html,
      ),
    );

    test('sets the original below the header as it is, unquoted', () {
      expect(
        forward().plainText('Zur Info'),
        'Zur Info\n\n---------- Weitergeleitete Nachricht ----------\n'
        'Von: Demo\n\nZeile eins\nZeile zwei',
      );
    });

    test('shows the original in full, not as a cited quote', () {
      final String html = forward(html: '<body><p>Original</p></body>')
          .html('Zur Info');

      expect(html, isNot(contains('<blockquote')));
      expect(
        html,
        contains('Weitergeleitete Nachricht ----------<br>Von: Demo'),
      );
      expect(html, contains('<p>Original</p>'));
      expect(html.indexOf('Zur Info'), lessThan(html.indexOf('Original')));
    });
  });
}
