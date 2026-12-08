// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:html/dom.dart' as dom;

import '../../../core/isolates/run_isolated.dart';
import '../../../core/text/html_in_background.dart';

/// How long the background parse of one mail's HTML may take. A large
/// newsletter parses in well under a second even on a slow phone.
const Duration mailHtmlVettingTimeLimit = htmlParseTimeLimit;

/// What the background check made of a mail's HTML.
final class MailHtmlVetting {
  /// The HTML may be rendered; [imageSources] are the `src` of its pictures.
  const MailHtmlVetting.sane(List<String> this.imageSources) : decided = true;

  /// The HTML is to be shown as its text.
  const MailHtmlVetting.refused() : imageSources = null, decided = true;

  /// The check ran out of time, or its isolate ended: nothing is known about
  /// the HTML. Shown as text for now, and checked again next time.
  const MailHtmlVetting.undecided() : imageSources = null, decided = false;

  final List<String>? imageSources;

  /// False only when the check could not finish.
  final bool decided;
}

/// Decides whether a mail's [html] may be parsed and rendered.
///
/// Any sender chooses the body, and it arrives with the automatic prefetch.
/// Only the parser knows the tree it will build, so the parser decides, in
/// the background ([parseHtmlInBackground]). A check that runs out of
/// [timeLimit] — on a phone busy with something else, say — decides nothing
/// ([MailHtmlVetting.undecided]).
Future<MailHtmlVetting> checkMailHtml(
  String html, {
  Duration timeLimit = mailHtmlVettingTimeLimit,
}) async {
  try {
    final List<String>? sources = await parseHtmlInBackground(
      html,
      _imageSources,
      timeLimit: timeLimit,
    );
    return sources == null
        ? const MailHtmlVetting.refused()
        : MailHtmlVetting.sane(sources);
  } on IsolatedWorkFailed {
    return const MailHtmlVetting.undecided();
  }
}

/// The `src` of every picture in a mail's [html] — or `null` when it is to
/// be shown as its text, for now or for good ([checkMailHtml]).
Future<List<String>?> vetMailHtml(
  String html, {
  Duration timeLimit = mailHtmlVettingTimeLimit,
}) async => (await checkMailHtml(html, timeLimit: timeLimit)).imageSources;

List<String> _imageSources(dom.Document document) => <String>[
  for (final dom.Element image in document.querySelectorAll('img'))
    if (image.attributes['src'] case final String source) source,
];

/// What [work] makes of the tree of a mail's [html], parsed in the
/// background ([parseHtmlInBackground]) — or `null` when the HTML is not to
/// be rendered, also when the parse takes longer than [timeLimit].
///
/// [work] runs in the isolate, and its result comes back without being
/// copied — the parsed tree itself, if that is what it returns.
Future<R?> parseMailHtmlInBackground<R extends Object>(
  String html,
  R Function(dom.Document document) work, {
  Duration timeLimit = mailHtmlVettingTimeLimit,
}) async {
  try {
    return await parseHtmlInBackground(html, work, timeLimit: timeLimit);
  } on IsolatedWorkFailed {
    return null;
  }
}
