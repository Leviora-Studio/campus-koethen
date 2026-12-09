// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/text/html_in_background.dart';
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
        html: '${'<span data-n="1"><div></span>' * 300}x',
      ).html('Danke');

      expect(html, contains('Zeile eins<br>Zeile zwei'));
      expect(html, isNot(contains('data-n')));
    });

    test('quotes formatting a block closed once, not reopened in every '
        'block after it', () {
      final String html = _quote(
        html: <String>[
          for (int i = 0; i < 600; i++) '<div><b title="$i"></div>',
        ].join(),
      ).html('Danke');

      expect(html, contains('<div><b title="599"></b></div>'));
      expect('<b '.allMatches(html), hasLength(600));
    });

    test('drops many elements of an original in linear time', () {
      final ReplyQuote quote = _quote(html: '<p>hi</p>${'<meta>' * 18000}');
      final Stopwatch watch = Stopwatch()..start();

      final String html = quote.html('x');

      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(html, contains('<p>hi</p>'));
      expect(html, isNot(contains('<meta>')));
    });

    test('quotes an original of more nodes than can be laid out as its '
        'text', () {
      final Stopwatch watch = Stopwatch()..start();

      final String html = _quote(html: '<p>hi</p>${'<meta>' * 60000}')
          .html('x');

      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(html, contains('Zeile eins<br>Zeile zwei'));
      expect(html, isNot(contains('<p>hi</p>')));
    });

    test('formats a large original once, off the UI isolate', () async {
      final ReplyQuote quote = _quote(
        html:
            '<p>Original</p>${'<p>Zeile</p>' * 8000}'
            '<img src="cid:logo@demo"><img src="cid:missing@demo">',
        images: <String, Uint8List>{'logo@demo': _png},
      );

      final ReplyQuoteParts parts = await quote.formatted('Danke');

      expect(parts.html, contains('<p>Original</p>'));
      expect(parts.html, contains('src="cid:logo@demo"'));
      expect(parts.html, isNot(contains('missing@demo')));
      expect(parts.inlineImages.single.contentId, 'logo@demo');
      expect(parts.html, quote.html('Danke'));
    });

    test('formats a short original too costly to parse on the spot, in the '
        'background', () async {
      final StringBuffer costly = StringBuffer('<div>' * 60);
      while (costly.length < inlineHtmlParseLimit - 40) {
        costly.write('</h1>');
      }
      costly.write('<p>Original</p>');
      expect(parseHtmlInline(costly.toString()), isNull);

      final ReplyQuoteParts parts = await _quote(html: costly.toString())
          .formatted('Danke');

      expect(parts.html, contains('<p>Original</p>'));
      expect(parts.html, isNot(contains('Zeile eins')));
    });

    test('formats an original too deep to parse as its text', () async {
      final ReplyQuoteParts parts = await _quote(
        html: '${'<span><div></span>' * 3000}x',
      ).formatted('Danke');

      expect(parts.html, contains('Zeile eins<br>Zeile zwei'));
      expect(parts.inlineImages, isEmpty);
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

    test('strips event handlers, unsafe schemes, active tags, styles, '
        'comments and remote tracking images from quotes', () {
      final String html = _quote(
        html:
            '<body>'
            '<!--[if mso]><script>alert(1)</script><![endif]-->'
            '<p onclick="alert(1)" style="background:url(https://evil.example/t)">'
            'Hallo <a href="javascript:alert(1)" onmouseover="x()">BadLink</a> '
            '<a href="https://example.org/ok">GoodLink</a>'
            '</p>'
            '<svg onload="alert(1)"><foreignObject>x</foreignObject></svg>'
            '<math><mtext>m</mtext></math>'
            '<template><p>t</p></template>'
            '<video src="https://evil.example/v.mp4"></video>'
            '<img src="https://tracker.example/pixel.gif" onerror="alert(1)">'
            '<img src="data:image/svg+xml,<svg/>">'
            '<img src="cid:logo@demo" onclick="evil()" alt="Logo">'
            '</body>',
        images: <String, Uint8List>{'logo@demo': _png},
      ).html('Antwort');

      expect(html, contains('Hallo'));
      expect(html, contains('BadLink'));
      expect(html, contains('href="https://example.org/ok"'));
      expect(html, contains('src="cid:logo@demo"'));
      expect(html, contains('alt="Logo"'));
      expect(html, isNot(contains('onclick')));
      expect(html, isNot(contains('onmouseover')));
      expect(html, isNot(contains('onload')));
      expect(html, isNot(contains('onerror')));
      expect(html, isNot(contains('javascript:')));
      expect(html, isNot(contains('tracker.example')));
      expect(html, isNot(contains('evil.example')));
      expect(html, isNot(contains('data:image')));
      expect(html, isNot(contains('<svg')));
      expect(html, isNot(contains('<math')));
      expect(html, isNot(contains('<template')));
      expect(html, isNot(contains('<video')));
      expect(html, isNot(contains('<!--[if mso]')));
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
