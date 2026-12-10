import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:campus_koethen/core/images/bounded_image.dart';
import 'package:campus_koethen/core/text/html_in_background.dart';
import 'package:campus_koethen/features/mail/domain/mail_image_source.dart';
import 'package:campus_koethen/features/mail/domain/mail_message.dart';
import 'package:campus_koethen/features/mail/presentation/mail_html_body.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/crafted_images.dart';
import '../../support/pump_app.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2xUAAAAASUVORK5CYII=',
);

Future<void> _pumpHtml(
  WidgetTester tester,
  String source, {
  Map<String, Uint8List> images = const <String, Uint8List>{},
  ThemeMode themeMode = ThemeMode.light,
}) => pumpScreen(
  tester,
  Scaffold(
    body: SingleChildScrollView(
      child: MailHtmlBody(
        detail: MailMessageDetail(
          id: 'demo',
          subject: 'Demo',
          from: const MailAddress(email: 'demo@example.test'),
          to: const <MailAddress>[],
          date: null,
          body: 'Demo',
          html: source,
          inlineImages: images,
        ),
      ),
    ),
  ),
  themeMode: themeMode,
);

Finder _text(String text) => find.textContaining(text, findRichText: true);

/// A body of at most two kilobytes ending in [tail]: heading end tags inside
/// nested divs, for each of which the parser walks its open elements twelve
/// times.
String _costlyButShort(String tail) {
  final StringBuffer out = StringBuffer('<div>' * 60);
  while (out.length + 5 + tail.length <= inlineHtmlParseLimit) {
    out.write('</h1>');
  }
  return (out..write(tail)).toString();
}

