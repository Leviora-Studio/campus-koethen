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
  });
}
