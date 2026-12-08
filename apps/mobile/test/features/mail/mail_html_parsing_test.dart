// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/mail/data/mail_html_parsing.dart';
import 'package:campus_koethen/features/mail/domain/mail_html_limits.dart';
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

/// Runs [work] and fails when it takes longer than a linear pass may.
T _quick<T>(T Function() work) {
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
  group('the tree keeps about the size of its source', () {
    test('formatting elements a block closed are not reopened in every '
        'paragraph after it', () {
      // The div closes 500 bold openers, but the parser keeps them as
      // active formatting and would reopen all 500 in each of the 10,000
      // paragraphs: five million elements, built before anything could
      // count them.
      final String body =
          '<div>${<String>[for (int i = 0; i < 500; i++) '<b id="b$i">'].join()}'
          '</div>${'<p>x' * 10000}';

      final dom.Document document = _quick(() => parseMailHtml(body))!;

      expect(_nodes(document), lessThan(maxMailHtmlNodes));
      expect(document.querySelectorAll('b'), hasLength(500));
      expect(document.querySelectorAll('p'), hasLength(10000));
    });

    test('formatting elements are not reopened inside the next block', () {
      final String body = <String>[
        for (int i = 0; i < 600; i++) '<div><b data-n="$i"></div>',
      ].join();
      expect(
        domExceedsMailHtmlNesting(html_parser.parse(body)),
        isTrue,
        reason: 'the parser alone nests each div in all bold before it',
      );

      final dom.Document document = parseMailHtml(body)!;

      expect(document.querySelectorAll('b'), hasLength(600));
      expect(domExceedsMailHtmlNesting(document, limit: 8), isFalse);
    });

    test('isindex is not expanded into a form of six elements', () {
      final dom.Document document = parseMailHtml(
        '${'<isindex prompt="x">' * 100}<p>Demo</p>',
      )!;

      expect(document.querySelectorAll('form, input, label, hr'), isEmpty);
      expect(document.body!.text, contains('Demo'));
    });

    test('a body with more tags than its tree may have nodes is refused '
        'without being parsed', () {
      expect(_quick(() => parseMailHtml('<br>' * 40000)), isNull);
      expect(parseMailHtml('<br>' * 4000), isNotNull);
    });

    test('a body too deep or too large is refused', () {
      expect(parseMailHtml('${'<div>' * 20000}x'), isNull);
      expect(parseMailHtml('${'<span><div></span>' * 300}x'), isNull);
      expect(parseMailHtml('<p>x</p>' * 15000), isNull);
    });
  });

  group('well-formed HTML parses exactly as the parser builds it', () {
    const Map<String, String> samples = <String, String>{
      'formatting':
          '<p>Hallo <b>fett</b>, <I>kursiv</I>, <a href="https://example.test/'
          '?q=<b>c">Link</a> <b><i>beides</i></b></p>',
      'every formatting element':
          '<font color="red" face="Arial">rot</font><u>u</u><s>s</s>'
          '<strike>x</strike><tt>t</tt><big>B</big><small>k</small>'
          '<code>c</code><em>e</em><strong>s</strong><nobr>n</nobr><b/>',
      'markup that is text':
          '<script>if (a<b>c) {}</script>'
          '<style>p:after{content:"<i>"}</style>'
          '<title>Neu <b>fett</b></title><textarea><a></textarea>'
          '<!-- <b>alt</b> --><p title="</i><s>">x &lt;b&gt; y</p>',
      'the names used while parsing':
          '<campi-b>eigen</campi-b><CAMPI-X>gross</CAMPI-X>'
          '<p>a <campi-b und>b</campi-b> c</p><!-- <campi-s> -->',
      'svg': '<svg><a href="x"><text>t</text></a></svg>',
    };
    samples.forEach((String name, String source) {
      test(name, () {
        expect(
          parseMailHtml(source)!.outerHtml,
          html_parser.parse(source).outerHtml,
        );
      });
    });
  });
}
