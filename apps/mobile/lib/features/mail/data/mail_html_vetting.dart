// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:isolate';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../domain/mail_html_limits.dart';

/// How long the background parse of one mail's HTML may take. A large
/// newsletter parses in well under a second even on a slow phone.
const Duration mailHtmlVettingTimeLimit = Duration(seconds: 10);

/// Decides whether a mail's [html] may be parsed and rendered, and returns
/// the `src` of every picture in it — or `null` when it is to be shown as
/// its text instead.
///
/// Any sender chooses the body, and it arrives with the automatic prefetch.
/// Only the parser knows the tree it will build, so the parser decides: in a
/// background isolate, where a crafted body can neither freeze the app nor
/// overflow its stack. HTML is refused when that tree nests deeper than
/// [maxMailHtmlNesting], holds more nodes than its source can account for,
/// cannot be parsed, or takes longer than [timeLimit]; the isolate is then
/// stopped. [exceedsMailHtmlNesting] refuses the obvious cases first, for
/// free.
Future<List<String>?> vetMailHtml(
  String html, {
  Duration timeLimit = mailHtmlVettingTimeLimit,
}) async {
  if (exceedsMailHtmlNesting(html)) return null;
  final ReceivePort answers = ReceivePort();
  // Listening, and the clock, start before the isolate does.
  final Future<Object?> answer = answers.first.timeout(
    timeLimit,
    onTimeout: () => null,
  );
  final Isolate isolate;
  try {
    isolate = await Isolate.spawn<(SendPort, String)>(
      _vet,
      (answers.sendPort, html),
      // An isolate that dies without an answer sends this `null` instead.
      onExit: answers.sendPort,
    );
  } catch (_) {
    answers.close();
    answer.ignore();
    return null;
  }
  try {
    final Object? sources = await answer;
    return sources is List
        ? <String>[
            for (final Object? source in sources)
              if (source is String) source,
          ]
        : null;
  } finally {
    answers.close();
    isolate.kill(priority: Isolate.immediate);
  }
}

void _vet((SendPort, String) request) {
  final (SendPort reply, String html) = request;
  try {
    final dom.Document document = html_parser.parse(html);
    if (domExceedsMailHtmlNesting(
      document,
      maxNodes: mailHtmlNodeBudget(html),
    )) {
      reply.send(null);
      return;
    }
    reply.send(<String>[
      for (final dom.Element image in document.querySelectorAll('img'))
        if (image.attributes['src'] case final String source) source,
    ]);
  } catch (_) {
    // Unparseable, or deeper than this isolate's stack: not rendered.
    reply.send(null);
  }
}
