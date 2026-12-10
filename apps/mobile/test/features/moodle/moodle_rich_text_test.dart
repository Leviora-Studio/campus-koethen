// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/links/safe_link_launcher.dart';
import 'package:campus_koethen/core/text/html_in_background.dart';

import 'dart:convert';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/features/moodle/application/moodle_providers.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_account.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_downloader.dart';
import 'package:campus_koethen/features/moodle/presentation/moodle_rich_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/crafted_images.dart';
import '../../support/pump_app.dart';
import '../../support/fake_moodle.dart';

class _ImageDownloader implements MoodleFileDownloader {
  final urls = <String>[];
  @override
  Future<AppDocument> download({
    required String token,
    required String fileUrl,
    required String fileName,
    String? declaredMimeType,
    int? declaredSize,
    MoodleDownloadProgress? onProgress,
    MoodleDownloadCancel? cancel,
  }) async {
    urls.add(fileUrl);
    if (fileName.endsWith('.svg')) {
      return AppDocument(
        filename: fileName,
        mediaType: 'image/svg+xml',
        bytes: Uint8List.fromList(
          utf8.encode(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><path d="M0 0 L10 10" stroke="black"/></svg>',
          ),
        ),
      );
    }
    if (fileName == 'bombe.png') {
      return AppDocument(
        filename: fileName,
        mediaType: 'image/png',
        bytes: hugePng(8000, 8000),
      );
    }
    return AppDocument(
      filename: fileName,
      mediaType: 'image/png',
      bytes: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lH8AAAAASUVORK5CYII=',
      ),
    );
  }
}

class _Launcher extends SafeLinkLauncher {
  final List<String?> opened = <String?>[];
  LinkLaunchResult result = LinkLaunchResult.opened;
  @override
  Future<LinkLaunchResult> open(String? rawUrl) async {
    opened.add(rawUrl);
    return result;
  }
}

/// The text of every paragraph laid out, offstage ones included.
String _laidOutText(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText, skipOffstage: false))
    .map((RichText text) => text.text.toPlainText())
    .join('\n');

/// Lets a background parse whose HTML is refused finish: the fallback shows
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

