// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/links/linkified_text.dart';
import 'package:campus_koethen/core/links/safe_link_launcher.dart';
import 'package:campus_koethen/features/mail/domain/mail_message.dart';
import 'package:campus_koethen/features/mail/presentation/mail_html_body.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

class _FakeLauncher implements SafeLinkLauncher {
  final List<String> opened = <String>[];

  @override
  Future<LinkLaunchResult> open(String? rawUrl) async {
    if (rawUrl != null) opened.add(rawUrl);
    return LinkLaunchResult.opened;
  }
}

Future<_FakeLauncher> _pump(WidgetTester tester, Widget body) async {
  final _FakeLauncher launcher = _FakeLauncher();
  await pumpScreen(
    tester,
    Scaffold(body: SingleChildScrollView(child: body)),
    overrides: <Override>[linkLauncherProvider.overrideWithValue(launcher)],
  );
  await tester.pumpAndSettle();
  return launcher;
}

Future<_FakeLauncher> _pumpHtml(WidgetTester tester, String html) => _pump(
  tester,
  MailHtmlBody(
    detail: MailMessageDetail(
      id: 'demo',
      subject: 'Demo',
      from: const MailAddress(email: 'demo@example.test'),
      to: const <MailAddress>[],
      date: null,
      body: 'Demo',
      html: html,
    ),
  ),
);

Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

/// Taps the first letters of the paragraph showing [text]. The paragraph is
/// as wide as the screen, so its centre is usually past the end of a short
/// link.
Future<void> _tapStartOf(WidgetTester tester, String text) => tester.tapAt(
  tester.getTopLeft(find.textContaining(text, findRichText: true).first) +
      const Offset(6, 8),
);

/// Triggers the recognizer of the link span reading [linkText] in the one
/// [LinkifiedText] on screen, as a tap on its glyphs would.
void _tapPlainLink(WidgetTester tester, String linkText) {
  final SelectableText text = tester.widget<SelectableText>(
    find.descendant(
      of: find.byType(LinkifiedText),
      matching: find.byType(SelectableText),
    ),
  );
  TapGestureRecognizer? found;
  void visit(InlineSpan span) {
    if (span is TextSpan) {
      if (span.text == linkText && span.recognizer is TapGestureRecognizer) {
        found = span.recognizer! as TapGestureRecognizer;
      }
      span.children?.forEach(visit);
    }
  }

  visit(text.textSpan!);
  expect(found, isNotNull, reason: 'no link span for "$linkText"');
  found!.onTap!();
}

void main() {
  // The visible text of a link is whatever its sender wrote. Anyone can send
  // a message, so where a link really leads is shown before the app hands it
  // to the browser.
  group('a link in a received message', () {
    testWidgets('names its real host before anything opens', (tester) async {
      final _FakeLauncher launcher = await _pumpHtml(
        tester,
        '<p><a href="https://attacker.example/login">moodle.hs-anhalt.de</a></p>',
      );

      await _tapStartOf(tester, 'moodle.hs-anhalt.de');
      await tester.pumpAndSettle();

      expect(launcher.opened, isEmpty);
      expect(find.text('Link öffnen?'), findsOneWidget);
      expect(_inDialog('attacker.example'), findsOneWidget);
      expect(_inDialog('https://attacker.example/login'), findsOneWidget);

      await tester.tap(find.text('Öffnen'));
      await tester.pumpAndSettle();

      expect(launcher.opened, <String>['https://attacker.example/login']);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('stays closed when the reader cancels', (tester) async {
      final _FakeLauncher launcher = await _pumpHtml(
        tester,
        '<p><a href="https://attacker.example/login">Hier anmelden</a></p>',
      );

      await _tapStartOf(tester, 'Hier anmelden');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      expect(launcher.opened, isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('refuses a link carrying credentials / userinfo outright', (
      tester,
    ) async {
      final _FakeLauncher launcher = await _pumpHtml(
        tester,
        '<p><a href="https://moodle.hs-anhalt.de@attacker.example/">Moodle</a></p>',
      );

      await _tapStartOf(tester, 'Moodle');
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(launcher.opened, isEmpty);
    });

    testWidgets(
      'refuses disallowed schemes and unsafe mailto params without showing a dialog',
      (tester) async {
        final _FakeLauncher launcher = await _pumpHtml(
          tester,
          '<p><a href="mailto:info@hs-anhalt.de?bcc=leak@evil.example">Mail</a></p>',
        );

        await _tapStartOf(tester, 'Mail');
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(launcher.opened, isEmpty);
      },
    );

    testWidgets('shows a look-alike letter from another script', (
      tester,
    ) async {
      // A Cyrillic "а" in place of the Latin "a".
      await _pumpHtml(
        tester,
        '<p><a href="https://hs-аnhalt.de/login">Login</a></p>',
      );

      await _tapStartOf(tester, 'Login');
      await tester.pumpAndSettle();

      expect(_inDialog('hs-%D0%B0nhalt.de'), findsOneWidget);
      expect(_inDialog('hs-anhalt.de'), findsNothing);
    });

    testWidgets('behind a picture asks as well', (tester) async {
      final _FakeLauncher launcher = await _pumpHtml(
        tester,
        '<p><a href="https://attacker.example/"><img src="https://example.test/banner.png" alt="Demo banner"></a></p>',
      );

      await tester.tap(find.text('Demo banner'));
      await tester.pumpAndSettle();

      expect(launcher.opened, isEmpty);
      expect(_inDialog('attacker.example'), findsOneWidget);
    });

    testWidgets('in a plain-text message asks as well', (tester) async {
      final _FakeLauncher launcher = await _pump(
        tester,
        const MailPlainTextBody(
          text: 'Bitte hier bestätigen: https://attacker.example/login',
        ),
      );

      _tapPlainLink(tester, 'https://attacker.example/login');
      await tester.pumpAndSettle();

      expect(launcher.opened, isEmpty);
      expect(_inDialog('attacker.example'), findsOneWidget);

      await tester.tap(find.text('Öffnen'));
      await tester.pumpAndSettle();

      expect(launcher.opened, <String>['https://attacker.example/login']);
    });
  });
}