/// Lets a background isolate finish, pumping until [finder] shows.
Future<void> _untilShown(WidgetTester tester, Finder finder) async {
  for (int i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  expect(finder, findsWidgets);
}

/// Lets a background parse whose HTML is refused finish: the text body shows
/// before and after, so there is nothing to wait for on screen. Gives the
/// isolate a moment, then lets a time limit still running expire.
Future<void> _afterBackgroundParse(WidgetTester tester) async {
  for (int i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  await tester.pump(htmlParseTimeLimit);
}

/// The text of every paragraph laid out, on screen or not.
String _laidOutText(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText, skipOffstage: false))
    .map((RichText text) => text.text.toPlainText())
    .join('\n');

void main() {
  testWidgets('a body nested too deep to render falls back to its text', (
    tester,
  ) async {
    // An older cached message can still carry such HTML.
    await _pumpHtml(tester, '${'<div>' * 20000}Tief${'</div>' * 20000}');
    await _afterBackgroundParse(tester);

    expect(tester.takeException(), isNull);
    expect(_text('Demo'), findsOneWidget);
    expect(_text('Tief'), findsNothing);
  });

  testWidgets('a body whose parsed tree is too deep falls back to its text', (
    tester,
  ) async {
    // The tags read shallow: `</span>` seems to close the div inside it,
    // but the parser ignores it.
    await _pumpHtml(tester, '${'<span><div></span>' * 300}Tief');
    await _afterBackgroundParse(tester);

    expect(tester.takeException(), isNull);
    expect(_text('Demo'), findsOneWidget);
    expect(_text('Tief'), findsNothing);
  });

  testWidgets('formatting elements a block closed are not reopened in '
      'every block after it: the body renders', (tester) async {
    // A `</div>` closes the `<b>` inside it; the parser alone would reopen
    // all of them in the next div: 400 lines became some 80,000 elements.
    await _pumpHtml(
      tester,
      '${<String>[for (int i = 0; i < 400; i++) '<div><b data-n="$i"></div>'].join()}Tief',
    );

    // Large enough to be parsed in the background: let it finish.
    await _untilShown(tester, _text('Tief'));
    expect(tester.takeException(), isNull);
    expect(_text('Demo'), findsNothing);
  });

  testWidgets('a body over two kilobytes is parsed in the background: its '
      'text shows meanwhile', (tester) async {
    await _pumpHtml(tester, '${'<p>Absatz</p>' * 300}<p>Ende</p>');

    expect(_text('Demo'), findsOneWidget);
    await _untilShown(tester, _text('Ende'));
    expect(_text('Demo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short body that would keep the parser busy is parsed in '
      'the background too', (tester) async {
    final String costly = _costlyButShort('<p>Ende</p>');
    expect(costly.length, lessThanOrEqualTo(inlineHtmlParseLimit));
    expect(parseHtmlInline(costly), isNull, reason: 'the fixture is costly');

    await _pumpHtml(tester, costly);

    expect(_text('Demo'), findsOneWidget);
    await _untilShown(tester, _text('Ende'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('thousands of rules opening a body are dropped in one go', (
    tester,
  ) async {
    // Each was removed from the front on its own, moving all the rest: most
    // of a second for twelve thousand, on the frame that shows the body.
    await _pumpHtml(tester, '${'<hr>' * 12000}<p>Ende</p>');
    final Finder end = _text('Ende');
    int slowest = 0;
    for (int i = 0; i < 100 && end.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      final Stopwatch frame = Stopwatch()..start();
      await tester.pump();
      slowest = math.max(slowest, frame.elapsedMilliseconds);
    }

    expect(end, findsOneWidget);
    expect(find.byType(Divider), findsNothing);
    expect(slowest, lessThan(300));
  });

  testWidgets('a data table of one long row above many short ones is laid '
      'out without padding every row to the longest', (tester) async {
    // 650 header cells and 650 rows of one cell: a grid padded to its
    // widest row would be 420,000 cells for 1,300 in the source.
    await _pumpHtml(
      tester,
      '<p>Tabelle</p><table><tr>${'<th>' * 650}</tr>${'<tr><td>' * 650}'
      '</table>',
    );
    await _untilShown(tester, _text('Tabelle'));

    expect(tester.allElements.length, lessThan(20000));
    expect(tester.takeException(), isNull);
    expect(_text('Tabelle'), findsOneWidget);
  });

  testWidgets('a data table too large to measure every column of is laid '
      'out as rows', (tester) async {
    // Every cell of a table measures its content for the column widths:
    // 10,000 of them took a frame of seconds, and again on every rebuild.
    await _pumpHtml(
      tester,
      '<p>Tabelle</p><table border="1">'
      '${'<tr>${'<td>z</td>' * 100}</tr>' * 100}</table>',
    );
    await _untilShown(tester, _text('Tabelle'));

    expect(find.byType(Table), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mebibyte of text with no place to break, spread over many '
      'elements, is laid out at once', (tester) async {
    final Stopwatch watch = Stopwatch()..start();
    await _pumpHtml(
      tester,
      '<p>Lang ${'<span>${'A' * 1000}</span>' * 1000}</p>',
    );
    await _untilShown(tester, _text('Lang'));

    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('embedded pictures larger than a message may decode are left '
      'out, with their description', (tester) async {
    // A few kilobytes each, but 64 million pixels — a quarter gigabyte —
    // once decoded, and a message lays out all its pictures at once.
    await _pumpHtml(
      tester,
      '<p>Bilder</p><img src="cid:a@demo" alt="Bombe A">'
      '<img src="cid:b@demo" alt="Bombe B"><img src="cid:ok@demo">',
      images: <String, Uint8List>{
        'a@demo': hugePng(8000, 8000),
        'b@demo': hugePng(8000, 8000),
        'ok@demo': _png,
      },
    );

    expect(find.byType(Image), findsOneWidget);
    expect(_text('Bombe A'), findsOneWidget);
    expect(_text('Bombe B'), findsOneWidget);
  });

  testWidgets('a picture that cannot be decoded shows its long alt text '
      'with places to break', (WidgetTester tester) async {
    // Its header passes, its pixels do not: the alt text any sender wrote
    // takes the picture's place, and a long unbreakable run of it froze the
    // app while it was laid out.
    final String alt = 'A' * (64 * 1024);
    await _pumpHtml(
      tester,
      '<p>Bild</p><img src="cid:kaputt@demo" alt="$alt">',
      images: <String, Uint8List>{'kaputt@demo': undecodablePng(10, 10)},
    );
    final Finder shown = find.textContaining('AAAA');
    await decodeUntil(tester, shown);

    final String text = tester.widget<Text>(shown).data!;
    expect(text, contains('\u200b'));
    expect(text.replaceAll('\u200b', ''), alt);
  });

  testWidgets('a data picture whose type does not decode leaves the text '
      'around it standing', (WidgetTester tester) async {
    // `UriData` accepts such a source and throws only once its media type is
    // read — an ArgumentError, which took the place of the whole body.
    for (final String source in <String>[
      'data:image/ä;base64,AAAA',
      'data:image/%zz;base64,AAAA',
      'data:image/png%;base64,AAAA',
      'data:image/%FF;base64,AAAA',
    ]) {
      expect(decodeMailDataImage(source), isNull, reason: source);
    }

    await _pumpHtml(
      tester,
      '<p>Davor</p><img alt="Skizze" src="data:image/ä;base64,AAAA">'
      '<img src="data:image/%zz;base64,AAAA"><p>Danach</p>',
    );

    expect(tester.takeException(), isNull);
    expect(_text('Davor'), findsOneWidget);
    expect(_text('Skizze'), findsOneWidget);
    expect(_text('Danach'), findsOneWidget);
  });

  testWidgets('the pictures of one message share one budget of pixels', (
    tester,
  ) async {
    // Each fits on its own; together they would not.
    await _pumpHtml(
      tester,
      '<p>Bilder</p><img src="cid:a@demo"><img src="cid:b@demo">'
      '<img src="cid:c@demo" alt="Zu viel">',
      images: <String, Uint8List>{
        'a@demo': hugePng(4096, 4096),
        'b@demo': hugePng(4096, 4096),
        'c@demo': hugePng(4096, 4096),
      },
    );

    expect(4096 * 4096 * 2, maxMailPicturePixels);
    expect(find.byType(Image), findsNWidgets(2));
    expect(_text('Zu viel'), findsOneWidget);
  });

  testWidgets('a large body shows its text at once and its layout once '
      'parsed off the UI isolate', (tester) async {
    // Parsing time does not follow size: a few kilobytes of end tags the
    // parser walks its whole stack for take seconds.
    await _pumpHtml(tester, '<p>Gestaltet</p>${'<p>Zeile</p>' * 2000}');

    expect(_text('Demo'), findsOneWidget);
    expect(_text('Gestaltet'), findsNothing);

    await _untilShown(tester, _text('Gestaltet'));
    expect(_text('Demo'), findsNothing);
  });

  testWidgets('shows an embedded banner and signature link in the mail body', (
    tester,
  ) async {
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2xUAAAAASUVORK5CYII=',
    );
    await pumpScreen(
      tester,
      Scaffold(
        body: MailHtmlBody(
          detail: MailMessageDetail(
            id: 'demo',
            subject: 'Demo',
            from: const MailAddress(email: 'demo@example.test'),
            to: const [],
            date: null,
            body: '',
            html: '''
            <img src="cid:demo%40example.test" alt="Demo banner">
            <p>Demo message</p>
            <p><a href="https://example.test">Demo signature</a></p>
            <img src="https://example.test/remote.png" alt="Remote graphic">
            <script>Ignore me</script>
          ''',
            inlineImages: {'demo@example.test': image},
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);
    // From the message's own bytes, decoded no larger than it declares.
    expect(
      tester.widget<Image>(find.byType(Image)).image,
      isA<BoundedImage>()
          .having((BoundedImage i) => i.inner, 'inner', isA<MemoryImage>())
          .having((BoundedImage i) => i.maxPixels, 'maxPixels', 1),
    );
    expect(
      find.textContaining('Demo message', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Demo signature', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Remote graphic'), findsOneWidget);
    expect(find.textContaining('Ignore me', findRichText: true), findsNothing);
  });
  testWidgets('collapses the quoted history of a reply until asked', (
    tester,
  ) async {
    await _pumpHtml(tester, '''
      <div>Demo Antwort</div>
      <div id="appendonsend"></div><hr>
      <div id="divRplyFwdMsg"><b>Von:</b> Demo</div>
      <div>Demo Original</div>
    ''');

    expect(_text('Demo Antwort'), findsOneWidget);
    expect(_text('Demo Original'), findsNothing);

    await tester.tap(find.text('Verlauf anzeigen'));
    await tester.pumpAndSettle();

    expect(_text('Demo Original'), findsOneWidget);
    expect(find.text('Verlauf ausblenden'), findsOneWidget);
  });

  testWidgets(
    'a rule that opens the body adds no second line under the header',
    (tester) async {
      // A forward with an empty preface starts with the client's separator;
      // the message header above already draws a rule there.
      await _pumpHtml(tester, '''
      <div><br></div><hr>
      <div><b>Von:</b> Demo</div>
      <hr>
      <div>Demo Original</div>
    ''');

      expect(_text('Demo Original'), findsOneWidget);
      expect(find.byType(Divider), findsOneWidget);
    },
  );

  testWidgets('counts unloaded remote pictures and skips tracking pixels', (
    tester,
  ) async {
    await _pumpHtml(tester, '''
      <p>Demo Newsletter</p>
      <img src="https://example.test/a.png" alt="Demo Banner">
      <a href="https://example.test/b"><img src="https://example.test/b.png"></a>
      <img src="https://example.test/deko.png">
      <img src="https://example.test/pixel.gif" width="1" height="1">
      <span style="display:none">Demo Vorschauzeile</span>
    ''');

    expect(
      find.text(
        '3 externe Bilder wurden zum Schutz deiner Privatsphäre nicht geladen.',
      ),
      findsOneWidget,
    );
    expect(find.text('Demo Banner'), findsOneWidget);
    expect(find.text('Externes Bild'), findsOneWidget);
    expect(_text('Demo Vorschauzeile'), findsNothing);
  });

  testWidgets('lays out a signature table with logo beside the name', (
    tester,
  ) async {
    await _pumpHtml(
      tester,
      '''
      <p>Demo Text</p>
      <div id="Signature">
        <table border="0" cellpadding="0"><tr>
          <td><img src="cid:logo@demo" width="120" height="60"></td>
          <td><b style="color:#1F4E79">Demo Person</b><br>
              <span style="font-size:9pt">Demo Abteilung</span><br>
              <img src="cid:icon@demo" width="16" height="16">
              <a href="https://example.test">example.test</a></td>
        </tr></table>
      </div>
    ''',
      images: <String, Uint8List>{'logo@demo': _png, 'icon@demo': _png},
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.byType(MailSignatureBlock), findsOneWidget);
    expect(_text('Demo Person'), findsOneWidget);
    expect(_text('Demo Abteilung'), findsOneWidget);
    final double logoRight = tester.getTopRight(find.byType(Image).first).dx;
    final double nameLeft = tester.getTopLeft(_text('Demo Person')).dx;
    expect(nameLeft, greaterThan(logoRight));
  });

  testWidgets('keeps a data table as a grid and lists with markers', (
    tester,
  ) async {
    await _pumpHtml(tester, '''
      <ol start="3"><li>Demo drei</li><li>Demo vier</li></ol>
      <ul><li>Demo Punkt</li></ul>
      <table><tr><th>Demo Tag</th><th>Demo Raum</th></tr>
      <tr><td>Montag</td><td>Demo 101</td></tr></table>
      <blockquote>Demo Zitat</blockquote>
    ''');

    expect(tester.takeException(), isNull);
    expect(find.text('3.'), findsOneWidget);
    expect(find.text('4.'), findsOneWidget);
    expect(find.text('•'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(_text('Demo 101'), findsOneWidget);
    expect(_text('Demo Zitat'), findsOneWidget);
  });

  testWidgets('drops a sender colour that would vanish in dark mode', (
    tester,
  ) async {
    await _pumpHtml(
      tester,
      '<p><span style="color:#000000">Demo dunkel</span> '
      '<span style="color:#FFC000">Demo hell</span></p>',
      themeMode: ThemeMode.dark,
    );

    TextStyle? styleOf(String text) {
      TextStyle? found;
      for (final RichText rich in tester.widgetList<RichText>(
        find.byType(RichText),
      )) {
        rich.text.visitChildren((InlineSpan span) {
          if (span is TextSpan && span.text?.contains(text) == true) {
            found = span.style;
          }
          return true;
        });
      }
      return found;
    }

    expect(styleOf('Demo dunkel')?.color, isNot(const Color(0xFF000000)));
    expect(styleOf('Demo hell')?.color, const Color(0xFFFFC000));
  });
  testWidgets('keeps the empty lines Outlook writes as nbsp paragraphs', (
    tester,
  ) async {
    await _pumpHtml(
      tester,
      '<p class="MsoNormal">Demo A</p><p class="MsoNormal">Demo B</p>'
      '<p class="MsoNormal">&nbsp;</p><p class="MsoNormal">Demo C</p>',
    );

    double top(String t) => tester.getTopLeft(_text(t)).dy;
    final double line = top('Demo B') - top('Demo A');
    expect(top('Demo C') - top('Demo B'), greaterThan(line * 1.8));
  });

  testWidgets('a very long message is laid out a part at a time, the rest '
      'on request', (WidgetTester tester) async {
    // Within the node budget a message can still hold some twelve thousand
    // paragraphs, every one of which was laid out when it opened — seconds
    // on a phone, before anything showed.
    await _pumpHtml(
      tester,
      '<p>Anfang</p>${'<p>Absatz</p>' * 3000}<p>Ende</p>',
    );
    await _untilShown(tester, _text('Anfang'));

    final int first = 'Absatz'.allMatches(_laidOutText(tester)).length;
    expect(first, inInclusiveRange(1, 2999));
    expect(
      find.textContaining('Ende', findRichText: true, skipOffstage: false),
      findsNothing,
    );

    for (int i = 0; i < 40; i++) {
      final Finder more = find.text('Weiterlesen', skipOffstage: false);
      if (more.evaluate().isEmpty) break;
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
    }

    expect('Absatz'.allMatches(_laidOutText(tester)).length, 3000);
    expect(
      find.textContaining('Ende', findRichText: true, skipOffstage: false),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the quoted history of a very long message waits until the '
      'message itself is laid out', (WidgetTester tester) async {
    await _pumpHtml(
      tester,
      '${'<p>Absatz</p>' * 3000}'
      '<div class="gmail_quote"><p>Am Montag schrieb Demo:</p>'
      '<blockquote><p>Alt</p></blockquote></div>',
    );
    await _untilShown(tester, _text('Absatz'));

    expect(find.text('Verlauf anzeigen', skipOffstage: false), findsNothing);
    for (int i = 0; i < 40; i++) {
      final Finder more = find.text('Weiterlesen', skipOffstage: false);
      if (more.evaluate().isEmpty) break;
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
    }
    expect(find.text('Verlauf anzeigen', skipOffstage: false), findsOneWidget);
  });

  testWidgets('clamps untrusted sender image dimensions and keeps wide banners '
      'out of inline icon layout', (WidgetTester tester) async {
    await _pumpHtml(
      tester,
      '<p>'
      '<img src="cid:tall@demo" height="999999999999999999999999999">'
      '<img src="cid:banner@demo" width="400" height="32">'
      '</p>',
      images: <String, Uint8List>{'tall@demo': _png, 'banner@demo': _png},
    );

    expect(tester.takeException(), isNull);
    final List<Finder> images = <Finder>[find.byType(Image)];
    expect(images.single, findsNWidgets(2));
    for (final Element element in find.byType(Image).evaluate()) {
      final Size size = element.size!;
      expect(size.height, lessThanOrEqualTo(1600));
      expect(size.width, lessThanOrEqualTo(1200));
    }
    // The 400x32 banner must not be placed inline inside a WidgetSpan.
    final Iterable<RichText> richTexts = tester.widgetList<RichText>(
      find.byType(RichText),
    );
    var widgetSpanCount = 0;
    for (final RichText rt in richTexts) {
      rt.text.visitChildren((InlineSpan span) {
        if (span is WidgetSpan) widgetSpanCount++;
        return true;
      });
    }
    expect(widgetSpanCount, 0);
  });
}
