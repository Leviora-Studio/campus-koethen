import 'package:campus_koethen/features/mail/data/html_to_text.dart';
import 'package:campus_koethen/features/mail/domain/mail_html_limits.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [work] and fails when it takes longer than a linear pass may.
T _linear<T>(T Function() work) {
  final Stopwatch watch = Stopwatch()..start();
  final T result = work();
  expect(
    watch.elapsed,
    lessThan(const Duration(seconds: 2)),
    reason: 'any sender can mail this body; it must not freeze the app',
  );
  return result;
}

void main() {
  test('normalizes excessive blank lines in a plain-text mail', () {
    expect(
      normalizeMailBody('Hallo\r\n  \r\n\r\n\r\nWelt  \r\n'),
      'Hallo\n\nWelt',
    );
  });

  test('keeps one paragraph break in HTML-derived mail', () {
    expect(
      htmlToPlainText('<div>Hallo</div><div><br></div><div>Welt</div>'),
      'Hallo\n\nWelt',
    );
  });

  group('character references (C-11)', () {
    test('decodes named entities beyond the basic six', () {
      expect(
        htmlToPlainText('<p>Pr&uuml;fung &ndash; Gr&ouml;&szlig;e &euro;</p>'),
        'Prüfung – Größe €',
      );
    });

    test('decodes decimal and hexadecimal references', () {
      expect(
        htmlToPlainText('<p>&#8364; &#x20AC; &#X27;x&#x27; &#39;y&#39;</p>'),
        "€ € 'x' 'y'",
      );
    });

    test('decodes exactly once: an escaped entity stays literal', () {
      expect(
        htmlToPlainText('<p>&amp;lt;b&amp;gt; &amp;amp;</p>'),
        '&lt;b&gt; &amp;',
      );
    });

    test('decoded angle brackets remain plain text, never markup', () {
      expect(
        htmlToPlainText('<p>&lt;script&gt;alert(1)&lt;/script&gt;</p>'),
        '<script>alert(1)</script>',
      );
    });

    test('a stray angle bracket and an unknown entity survive verbatim', () {
      expect(
        htmlToPlainText('<p>3 < 4 &amp; AT&T &unknownthing;</p>'),
        '3 < 4 & AT&T &unknownthing;',
      );
    });

    test('a non-breaking space still becomes an ordinary space', () {
      expect(htmlToPlainText('<p>Raum&nbsp;A&#160;101</p>'), 'Raum A 101');
    });

    test('a reference too large for any character is the replacement '
        'character, not a mail that cannot be opened', () {
      expect(htmlToPlainText('<p>a&#99999999999999999999;b</p>'), 'a\uFFFDb');
      expect(htmlToPlainText('<p>a&#xFFFFFFFFFFFFFFFFFFFF;b</p>'), 'a\uFFFDb');
      expect(htmlToPlainText('<p>&#00000000000000000065;</p>'), 'A');
    });
  });

  group('comments', () {
    test('are dropped with every tag inside them, Outlook\'s conditional '
        'ones too', () {
      expect(
        htmlToPlainText(
          '<p>Vorher</p><!-- <p>versteckt</p> --><p>Nachher</p>'
          '<!--[if mso]><table><tr><td>Nur Outlook</td></tr></table>'
          '<![endif]-->',
        ),
        'Vorher\nNachher',
      );
    });

    test('an unclosed one hides the rest, as in a browser', () {
      expect(htmlToPlainText('<p>Sichtbar</p><!-- <p>weg</p>'), 'Sichtbar');
    });

    test('an empty one closes at once, as in a browser', () {
      expect(htmlToPlainText('a<!-->b<!--->c'), 'abc');
    });

    test('many unclosed openers stay linear', () {
      expect(_linear(() => htmlToPlainText('x${'<!--' * 50000}')), 'x');
      expect(
        _linear(() => htmlToPlainText('${'<!-- a -- >' * 50000}x')),
        isEmpty,
      );
    });
  });

  group('bodies built to stall the parser stay linear', () {
    test('a long run of unclosed angle brackets', () {
      final String body = '<' * 200000;
      expect(_linear(() => htmlToPlainText(body)), body);
    });

    test('a long run of spaces before the last word', () {
      expect(_linear(() => normalizeMailBody('${' ' * 200000}x')), 'x');
    });

    test('a long run of spaces inside an HTML body', () {
      expect(
        _linear(() => htmlToPlainText('<p>a${' ' * 200000}b</p>')),
        startsWith('a'),
      );
    });

    test('many unclosed script openers', () {
      expect(_linear(() => htmlToPlainText('${'<script>' * 20000}x')), 'x');
    });

    test('still drops a closed script or style block with its content', () {
      expect(
        htmlToPlainText(
          '<p>a</p><SCRIPT type="x">evil()</script ><style>p{}</STYLE><p>b</p>',
        ),
        'a\n  b',
      );
    });

    test('a body longer than a message view can hold is cut short', () {
      final String body = _linear(
        () => normalizeMailBody('${'Demo-Zeile\n' * 200000}Ende'),
      );

      expect(body.length, lessThanOrEqualTo(maxMailBodyChars));
      expect(body, startsWith('Demo-Zeile\nDemo-Zeile'));
      expect(body, isNot(endsWith('Ende')));
    });

    test('cutting a body short never splits a character', () {
      // An emoji is two UTF-16 code units; the cut falls between them.
      final String body = normalizeMailBody(
        '${'x' * (maxMailBodyChars - 1)}\u{1F600}y',
      );

      expect(body, 'x' * (maxMailBodyChars - 1));
    });

    test('still trims trailing spaces and tabs on every line', () {
      expect(normalizeMailBody('a \t\nb\t \n c'), 'a\nb\n c');
    });
  });

  group('HTML nesting the renderer accepts', () {
    String nested(int depth) => '${'<div>' * depth}x${'</div>' * depth}';

    test('a deeply nested body is refused', () {
      expect(_linear(() => exceedsMailHtmlNesting(nested(20000))), isTrue);
    });

    test('an ordinary newsletter layout is accepted', () {
      expect(exceedsMailHtmlNesting(nested(60)), isFalse);
      expect(
        exceedsMailHtmlNesting(
          '<table><tbody><tr><td><p>a<br><img src="x"><p>b</td></tr></table>',
        ),
        isFalse,
      );
    });

    test('elements whose end tag may be omitted do not add up', () {
      expect(
        exceedsMailHtmlNesting('${'<p>a' * 5000}${'<li>b' * 5000}'),
        isFalse,
      );
    });

    test('what was opened inside an element whose end tag may be omitted '
        'closes with it: sloppy tables and paragraphs do not add up', () {
      // Each new cell closes the one before, and the font left open in it;
      // each new paragraph the span left open in the one before.
      expect(
        exceedsMailHtmlNesting(
          '<table>${'<tr><td><font face="Arial">Zeile' * 600}</table>',
        ),
        isFalse,
      );
      expect(exceedsMailHtmlNesting('<p><span>Absatz' * 600), isFalse);
      expect(
        exceedsMailHtmlNesting('<ul>${'<li><b>Punkt' * 600}</ul>'),
        isFalse,
      );
      expect(
        exceedsMailHtmlNesting('<select>${'<option><i>Demo' * 600}</select>'),
        isFalse,
      );
      expect(
        _linear(
          () => exceedsMailHtmlNesting(
            '<table>${'<tbody><colgroup><tr><td>x' * 20000}</table>',
          ),
        ),
        isFalse,
      );
    });

    test('but only where the parser closes them: what stays open nests', () {
      // Outside a table the parser ignores a cell: the fonts nest.
      expect(exceedsMailHtmlNesting('<td><font>Zeile' * 600), isTrue);
      // A cell of an inner table closes nothing of the outer one.
      expect(exceedsMailHtmlNesting('<table><tr><td><div>' * 600), isTrue);
      // A list item closes nothing outside its own list.
      expect(exceedsMailHtmlNesting('<li><ul><span>' * 600), isTrue);
    });

    test('unclosed containers do add up', () {
      expect(exceedsMailHtmlNesting('${'<span>' * 5000}x'), isTrue);
    });

    test('a tag name that never ends is judged in linear time', () {
      expect(
        _linear(() => exceedsMailHtmlNesting('<d${'a' * 200000}')),
        isFalse,
      );
    });

    test('a slash does not close an ordinary element: <div/> opens a div', () {
      expect(exceedsMailHtmlNesting('<div/>' * 1000), isTrue);
      expect(exceedsMailHtmlNesting('<br/>' * 1000), isFalse);
      expect(
        exceedsMailHtmlNesting('<svg>${'<path d="M0 0"/>' * 1000}</svg>'),
        isFalse,
        reason: 'inside SVG a slash does close the element',
      );
    });

    test('an end tag with nothing of its name open closes nothing', () {
      expect(exceedsMailHtmlNesting('<div></b>' * 1000), isTrue);
    });

    test('an end tag closes what was opened inside its element', () {
      expect(
        exceedsMailHtmlNesting('<div><span><a href="x">y</div>' * 1000),
        isFalse,
      );
    });
  });
}
