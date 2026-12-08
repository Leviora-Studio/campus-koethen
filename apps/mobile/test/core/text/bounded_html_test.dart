// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/text/bounded_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Every node under [root], counted without recursion.
int _nodes(dom.Node root) {
  int count = 0;
  final List<dom.Node> pending = <dom.Node>[root];
  while (pending.isNotEmpty) {
    count++;
    pending.addAll(pending.removeLast().nodes);
  }
  return count;
}

void main() {
  test('a quiet parser keeps no list of the errors in its input', () {
    final String malformed = '<p a a a>&x; &y; </q>' * 200;
    expect(
      (html_parser.HtmlParser(malformed)..parseFragment()).errors,
      isNotEmpty,
      reason: 'the fixture must be full of errors',
    );

    final QuietHtmlParser quiet = QuietHtmlParser(malformed);
    expect(quiet.parseFragment().text, contains('&x;'));
    expect(quiet.errors, isEmpty);
  });

  group('a fragment of untrusted HTML', () {
    test('keeps formatting a block closed to the one element its tags '
        'spell out', () {
      final String source =
          '<div>${<String>[for (int i = 0; i < 300; i++) '<b id="b$i">'].join()}'
          '</div>${'<p>x</p>' * 3000}';
      expect(
        _nodes(html_parser.parseFragment(source)),
        greaterThan(900000),
        reason: 'the parser alone reopens all 300 in every paragraph',
      );

      final dom.DocumentFragment fragment = parseBoundedHtmlFragment(source)!;

      expect(_nodes(fragment), lessThan(maxHtmlNodes));
      expect(fragment.querySelectorAll('b'), hasLength(300));
    });

    test('too deep, too large or with too many tags is refused', () {
      expect(parseBoundedHtmlFragment('${'<span>' * 600}x'), isNull);
      expect(
        parseBoundedHtmlFragment('${'<span><div></span>' * 300}x'),
        isNull,
      );
      expect(parseBoundedHtmlFragment('<p>x</p>' * 15000), isNull);
      expect(parseBoundedHtmlFragment('<br>' * 40000), isNull);
    });

    test('parses well-formed HTML exactly as the parser does', () {
      const String source =
          '<p>Hallo <b>fett</b> <a href="https://example.org/?q=<i>">x</a></p>'
          '<ul><li><em>eins</em></li></ul><!-- <s> --><table><tr><td>z</td>'
          '</tr></table>';

      expect(
        parseBoundedHtmlFragment(source)!.outerHtml,
        html_parser.parseFragment(source).outerHtml,
      );
    });

    // Each of these passes the count of nodes and is only too deep for the
    // parser once built: it searches its whole stack of open elements for
    // every one of the tags, the square of their number. A course editor
    // writes Moodle HTML unpurified, and it is parsed while it is shown.
    for (final (String name, String source) in <(String, String)>[
      ('ruby parts outside a ruby', '<rp>' * 19990),
      (
        'option groups outside a select',
        '${'<optgroup>' * 10000}${'</p>' * 24900}',
      ),
      (
        'stray paragraph ends, shallow but many',
        '${'<span>' * 500}${'</p>' * 24000}',
      ),
    ]) {
      test('$name are refused before the parse', () {
        final Stopwatch watch = Stopwatch()..start();
        final dom.DocumentFragment? fragment = parseBoundedHtmlFragment(source);

        expect(fragment, isNull);
        expect(watch.elapsed, lessThan(const Duration(milliseconds: 300)));
      });
    }

    // End tags the parser ignores or that close less than their name says —
    // a phrase end above a block, a form end, a body end — leave the open
    // elements growing where a scan of the tags sees them closed. Every
    // stray `</p>` after them then searches them all: seconds of parsing.
    for (final (String name, String source) in <(String, String)>[
      (
        'a phrase end above a block',
        '${'<q><div></q>' * 4166}${'</p>' * 24990}',
      ),
      (
        'a span end above a list',
        '${'<span><ul></span>' * 3500}${'</p>' * 24990}',
      ),
      ('a form end', '${'<form><div></form>' * 3500}${'</p>' * 24990}'),
      ('a body end', '${'<body><div></body>' * 3500}${'</p>' * 24990}'),
    ]) {
      test('elements left open by $name cost no more than a moment', () {
        final Stopwatch watch = Stopwatch()..start();
        final dom.DocumentFragment? fragment = parseBoundedHtmlFragment(source);

        expect(fragment, isNull);
        expect(watch.elapsed, lessThan(const Duration(milliseconds: 300)));
      });
    }

    test('content moved out of a table costs no more than a moment', () {
      final Stopwatch watch = Stopwatch()..start();
      parseBoundedHtmlFragment('<table>${'x<br>' * 19000}');

      expect(watch.elapsed, lessThan(const Duration(milliseconds: 300)));
    });

    test('tens of thousands of top-level nodes cost no more than a moment', () {
      // The parser's own fragment parse moves each of them out of its root
      // one at a time, searching the root's list every time.
      final Stopwatch watch = Stopwatch()..start();
      parseBoundedHtmlFragment('x<br>' * 19000);

      expect(watch.elapsed, lessThan(const Duration(milliseconds: 200)));
    });

    test('a whole exported page keeps its title and styles where they stand, '
        'as a fragment', () {
      const String source =
          '<!DOCTYPE html><html><head><title>Kapitel</title>'
          '<style>p{color:red}</style></head><body><p>Text</p></body></html>';

      expect(
        parseBoundedHtmlFragment(source)!.outerHtml,
        html_parser.parseFragment(source).outerHtml,
      );
    });

    test('a long newsletter of deeply nested tables is parsed', () {
      // Outlook nests a table in a cell of a table, dozens deep, and writes
      // every tag on its own indented line.
      final StringBuffer out = StringBuffer('<html><body>\n');
      for (int i = 0; i < 12; i++) {
        out.write('${'  ' * i}<table role="presentation">\n<tr>\n<td>\n');
      }
      for (int i = 0; i < 400; i++) {
        out.write(
          '<table>\n  <tr>\n    <td>\n      <p><span>Zeile $i</span></p>\n'
          '    </td>\n  </tr>\n</table>\n',
        );
      }
      out.write('${'</td>\n</tr>\n</table>\n' * 12}</body></html>');

      expect(parseBoundedHtml(out.toString()), isNotNull);
    });

    test('ruby and option groups where they belong parse as before', () {
      const String source =
          '<p><ruby>漢<rp>(</rp><rt>kan</rt><rp>)</rp>字<rp>(</rp><rt>ji</rt>'
          '<rp>)</rp></ruby></p><select><optgroup label="A"><option>1'
          '<optgroup label="B"><option>2</select>';

      expect(
        parseBoundedHtmlFragment(source)!.outerHtml,
        html_parser.parseFragment(source).outerHtml,
      );
    });

    // What these cost grows with the length of a single string, not with
    // the number of tokens: the tokenizer builds a tag's name and a
    // doctype's parts one character at a time, each time copying all it
    // has so far, and lowercases an `annotation-xml`'s encoding again for
    // every token inside it. A few hundred kilobytes took seconds.
    for (final (String name, String source) in <(String, String)>[
      ('a long tag name', '<a${'b' * 200000}>'),
      ('a long end tag name in a style block', '<style></${'a' * 200000}'),
      ('a long doctype name', '<!DOCTYPE ${'a' * 200000}>'),
      ('a long doctype identifier', '<!DOCTYPE html PUBLIC "${'a' * 200000}">'),
      (
        'a long encoding of a MathML annotation',
        '<math><annotation-xml encoding="${'A' * 40000}">${'&' * 10000}',
      ),
    ]) {
      test('$name costs no more than a moment', () {
        final Stopwatch watch = Stopwatch()..start();
        parseBoundedHtmlFragment(source);
        parseBoundedHtml(source);

        expect(watch.elapsed, lessThan(const Duration(milliseconds: 300)));
      });
    }

    // For a heading's end tag the parser searches its open elements for
    // each of the six headings, twice: twelve walks of its whole stack for
    // one token. A list item nested in a list, which the scan of the tags
    // takes for closed, doubles the stack. A second for 26 kB; an end tag
    // with `<` in an attribute hides from the scan altogether.
    for (final (String name, String source) in <(String, String)>[
      ('under nested lists', '${'<li><ul>' * 400}${'</h1>' * 4601}'),
      ('under blocks', '${'<div>' * 511}${'</h1>' * 3658}'),
      (
        'hidden from the scan of the tags',
        '${'<div>' * 511}${'</h1 x=<>' * 4000}',
      ),
    ]) {
      test('stray heading end tags $name cost no more than a moment', () {
        for (final void Function(String) parse in <void Function(String)>[
          parseBoundedHtml,
          parseBoundedHtmlFragment,
        ]) {
          final Stopwatch watch = Stopwatch()..start();
          parse(source);

          expect(watch.elapsed, lessThan(const Duration(milliseconds: 300)));
        }
      });
    }

    test('a page of headings is not refused for them', () {
      final String source = <String>[
        for (int i = 0; i < 300; i++)
          '<div class="a"><div class="b"><h2>Abschnitt $i</h2>'
              '<h3>Unterabschnitt</h3><p>Text</p></div></div>',
      ].join();

      expect(parseBoundedHtmlFragment(source), isNotNull);
      expect(parseBoundedHtml(source), isNotNull);
    });

    test('end tags walking long names of SVG elements cost no more than a '
        'moment', () {
      // For an end tag inside SVG the parser lowercases the name of every
      // element it passes on its way down the open elements.
      final String name = 'x' * 128;
      final String source = '<svg>${'<$name>' * 500}${'</y>' * 3900}';
      final Stopwatch watch = Stopwatch()..start();
      parseBoundedHtmlFragment(source);

      expect(watch.elapsed, lessThan(const Duration(milliseconds: 300)));
    });

    test('ordinary names, doctypes and annotations are not refused', () {
      const String source =
          '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" '
          '"http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">'
          '<html><body><o:OfficeDocumentSettings></o:OfficeDocumentSettings>'
          '<w:DontVertAlignCellWithSp/><my-course-banner-element>Kurs'
          '</my-course-banner-element><math><annotation-xml '
          'encoding="text/html"><p>Formel</p></annotation-xml></math>'
          '</body></html>';

      expect(parseBoundedHtml(source), isNotNull);
      expect(parseBoundedHtmlFragment(source), isNotNull);
    });

    test('a character reference too large for any character stands for the '
        'replacement character, as in a browser', () {
      for (final String reference in <String>[
        '&#99999999999999999999;',
        '&#xFFFFFFFFFFFFFFFFFFFF;',
        '&#99999999999999999999',
      ]) {
        final String source = '<p title="$reference">a$reference</p>';

        expect(parseBoundedHtmlFragment(source)!.text, 'a�');
        expect(
          parseBoundedHtml(source)!.querySelector('p')!.attributes['title'],
          '�',
        );
      }
      // Leading zeros are no reason: this is an "A".
      expect(parseBoundedHtmlFragment('&#00000000000000000065;')!.text, 'A');
    });

    test('a long page of ordinary depth is not refused for its length', () {
      final String source = <String>[
        for (int i = 0; i < 3000; i++)
          '<div class="a"><div class="b"><p>Absatz $i mit <span>Text</span>'
              '</p></div></div>',
      ].join();

      expect(parseBoundedHtmlFragment(source), isNotNull);
    });

    test('markup that trips one of the parser\'s own assertions is shown as '
        'text, not thrown', () {
      // `<html>` inside SVG inside a table ends the parse with `html` open in
      // table mode, which the parser asserts cannot happen: in a debug build
      // that threw out of the widget being built.
      for (final String source in <String>[
        '<table><svg><html>',
        '<table><math><html>x',
      ]) {
        expect(() => parseBoundedHtml(source), returnsNormally, reason: source);
        expect(
          () => parseBoundedHtmlFragment(source),
          returnsNormally,
          reason: source,
        );
      }
      expect(
        parseBoundedHtml('<table><tr><td>Demo</td></tr></table>'),
        isNotNull,
      );
    });

    test('a smaller budget reports a costly parse instead of refusing it', () {
      final String costly = '${'<ul><li>' * 125}${'</h1>' * 200}';
      expect(parseBoundedHtmlWithin(costly, maxSteps: 1000), isNull);
      expect(parseBoundedHtmlFragmentWithin(costly, maxSteps: 1000), isNull);
      expect(
        parseBoundedHtmlWithin(costly, maxSteps: maxHtmlParseSteps)?.tree,
        isNotNull,
      );
      // Refused before the parse: refused, whatever the budget.
      final ({Object? tree})? refused = parseBoundedHtmlWithin(
        '<p${'x' * 300}>',
        maxSteps: 1000,
      );
      expect(refused, isNotNull);
      expect(refused!.tree, isNull);
    });
  });
}
