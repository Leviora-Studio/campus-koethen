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

    test('a long page of ordinary depth is not refused for its length', () {
      final String source = <String>[
        for (int i = 0; i < 3000; i++)
          '<div class="a"><div class="b"><p>Absatz $i mit <span>Text</span>'
              '</p></div></div>',
      ].join();

      expect(parseBoundedHtmlFragment(source), isNotNull);
    });
  });
}
