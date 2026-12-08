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
/// Only the parser knows the tree it will build, so the parser decides
/// ([parseMailHtmlInBackground]).
Future<List<String>?> vetMailHtml(
  String html, {
  Duration timeLimit = mailHtmlVettingTimeLimit,
}) => parseMailHtmlInBackground(html, _imageSources, timeLimit: timeLimit);

List<String> _imageSources(dom.Document document) => <String>[
  for (final dom.Element image in document.querySelectorAll('img'))
    if (image.attributes['src'] case final String source) source,
];

/// Parses a mail's [html] in a background isolate and returns what [work]
/// makes of the tree there — or `null` when the HTML is not to be rendered.
///
/// In the background a crafted body can neither freeze the app nor overflow
/// its stack, and how long a parse takes does not follow from the size of
/// the source: a few kilobytes of end tags the parser walks its whole stack
/// for take seconds. HTML is refused when its tree nests deeper than
/// [maxMailHtmlNesting], holds more nodes than [mailHtmlNodeBudget] allows,
/// cannot be parsed, or takes longer than [timeLimit]; the isolate is then
/// stopped. [exceedsMailHtmlNesting] refuses the obvious cases first, for
/// free.
///
/// [work] runs in the isolate, and its result comes back without being
/// copied — the parsed tree itself, if that is what it returns.
Future<R?> parseMailHtmlInBackground<R extends Object>(
  String html,
  R Function(dom.Document document) work, {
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
    isolate = await Isolate.spawn<_ParseRequest>(
      _parseInBackground,
      (reply: answers.sendPort, html: html, work: work),
      // An isolate that dies without an answer sends this `null` instead.
      onExit: answers.sendPort,
    );
  } catch (_) {
    answers.close();
    answer.ignore();
    return null;
  }
  try {
    final Object? result = await answer;
    return result is R ? result : null;
  } finally {
    answers.close();
    isolate.kill(priority: Isolate.immediate);
  }
}

typedef _ParseRequest = ({
  SendPort reply,
  String html,
  Object Function(dom.Document document) work,
});

void _parseInBackground(_ParseRequest request) {
  Object? result;
  try {
    final dom.Document document = html_parser.parse(request.html);
    if (!domExceedsMailHtmlNesting(
      document,
      maxNodes: mailHtmlNodeBudget(request.html),
    )) {
      result = request.work(document);
    }
  } catch (_) {
    // Unparseable, or deeper than this isolate's stack: not rendered.
    result = null;
  }
  // Hands the result over without copying it, and ends the isolate.
  Isolate.exit(request.reply, result);
}
