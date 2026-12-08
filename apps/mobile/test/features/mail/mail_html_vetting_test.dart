// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/mail/data/mail_html_vetting.dart';
import 'package:campus_koethen/features/mail/domain/mail_html_limits.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Bodies whose tree the parser builds far deeper than their tags suggest.
/// Any sender can mail them; a scan of the tags alone is fooled by each.
final Map<String, String> _fooling = <String, String>{
  'end tags hidden in comments': '<div><!--</div>-->' * 600,
  'end tags hidden in quoted attributes': '<div title="</div>">' * 600,
  'end tags hidden in style blocks': '<div><style></div></style>' * 600,
  'an end tag the parser ignores past a block': '<span><div></span>' * 300,
};

void main() {
  test('an ordinary newsletter is kept, with the pictures it names', () async {
    expect(
      await vetMailHtml(
        '<table><tr><td><p>Demo<img src="cid:logo@demo"></td></tr></table>'
        '<img src="https://example.test/x.png"><img alt="none">',
      ),
      <String>['cid:logo@demo', 'https://example.test/x.png'],
    );
  });

  test('a body the linear estimate already refuses is not parsed', () async {
    expect(await vetMailHtml('${'<div>' * 20000}x'), isNull);
  });

  group('the tree the parser really builds decides', () {
    _fooling.forEach((String name, String body) {
      test(name, () async {
        expect(
          domExceedsMailHtmlNesting(html_parser.parse(body)),
          isTrue,
          reason: 'the fixture must really be too deep',
        );
        expect(await vetMailHtml(body), isNull);
      });
    });
  });

  test('formatting elements a block closed are kept once, not reopened in '
      'every block after it', () async {
    // Each `</div>` closes the `<b>` inside it, and the parser alone would
    // reopen every one of them in the next div: a shallow-looking body of a
    // few kilobytes became some 80,000 elements, built before anything could
    // count them.
    final String body = <String>[
      for (int i = 0; i < 400; i++) '<div><b data-n="$i"></div>',
    ].join();
    expect(
      domExceedsMailHtmlNesting(
        html_parser.parse(body),
        maxNodes: mailHtmlNodeBudget(body),
      ),
      isTrue,
      reason: 'the parser alone multiplies the nodes',
    );

    expect(await vetMailHtml(body), isEmpty);
  });

  test(
    'a body of more nodes than can be laid out at once is not kept',
    () async {
      // Ordinary markup, but tens of thousands of paragraphs: every one of
      // them becomes a widget when the message opens.
      final String body = '<p>x</p>' * 15000;
      expect(mailHtmlNodeBudget(body), maxMailHtmlNodes);

      expect(await vetMailHtml(body), isNull);
      expect(await vetMailHtml('<p>x</p>' * 5000), isEmpty);
    },
  );

  test('HTML that outlasts its time limit is not kept', () async {
    expect(
      await vetMailHtml('<p>Demo</p>' * 20000, timeLimit: Duration.zero),
      isNull,
    );
  });

  test('a check that runs out of time is undecided, not a refusal', () async {
    final MailHtmlVetting outOfTime = await checkMailHtml(
      '<p>Demo</p>' * 20000,
      timeLimit: Duration.zero,
    );
    expect(outOfTime.imageSources, isNull);
    expect(outOfTime.decided, isFalse);

    final MailHtmlVetting refused = await checkMailHtml('${'<div>' * 20000}x');
    expect(refused.imageSources, isNull);
    expect(refused.decided, isTrue);

    final MailHtmlVetting sane = await checkMailHtml(
      '<p>Demo</p>' * 2000 + '<img src="cid:demo">',
    );
    expect(sane.imageSources, <String>['cid:demo']);
    expect(sane.decided, isTrue);
  });

  test('measuring a tree too deep to walk recursively is safe', () {
    final dom.Element root = dom.Element.tag('div');
    dom.Element current = root;
    for (int i = 0; i < 100000; i++) {
      final dom.Element child = dom.Element.tag('div');
      current.append(child);
      current = child;
    }
    expect(domExceedsMailHtmlNesting(root), isTrue);
    expect(
      domExceedsMailHtmlNesting(html_parser.parse('<p>a</p><p>b</p>')),
      isFalse,
    );
  });
}
