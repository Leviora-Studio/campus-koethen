// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:ui' show Color;

import 'package:campus_koethen/features/mail/presentation/mail_html_css.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

MailInlineCss _css(String style, [Map<String, String> attrs = const {}]) =>
    MailInlineCss.of(
      dom.Element.tag('span')
        ..attributes.addAll(<Object, String>{'style': style, ...attrs}),
    );

void main() {
  test('parses colours in the forms mailers send', () {
    expect(parseCssColor('#1F4E79'), const Color(0xFF1F4E79));
    expect(parseCssColor('#fff'), const Color(0xFFFFFFFF));
    expect(parseCssColor('rgb(0, 112, 192)'), const Color(0xFF0070C0));
    expect(parseCssColor('rgba(0,0,0,0)'), isNull);
    expect(parseCssColor('navy'), const Color(0xFF000080));
    expect(parseCssColor('windowtext'), isNull);
  });

  test('reads weight, style, decoration, colour and alignment', () {
    final MailInlineCss css = _css(
      'font-weight:700; FONT-STYLE: italic; text-decoration: underline;'
      'color:#C00000 !important; text-align:center',
    );

    expect(css.bold, isTrue);
    expect(css.italic, isTrue);
    expect(css.underline, isTrue);
    expect(css.color, const Color(0xFFC00000));
    expect(css.textAlign, 'center');
    expect(_css('', <String, String>{'color': 'red'}).color, isNotNull);
  });

  test('recognises the ways newsletters hide a preheader', () {
    expect(_css('display:none').hidden, isTrue);
    expect(_css('mso-hide:all').hidden, isTrue);
    expect(_css('font-size:1px; color:#fff').hidden, isTrue);
    expect(_css('max-height:0; overflow:hidden').hidden, isTrue);
    expect(_css('opacity:0').hidden, isTrue);
    expect(_css('font-size:11pt').hidden, isFalse);
  });

  test('limits font sizes to a readable range', () {
    expect(_css('font-size:12pt').fontScale, 1);
    expect(_css('font-size:8px').fontScale, 0.8);
    expect(_css('font-size:48px').fontScale, 1.6);
    expect(_css('font-size:small').fontScale, 0.875);
    expect(_css('font-size:120%').fontScale, closeTo(1.2, 0.001));
    expect(_css('font-size:NaN%').fontScale, isNull);
    expect(_css('font-size:NaNem').fontScale, isNull);
    expect(_css('font-size:NaNrem').fontScale, isNull);
    expect(_css('font-size:Infinity%').fontScale, isNull);
    expect(_css('font-size:-Infinityem').fontScale, isNull);
    expect(fontTagScale('2'), 0.875);
    expect(cssPixels('9pt'), 12);
    expect(cssPixels('50%'), isNull);
  });

  test('reads a length any sender wrote in linear time', () {
    final Stopwatch watch = Stopwatch()..start();

    expect(cssPixels('1${' ' * 80000}x'), isNull);
    expect(cssPixels(' 12 px '), 12);
    expect(cssPixels('\t-3.5pt\n'), closeTo(-4.667, 0.001));
    expect(
      watch.elapsed,
      lessThan(const Duration(seconds: 2)),
      reason: 'it runs for every element of a body any sender chose',
    );
  });
}
