// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/text/html_content.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [work] and fails when it takes longer than a linear pass may.
T _quick<T>(T Function() work, {Duration limit = const Duration(seconds: 2)}) {
  final Stopwatch watch = Stopwatch()..start();
  final T result = work();
  expect(
    watch.elapsed,
    lessThan(limit),
    reason: 'any course editor writes this HTML; it must not stall a sync',
  );
  return result;
}

/// 500 bold openers a div closed, and 5000 paragraphs after it: the parser
/// alone reopens all 500 in each paragraph — two and a half million
/// elements, held in memory at once.
final String _multiplying =
    '<div>${<String>[for (int i = 0; i < 500; i++) '<b id="b$i">'].join()}'
    '</div>${'<p>x</p>' * 5000}<a href="https://example.org/demo">Link</a>';

void main() {
  group('Moodle HTML built to exhaust the parser', () {
    test('formatting a block closed is not reopened in every block after '
        'it', () {
      // Built as written, this tree takes a tenth of a second; multiplied,
      // two seconds and a gigabyte.
      final String text = _quick(
        () => htmlToSafeText(_multiplying),
        limit: const Duration(seconds: 1),
      );

      expect(text, startsWith('x'));
      expect(text, endsWith('Link'));
      expect(_quick(() => htmlLinkTargets(_multiplying)), <String>[
        'https://example.org/demo',
      ]);
    });

    test('nesting too deep to walk is reduced to its text without a '
        'tree', () {
      final String deep =
          '${'<span>' * 100000}Tief <b>fett</b>${'</span>' * 100000}';

      expect(_quick(() => htmlToSafeText(deep)), 'Tief fett');
      expect(_quick(() => htmlLinkTargets(deep)), isEmpty);
    });

    test('thousands of scripts and styles are dropped in one go', () {
      // Each removed on its own shifted all its siblings after it: the
      // square of their number, for every field of every course.
      final String source = '<p>a</p>${'<style></style>' * 12000}<p>b</p>';
      const Duration moment = Duration(milliseconds: 120);

      // The first parse of a run warms up the parser.
      htmlToSafeText('<p>a</p>${'<style></style>' * 1000}<p>b</p>');
      expect(_quick(() => htmlToSafeText(source), limit: moment), 'a\nb');
      expect(_quick(() => htmlLinkTargets(source), limit: moment), isEmpty);
    });

    test('a long encoding of a MathML annotation is read in a moment', () {
      // Lowercased again for every token inside it: 100 kB took half a
      // minute, during the sync.
      final String source =
          '<math><annotation-xml encoding="${'A' * 100000}">'
          '${'&' * 20000}</annotation-xml></math>';

      expect(_quick(() => htmlToSafeText(source)), isNotEmpty);
      expect(_quick(() => htmlLinkTargets(source)), isEmpty);
    });

    test('a reference too large for any character is the replacement '
        'character, not a failed sync', () {
      expect(htmlToSafeText('<p>a&#99999999999999999999;b</p>'), 'a\uFFFDb');
      expect(
        htmlLinkTargets(
          '<a href="https://example.org/&#99999999999999999999;">',
        ),
        <String>['https://example.org/\uFFFD'],
      );
    });

    test('ordinary HTML keeps its text and links', () {
      expect(
        htmlToSafeText('<p>Hallo <b>Welt</b></p><script>x()</script><p>B</p>'),
        'Hallo Welt\nB',
      );
      expect(htmlLinkTargets('<a href="https://example.org/a">a</a>'), <String>[
        'https://example.org/a',
      ]);
    });
  });
}