void main() {
  group('the parse', () {
    testWidgets('a description over two kilobytes is parsed in the '
        'background, its fallback shown meanwhile', (tester) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: MoodleRichText(
              fallback: 'Demo-Ersatz',
              htmlSource: '${'<p>Absatz</p>' * 300}<p>Ende</p>',
            ),
          ),
        ),
      );

      expect(find.text('Demo-Ersatz'), findsOneWidget);
      await decodeUntil(
        tester,
        find.textContaining('Ende', findRichText: true),
      );
      expect(find.text('Demo-Ersatz'), findsNothing);
    });

    testWidgets('a short description that would keep the parser busy is '
        'parsed in the background too', (tester) async {
      final StringBuffer costly = StringBuffer('<div>' * 60);
      while (costly.length < inlineHtmlParseLimit - 40) {
        costly.write('</h1>');
      }
      costly.write('<p>Ende</p>');
      expect(parseHtmlFragmentInline(costly.toString()), isNull);

      await pumpScreen(
        tester,
        Scaffold(
          body: MoodleRichText(
            fallback: 'Demo-Ersatz',
            htmlSource: costly.toString(),
          ),
        ),
      );

      expect(find.text('Demo-Ersatz'), findsOneWidget);
      await decodeUntil(
        tester,
        find.textContaining('Ende', findRichText: true),
      );
      expect(find.text('Demo-Ersatz'), findsNothing);
    });

    testWidgets('what was parsed is dropped from memory when Moodle signs '
        'out', (tester) async {
      final ProviderContainer container = await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(fallback: '', htmlSource: '<p>Demo-Kurs</p>'),
        ),
      );
      final MoodleParsedHtml parsed = container.read(moodleParsedHtmlProvider);
      expect(parsed.length, 1);

      container.read(moodleSessionGenerationProvider.notifier).advance();

      expect(parsed.length, 0);
      expect(container.read(moodleParsedHtmlProvider), isNot(same(parsed)));
    });
  });

  testWidgets('a very long description is laid out a part at a time, the '
      'rest on request', (tester) async {
    // Thousands of paragraphs, every one of which used to be laid out when
    // the course opened — for each section that has such a description.
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(
            fallback: '',
            htmlSource:
                '${'<p>Absatz</p>' * 3000}<a href="https://example.org/demo">Demo</a>',
          ),
        ),
      ),
    );
    await decodeUntil(
      tester,
      find.textContaining('Absatz', findRichText: true),
    );

    final int first = 'Absatz'.allMatches(_laidOutText(tester)).length;
    expect(first, inInclusiveRange(1, 2999));
    // Every link is offered from the start.
    expect(
      find.text('https://example.org/demo', skipOffstage: false),
      findsOneWidget,
    );

    for (int i = 0; i < 20; i++) {
      final Finder more = find.text('Weiterlesen', skipOffstage: false);
      if (more.evaluate().isEmpty) break;
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
    }

    expect('Absatz'.allMatches(_laidOutText(tester)).length, 3000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HTML nested too deep to walk shows its fallback text', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: MoodleRichText(
          fallback: 'Demo Ersatztext',
          htmlSource: '${'<span>' * 100000}Tief${'</span>' * 100000}',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _afterBackgroundParse(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Demo Ersatztext'), findsOneWidget);
  });

  testWidgets(
    'unsupported embeds remain visible with a deliberate browser link',
    (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(
            fallback: '',
            htmlSource: '<iframe src="https://example.org/embed/demo"></iframe><video src="https://example.org/video.mp4"></video>',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Einbettung in Moodle im Browser öffnen.'),
        findsNWidgets(2),
      );
      expect(find.text('https://example.org/embed/demo'), findsOneWidget);
    },
  );
  testWidgets('a picture whose address does not decode leaves the text '
      'around it standing', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(
        body: MoodleRichText(
          fallback: '',
          htmlSource:
              '<p>Davor</p>'
              '<img alt="Skizze" src="/pluginfile.php/1/mod_forum/post/2/a%FF.png">'
              '<audio src="/pluginfile.php/1/mod_forum/post/2/Gr%FC%DFe.mp3"></audio>'
              '<p>Danach</p>',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Davor'), findsOneWidget);
    expect(find.text('Skizze'), findsOneWidget);
    expect(find.textContaining('Danach'), findsOneWidget);
  });
  testWidgets('numbers ordered lists and ignores an exported document head', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const Scaffold(
        body: MoodleRichText(
          fallback: '',
          htmlSource:
              '<html><head><title>Kapitelkopf</title></head><body>'
              '<ol><li>Eins</li><li>Zwei</li></ol>'
              '<ul><li>Punkt</li></ul>'
              '<pre>a\n  b</pre></body></html>',
        ),
      ),
    );
    final text = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((widget) => widget.text.toPlainText())
        .join('|');
    expect(text, isNot(contains('Kapitelkopf')));
    expect(text, contains('1. Eins'));
    expect(text, contains('2. Zwei'));
    expect(text, contains('• Punkt'));
    expect(text, contains('a\n  b'));
  });
  testWidgets('automatically loads a safe SVG from Moodle', (tester) async {
    final downloader = _ImageDownloader();
    await pumpScreen(
      tester,
      const Scaffold(
        body: MoodleRichText(
          fallback: '',
          htmlSource: '<img alt="Demo SVG" src="/pluginfile.php/42/mod_page/content/1/demo.svg">',
        ),
      ),
      overrides: [
        moodleFileDownloaderProvider.overrideWithValue(downloader),
        moodleTokenStoreProvider.overrideWithValue(
          InMemoryMoodleTokenStore()
            ..token = const MoodleToken(value: 'fake', userId: 7),
        ),
        moodleCacheStoreProvider.overrideWithValue(InMemoryMoodleCacheStore()),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsOneWidget);
  });
  testWidgets('offers more than 500 embedded images', (tester) async {
    final html = List.generate(
      501,
      (i) =>
          '<img alt="Bild $i" src="/pluginfile.php/42/mod_page/content/1/$i.png">',
    ).join();
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(fallback: '', htmlSource: html),
        ),
      ),
    );
    await tester.pump();
    // A source this large is parsed in the background.
    await decodeUntil(tester, find.text('Bild 500', skipOffstage: false));
    expect(find.text('Bild 500', skipOffstage: false), findsOneWidget);
    expect(find.text('Bild laden', skipOffstage: false), findsNothing);
  });
  testWidgets('embedded audio downloads and plays only after a tap', (
    tester,
  ) async {
    const channel = MethodChannel('dev.erikengler.campuskoethen/moodle_audio');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final downloader = _ImageDownloader();
    await pumpScreen(
      tester,
      const Scaffold(
        body: MoodleRichText(
          fallback: '',
          htmlSource: '<audio controls src="/pluginfile.php/42/mod_page/content/1/demo.mp3"></audio>',
        ),
      ),
      overrides: [
        moodleFileDownloaderProvider.overrideWithValue(downloader),
        moodleTokenStoreProvider.overrideWithValue(
          InMemoryMoodleTokenStore()
            ..token = const MoodleToken(value: 'fake', userId: 7),
        ),
        moodleCacheStoreProvider.overrideWithValue(InMemoryMoodleCacheStore()),
      ],
    );
    expect(downloader.urls, isEmpty);
    await tester.tap(find.text('Audio abspielen'));
    await tester.pumpAndSettle();
    expect(downloader.urls, hasLength(1));
    expect(calls.where((call) => call.method == 'play'), hasLength(1));
    await tester.tap(find.text('Audio pausieren'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.method == 'pause'), hasLength(1));
  });

  testWidgets(
    'embedded audio resets on finished event and does not replay on pause failure',
    (tester) async {
      const channel = MethodChannel(
        'dev.erikengler.campuskoethen/moodle_audio',
      );
      final calls = <MethodCall>[];
      String? sessionId;
      var failPause = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.arguments case {'id': final String id}
                when call.method == 'play') {
              sessionId = id;
            }
            if (call.method == 'pause' && failPause) {
              throw PlatformException(code: 'unavailable');
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final downloader = _ImageDownloader();
      await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(
            fallback: '',
            htmlSource: '<audio controls src="/pluginfile.php/42/mod_page/content/1/demo.mp3"></audio>',
          ),
        ),
        overrides: [
          moodleFileDownloaderProvider.overrideWithValue(downloader),
          moodleTokenStoreProvider.overrideWithValue(
            InMemoryMoodleTokenStore()
              ..token = const MoodleToken(value: 'fake', userId: 7),
          ),
          moodleCacheStoreProvider.overrideWithValue(
            InMemoryMoodleCacheStore(),
          ),
        ],
      );

      await tester.tap(find.text('Audio abspielen'));
      await tester.pumpAndSettle();
      expect(find.text('Audio pausieren'), findsOneWidget);
      expect(sessionId, isNotNull);

      // Native playback finishes naturally -> button returns to "Audio abspielen".
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('finished', <String, Object?>{'id': sessionId}),
            ),
            (_) {},
          );
      await tester.pumpAndSettle();
      expect(find.text('Audio abspielen'), findsOneWidget);

      // Start playing again, then make pause throw PlatformException(unavailable):
      // tapping Pause must NOT replay the audio from the start.
      await tester.tap(find.text('Audio abspielen'));
      await tester.pumpAndSettle();
      expect(find.text('Audio pausieren'), findsOneWidget);
      final int playsBeforePause = calls
          .where((MethodCall c) => c.method == 'play')
          .length;
      failPause = true;
      await tester.tap(find.text('Audio pausieren'));
      await tester.pumpAndSettle();
      expect(find.text('Audio abspielen'), findsOneWidget);
      expect(
        calls.where((MethodCall c) => c.method == 'play').length,
        playsBeforePause,
      );
    },
  );
  testWidgets(
    'renders MathML semantics, limits and matrices as readable text',
    (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(
            fallback: '',
            htmlSource:
                '<math><semantics><munder><mo>∑</mo><mi>i</mi></munder><annotation>ignored</annotation></semantics>'
                '<mtable><mtr><mtd><mn>1</mn></mtd><mtd><mn>2</mn></mtd></mtr></mtable></math>',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((e) => e.text.toPlainText())
          .join();
      expect(text, contains('(∑)_(i)'));
      expect(text, contains('[1, 2]'));
      expect(text, isNot(contains('ignored')));
    },
  );
  testWidgets(
    'renders combined indices and nth roots without losing operands',
    (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(
            fallback: '',
            htmlSource:
                '<math><msubsup><mi>x</mi><mn>1</mn><mn>2</mn></msubsup>'
                '<mroot><mi>y</mi><mn>3</mn></mroot></math>',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final result = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((e) => e.text.toPlainText())
          .join();
      expect(result, contains('(x)_(1)^(2)'));
      expect(result, contains('root(3, y)'));
    },
  );
  testWidgets('loads Moodle images automatically and clears them on sign-out', (
    tester,
  ) async {
    final downloader = _ImageDownloader();
    final container = await pumpScreen(
      tester,
      const Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(
            fallback: '',
            htmlSource: '<p>Vorher<img src="/pluginfile.php/42/mod_page/content/1/demo.png" alt="Demo-Bild">Nachher</p><img src="https://example.org/image.png" alt="Fremdbild">',
          ),
        ),
      ),
      overrides: [
        moodleFileDownloaderProvider.overrideWithValue(downloader),
        moodleTokenStoreProvider.overrideWithValue(
          InMemoryMoodleTokenStore()
            ..token = const MoodleToken(value: 'fake-token', userId: 7),
        ),
        moodleCacheStoreProvider.overrideWithValue(InMemoryMoodleCacheStore()),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Bild laden'), findsNothing);
    expect(downloader.urls, [
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_page/content/1/demo.png',
    ]);
    expect(find.byType(Image), findsOneWidget);
    await container.read(moodleTokenStoreProvider).clear();
    container.read(moodleSessionGenerationProvider.notifier).advance();
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.text('Bild laden'), findsNothing);
  });
  testWidgets('a picture too large to decode is not decoded', (tester) async {
    // A course editor's PNG of a few kilobytes that declares 8000 × 8000
    // pixels: decoded whole before it is scaled to 1200, 256 MB.
    await pumpScreen(
      tester,
      const Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(
            fallback: '',
            htmlSource: '<img src="/pluginfile.php/42/mod_page/content/1/bombe.png" alt="Demo-Bombe">',
          ),
        ),
      ),
      overrides: [
        moodleFileDownloaderProvider.overrideWithValue(_ImageDownloader()),
        moodleTokenStoreProvider.overrideWithValue(
          InMemoryMoodleTokenStore()
            ..token = const MoodleToken(value: 'fake-token', userId: 7),
        ),
        moodleCacheStoreProvider.overrideWithValue(InMemoryMoodleCacheStore()),
      ],
    );
    await tester.pumpAndSettle();
    final Finder unavailable = find.textContaining('Bild kann hier nicht');
    await decodeUntil(tester, unavailable);

    expect(unavailable, findsOneWidget);
  });
  testWidgets(
    'unknown MathML reports a browser fallback instead of flattening',
    (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(
            fallback: '',
            htmlSource:
                '<math><mfrac><mn>1</mn><mn>2</mn><mn>3</mn></mfrac></math>',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Formel in Moodle im Browser anzeigen',
          findRichText: true,
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'renders table cells distinctly and a supported MathML fraction',
    (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(
            fallback: '',
            htmlSource:
                '<table><tr><th>Demo A</th><th>Demo B</th></tr>'
                '<tr><td>1</td><td>2</td></tr></table>'
                '<p><math><mfrac><mn>1</mn><mn>2</mn></mfrac></math></p>',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final texts = tester.widgetList<RichText>(find.byType(RichText));
      final result = texts.map((value) => value.text.toPlainText()).join('\n');
      expect(result, contains('Demo A | Demo B'));
      expect(result, contains('(1)/(2)'));
    },
  );

  testWidgets('long link remains usable on a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final launcher = _Launcher();
    await pumpScreen(
      tester,
      const Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(
            fallback: '',
            htmlSource: '<p><a href="https://example.org/a-very-long-example-path-for-a-learning-resource">Demo</a></p>',
          ),
        ),
      ),
      textScaler: const TextScaler.linear(2),
      overrides: [linkLauncherProvider.overrideWithValue(launcher)],
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text(
        'https://example.org/a-very-long-example-path-for-a-learning-resource',
      ),
      findsOneWidget,
    );
  });

  testWidgets('offers safe links only after a deliberate tap', (tester) async {
    final launcher = _Launcher();
    await pumpScreen(
      tester,
      const Scaffold(
        body: MoodleRichText(
          fallback: '',
          htmlSource:
              '<p><a href="https://example.org/guide">Details</a></p>'
              '<a href="/mod/page/view.php?id=42">Seite</a>'
              '<a href="https://moodle.hs-anhalt.de/file?token=secret">Secret</a>'
              '<a href="javascript:alert(1)">Unsafe</a>'
              '<iframe><a href="https://example.org/frame">Hidden</a></iframe>',
        ),
      ),
      overrides: [linkLauncherProvider.overrideWithValue(launcher)],
    );
    await tester.pumpAndSettle();
    expect(launcher.opened, isEmpty);
    expect(find.text('https://example.org/guide'), findsOneWidget);
    expect(
      find.text('https://moodle.hs-anhalt.de/mod/page/view.php?id=42'),
      findsOneWidget,
    );
    expect(find.textContaining('token=secret'), findsNothing);
    expect(find.text('https://example.org/frame'), findsNothing);
    await tester.tap(find.text('https://example.org/guide'));
    await tester.pumpAndSettle();
    expect(launcher.opened, <String>['https://example.org/guide']);
  });

  testWidgets('rejects untrusted URLs and reports failed opening', (
    tester,
  ) async {
    final launcher = _Launcher()..result = LinkLaunchResult.failed;
    await pumpScreen(
      tester,
      const Scaffold(
        body: MoodleRichText(
          fallback: '',
          htmlSource:
              '<a href="https://example.org/path">Demo</a>'
              '<a href="https://user@example.org/">User info</a>'
              '<a href="https://example.org/path?value=secret">Query</a>'
              '<a href="https://example.org/path#secret">Fragment</a>'
              '<a href="//example.org/">Protocol relative</a>'
              '<a href="https://moodle.hs-anhalt.de/mod/page/view.php?id=42&amp;wstoken=secret">Token</a>'
              '<a href="https://moodle.hs-anhalt.de:444/mod/page/view.php?id=42">Port</a>'
              '<a href="https://example.org/path">Duplicate</a>',
        ),
      ),
      overrides: [linkLauncherProvider.overrideWithValue(launcher)],
    );
    await tester.pumpAndSettle();
    expect(find.text('https://example.org/path'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    expect(
      find.textContaining('Einige Links können hier nicht geöffnet werden'),
      findsOneWidget,
    );
    await tester.tap(find.text('https://example.org/path'));
    await tester.pumpAndSettle();
    expect(launcher.opened, <String>['https://example.org/path']);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('the plain text shown for refused HTML has places to break', (
    tester,
  ) async {
    // Moodle's own plain text of the same course editor's HTML.
    final String fallback = 'A' * (128 * 1024);
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(
            fallback: fallback,
            htmlSource: '<span>' * 100000,
          ),
        ),
      ),
    );

    final String shown = tester.widget<Text>(find.byType(Text).first).data!;
    expect(shown, contains('\u200b'));
    expect(shown.replaceAll('\u200b', ''), fallback);
    await _afterBackgroundParse(tester);
    expect(find.byType(RichText), findsWidgets);
  });

  testWidgets('half a million letters with no place to break are laid out '
      'at once', (tester) async {
    // A forum post by anyone in the course. The line breaker searches an
    // unbreakable run again for every line it cuts: the square of its length.
    final String run = 'A' * (512 * 1024);
    final Stopwatch watch = Stopwatch()..start();
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(fallback: '', htmlSource: '<p>$run</p>'),
        ),
      ),
    );
    // A source this large is parsed in the background.
    await decodeUntil(tester, find.textContaining('AAAA', findRichText: true));

    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    final String shown = tester
        .widget<RichText>(find.byType(RichText).first)
        .text
        .toPlainText();
    expect(shown.replaceAll('\u200b', ''), run);
  });

  testWidgets('formatting a block closed is not reopened in every block '
      'after it', (tester) async {
    final Stopwatch watch = Stopwatch()..start();
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(
            fallback: '',
            htmlSource:
                '<div>${<String>[for (int i = 0; i < 500; i++) '<b id="b$i">'].join()}'
                '</div>${'<p>x</p>' * 6000}<p>Ende</p>',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A source this large is parsed in the background, and its first part
    // laid out.
    await decodeUntil(tester, find.textContaining('x', findRichText: true));

    // As written: well under a second. Multiplied — 500 elements in each
    // of 6000 paragraphs — the parse and the walk took seconds.
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));

    // The rest follows on request, to the end.
    for (int i = 0; i < 20; i++) {
      final Finder more = find.text('Weiterlesen', skipOffstage: false);
      if (more.evaluate().isEmpty) break;
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
    }
    expect(
      find.textContaining('Ende', findRichText: true, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('long descriptions are read without holding up the screen, '
      'their text shown meanwhile', (tester) async {
    // Each passes every check before the parse and then costs the parser a
    // twentieth of a second, several times that on a phone — and a course
    // page shows one for each of its sections.
    //
    // The first screen of a test run builds slowly on its own.
    await pumpScreen(
      tester,
      const Scaffold(
        body: MoodleRichText(fallback: '', htmlSource: '<p>Demo</p>'),
      ),
    );
    final Stopwatch watch = Stopwatch()..start();
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: <Widget>[
              for (int i = 0; i < 12; i++)
                MoodleRichText(
                  fallback: 'Demo-Ersatz $i',
                  htmlSource:
                      '${'<span>' * 500}${'</y<>' * 7000}<p>Demo-Kurs $i.</p>',
                ),
            ],
          ),
        ),
      ),
    );

    expect(watch.elapsed, lessThan(const Duration(milliseconds: 300)));
    expect(find.text('Demo-Ersatz 0'), findsOneWidget);
    // Waits, without fake time, for every background parse to answer.
    for (
      int i = 0;
      i < 250 && find.textContaining('Demo-Ersatz').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    for (int i = 0; i < 12; i++) {
      expect(
        find.textContaining('Demo-Kurs $i.', findRichText: true),
        findsOneWidget,
      );
    }
    expect(find.text('Demo-Ersatz 0'), findsNothing);
  });

  testWidgets(
    'rejects BiDi overrides and encoded controls in Moodle HTML links',
    (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: MoodleRichText(
            fallback: '',
            htmlSource:
                '<a href="https://example.org/\u202Efdp.exe">BiDi</a>'
                '<a href="https://example.org/%E2%80%AEspoof">EncodedBiDi</a>'
                '<a href="https://example.org/%0D%0AInjected">EncodedCRLF</a>',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('example.org'), findsNothing);
      expect(
        find.textContaining('Einige Links können hier nicht geöffnet werden'),
        findsOneWidget,
      );
    },
  );

  testWidgets('bounds concurrent and auto-loaded embedded Moodle images', (
    tester,
  ) async {
    final downloader = _ConcurrencyTrackingDownloader();
    final html = List.generate(
      40,
      (i) =>
          '<img alt="Bild $i" src="/pluginfile.php/42/mod_page/content/1/$i.png">',
    ).join();
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(fallback: '', htmlSource: html),
        ),
      ),
      overrides: [
        moodleFileDownloaderProvider.overrideWithValue(downloader),
        moodleTokenStoreProvider.overrideWithValue(
          InMemoryMoodleTokenStore()
            ..token = const MoodleToken(value: 'fake-token', userId: 7),
        ),
        moodleCacheStoreProvider.overrideWithValue(InMemoryMoodleCacheStore()),
      ],
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(downloader.peakConcurrent, lessThanOrEqualTo(3));
    expect(downloader.totalCalls, lessThanOrEqualTo(32));
  });
}

class _ConcurrencyTrackingDownloader implements MoodleFileDownloader {
  int _active = 0;
  int peakConcurrent = 0;
  int totalCalls = 0;

  @override
  Future<AppDocument> download({
    required String token,
    required String fileUrl,
    required String fileName,
    String? declaredMimeType,
    int? declaredSize,
    MoodleDownloadProgress? onProgress,
    MoodleDownloadCancel? cancel,
  }) async {
    totalCalls++;
    _active++;
    if (_active > peakConcurrent) peakConcurrent = _active;
    await Future<void>.delayed(const Duration(milliseconds: 1));
    _active--;
    return AppDocument(
      filename: fileName,
      mediaType: 'image/png',
      bytes: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lH8AAAAASUVORK5CYII=',
      ),
    );
  }
}
