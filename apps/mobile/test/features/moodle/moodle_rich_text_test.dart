// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/links/safe_link_launcher.dart';
import 'dart:convert';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/features/moodle/application/moodle_providers.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_account.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_downloader.dart';
import 'package:campus_koethen/features/moodle/presentation/moodle_rich_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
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
  testWidgets('loads Moodle images only on tap and clears them on session change', (
    tester,
  ) async {
    final downloader = _ImageDownloader();
    final container = await pumpScreen(
      tester,
      const Scaffold(
        body: SingleChildScrollView(
          child: MoodleRichText(
            fallback: '',
            htmlSource:
                '<p>Vorher<img src="/pluginfile.php/42/mod_page/content/1/demo.png" alt="Demo-Bild">Nachher</p><img src="https://example.org/image.png" alt="Fremdbild">',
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
    expect(downloader.urls, isEmpty);
    expect(find.text('Bild laden'), findsOneWidget);
    await tester.tap(find.text('Bild laden'));
    await tester.pumpAndSettle();
    expect(downloader.urls, [
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_page/content/1/demo.png',
    ]);
    expect(find.byType(Image), findsOneWidget);
    container.read(moodleSessionGenerationProvider.notifier).advance();
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.text('Bild laden'), findsOneWidget);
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
            htmlSource:
                '<p><a href="https://example.org/a-very-long-example-path-for-a-learning-resource">Demo</a></p>',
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
}
