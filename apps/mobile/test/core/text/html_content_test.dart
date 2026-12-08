// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/text/html_content.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/parse_time.dart';

/// Runs [work] and fails when it takes longer than a linear pass may:
/// [parses] parses of 42 kB of ordinary HTML (see `parse_time.dart`). Any
/// course editor writes this HTML; it must not stall a sync.
T _quick<T>(T Function() work, {int parses = 400}) {
  late T result;
  expectWithinReferenceParses(() => result = work(), parses: parses);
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
        parses: 200,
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
      const int moment = 75;

      // The first parse of a run warms up the parser.
      htmlToSafeText('<p>a</p>${'<style></style>' * 1000}<p>b</p>');
      expect(_quick(() => htmlToSafeText(source), parses: moment), 'a\nb');
      expect(_quick(() => htmlLinkTargets(source), parses: moment), isEmpty);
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
      expect(
        htmlLinkTargets(
          '<a href="http://example.org/plain">p</a>'
          '<a href="https://user@example.org/phish">u</a>'
          '<a href="https:///no-host">n</a>'
          '<a href="https://example.org/\u202Ebad">b</a>'
          '<a href="mailto:info@example.org">m</a>'
          '<a href="https://example.org/good">g</a>',
        ),
        <String>['https://example.org/good'],
      );
    });
  });
}
