// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/mail/presentation/mail_history_split.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

String _text(List<dom.Node> nodes) {
  final List<String> words = <String>[];
  void visit(dom.Node node) {
    if (node is dom.Text) words.add(node.data);
    node.nodes.forEach(visit);
  }

  nodes.forEach(visit);
  return words.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

MailHtmlSplit _split(String source) =>
    splitHtmlHistory(html.parse(source).body!);

void main() {
  group('HTML history', () {
    test('splits an Outlook reply at the reply header', () {
      final MailHtmlSplit split = _split('''
        <div><p>Demo Antwort</p><div id="Signature">Demo Gruß</div></div>
        <div id="appendonsend"></div>
        <hr>
        <div id="divRplyFwdMsg"><b>Von:</b> Demo</div>
        <div>Demo Original</div>
      ''');

      expect(_text(split.main), 'Demo Antwort Demo Gruß');
      expect(_text(split.history), 'Von: Demo Demo Original');
    });

    test('splits classic Outlook at the bordered From block, even nested', () {
      final MailHtmlSplit split = _split('''
        <div class="WordSection1"><p>Demo Antwort</p>
        <div style="border:none;border-top:solid #E1E1E1 1.0pt;padding:3pt 0 0 0">
          <p><b>Von:</b> Demo</p></div>
        <p>Demo Original</p></div>
      ''');

      expect(_text(split.main), 'Demo Antwort');
      expect(_text(split.history), 'Von: Demo Demo Original');
    });

    test('splits Gmail and Apple Mail quotes', () {
      expect(
        _text(
          _split('<div>Neu</div><div class="gmail_quote">Alt</div>').history,
        ),
        'Alt',
      );
      final MailHtmlSplit apple = _split(
        '<div>Neu</div><blockquote type="cite">Alt'
        '<blockquote type="cite">Älter</blockquote></blockquote>',
      );
      expect(_text(apple.main), 'Neu');
      expect(_text(apple.history), 'Alt Älter');
    });

    test('keeps a message without history whole', () {
      final MailHtmlSplit split = _split(
        '<p>Nur Text</p><blockquote>Zitat</blockquote>',
      );

      expect(_text(split.main), 'Nur Text Zitat');
      expect(split.history, isEmpty);
    });

    test('does not collapse a bare forward into nothing', () {
      final MailHtmlSplit split = _split(
        '<div>&nbsp;</div><div id="divRplyFwdMsg">Von: Demo</div><p>Inhalt</p>',
      );

      expect(_text(split.main), contains('Inhalt'));
      expect(split.history, isEmpty);
    });
  });

  group('plain-text history', () {
    test('splits at an attribution line', () {
      final MailTextSplit split = splitPlainTextHistory(
        'Danke!\n\nAm 01.06.2026 um 08:00 schrieb Demo <demo@example.test>:\n> Frage',
      );

      expect(split.main, 'Danke!');
      expect(split.history, startsWith('Am 01.06.2026'));
    });

    test('splits at an original-message rule', () {
      final MailTextSplit split = splitPlainTextHistory(
        'Antwort\n-----Ursprüngliche Nachricht-----\nVon: Demo',
      );

      expect(split.main, 'Antwort');
      expect(split.history, contains('Von: Demo'));
    });

    test('splits off a trailing quote block only', () {
      final MailTextSplit split = splitPlainTextHistory(
        '> zitiert oben\nAntwort\n> alt 1\n> alt 2\n',
      );

      expect(split.main, '> zitiert oben\nAntwort');
      expect(split.history, '> alt 1\n> alt 2');
    });

    test('leaves text without history alone', () {
      expect(splitPlainTextHistory('Hallo').history, isNull);
      expect(splitPlainTextHistory('> nur Zitat').history, isNull);
    });
  });
}
