// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/isolates/run_isolated.dart';
import 'package:campus_koethen/core/text/html_in_background.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

/// Two kilobytes of heading end tags inside nested lists: the parser walks
/// its whole stack of open elements twelve times for each of them.
final String _costlyButShort = () {
  final StringBuffer out = StringBuffer('<ul><li>' * 125);
  while (out.length + 5 <= inlineHtmlParseLimit) {
    out.write('</h1>');
  }
  return out.toString();
}();

String _paragraphs(dom.Document document) =>
    document.querySelectorAll('p').map((dom.Element p) => p.text).join('|');

String _fragmentText(dom.DocumentFragment fragment) => fragment.text ?? '';

void main() {
  group('on the spot', () {
    test('short ordinary HTML is parsed there', () {
      final ({dom.Document? tree})? parsed = parseHtmlInline(
        '<p>Demo <b>eins</b></p><p>zwei</p>',
      );
      expect(parsed, isNotNull);
      expect(_paragraphs(parsed!.tree!), 'Demo eins|zwei');
      expect(parseHtmlFragmentInline('<p>Demo</p>')?.tree?.text, 'Demo');
    });

    test('short HTML that is refused comes back as refused, not deferred', () {
      // A tag name longer than any tag has.
      final ({dom.Document? tree})? parsed = parseHtmlInline(
        '<p${'x' * 300}>Demo</p>',
      );
      expect(parsed, isNotNull);
      expect(parsed!.tree, isNull);
    });

    test('longer HTML is left to the background', () {
      expect(parseHtmlInline('<p>Demo</p>' * 300), isNull);
      expect(parseHtmlFragmentInline('<p>Demo</p>' * 300), isNull);
    });

    test('short HTML that would keep the parser busy is left to the '
        'background, which still parses it', () async {
      expect(_costlyButShort.length, lessThanOrEqualTo(inlineHtmlParseLimit));
      final Stopwatch watch = Stopwatch()..start();
      expect(parseHtmlInline(_costlyButShort), isNull);
      expect(parseHtmlFragmentInline(_costlyButShort), isNull);
      expect(watch.elapsedMilliseconds, lessThan(100));

      expect(
        await parseHtmlInBackground(_costlyButShort, (dom.Document d) => true),
        isTrue,
      );
    });
  });

  group('in the background', () {
    test('returns what the work makes of the tree', () async {
      expect(
        await parseHtmlInBackground(
          '<p>Demo</p>' * 300 + '<p>Ende</p>',
          _paragraphs,
        ),
        endsWith('Demo|Ende'),
      );
      expect(
        await parseHtmlFragmentInBackground(
          '<span>Demo</span>' * 300,
          _fragmentText,
        ),
        'Demo' * 300,
      );
    });

    test('refused HTML gives null', () async {
      expect(
        await parseHtmlInBackground('${'<div>' * 20000}x', _paragraphs),
        isNull,
      );
      expect(
        await parseHtmlFragmentInBackground('<p>x</p>' * 15000, _fragmentText),
        isNull,
      );
    });

    test('a parse past its time limit is undecided, not refused', () async {
      await expectLater(
        parseHtmlInBackground(
          '<p>Demo</p>' * 3000,
          _paragraphs,
          timeLimit: Duration.zero,
        ),
        throwsA(isA<IsolatedWorkFailed>()),
      );
    });

    test('work that throws gives null', () async {
      expect(
        await parseHtmlInBackground<String>(
          '<p>Demo</p>' * 300,
          (dom.Document document) => throw StateError('demo'),
        ),
        isNull,
      );
    });
  });
}
