// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:html/dom.dart' as dom;

import '../isolates/run_isolated.dart';
import 'bounded_html.dart';

// The one way untrusted HTML — a mail any sender wrote, a page any course
// editor wrote — is parsed while the app runs: on the UI isolate only when it
// is short, otherwise in a background isolate with a time limit.

/// How long the background parse of one piece of untrusted HTML may take. A
/// long newsletter or course page parses in well under a second, even on a
/// slow phone.
const Duration htmlParseTimeLimit = Duration(seconds: 10);

/// Untrusted HTML up to this length may be parsed on the UI isolate, where a
/// widget needs the tree before it can show anything ([parseHtmlInline]);
/// anything longer is parsed in the background ([parseHtmlInBackground]).
const int inlineHtmlParseLimit = 2 * 1024;

/// How much work the parser may do on the UI isolate ([maxHtmlParseSteps]).
///
/// How long a parse takes does not follow from the length of the source: a
/// couple of kilobytes of end tags the parser walks its whole stack for
/// cost fifteen milliseconds on a desktop, several frames on a phone. Within
/// this budget the costliest short source found so far stops after seven,
/// and is then parsed in the background; an ordinary one needs a twentieth
/// of the budget.
const int maxInlineHtmlParseSteps = 200000;

/// [html] parsed on the spot when it is short and cheap to parse:
/// `(tree: …)` with the document, or with `null` when it is refused — or
/// `null` itself when it is to be parsed in the background
/// ([parseHtmlInBackground]).
({dom.Document? tree})? parseHtmlInline(String html) =>
    html.length > inlineHtmlParseLimit
    ? null
    : parseBoundedHtmlWithin(html, maxSteps: maxInlineHtmlParseSteps);

/// [parseHtmlInline] for a fragment ([parseBoundedHtmlFragment]).
({dom.DocumentFragment? tree})? parseHtmlFragmentInline(String html) =>
    html.length > inlineHtmlParseLimit
    ? null
    : parseBoundedHtmlFragmentWithin(html, maxSteps: maxInlineHtmlParseSteps);

/// What [work] makes of the tree of untrusted [html], parsed in a background
/// isolate ([parseBoundedHtml]) — or `null` when the HTML is refused, before
/// or during the parse, or when the parser or [work] fails on it.
///
/// Throws [IsolatedWorkFailed] when the parse takes longer than [timeLimit]
/// or its isolate ends without an answer: nothing is known about the HTML
/// then, and it may be tried again later.
///
/// The UI isolate does nothing per character of [html]: the checks before
/// the parse run in the background too. [work] runs there as well, so it
/// should be a top-level function, or a closure over nothing but what may be
/// copied to another isolate; its result comes back without being copied.
Future<R?> parseHtmlInBackground<R extends Object>(
  String html,
  R Function(dom.Document document) work, {
  Duration timeLimit = htmlParseTimeLimit,
}) => _inBackground(_parseDocumentThen<R>, (html: html, work: work), timeLimit);

/// [parseHtmlInBackground] for a fragment: HTML that is part of a page, such
/// as a Moodle description ([parseBoundedHtmlFragment]).
Future<R?> parseHtmlFragmentInBackground<R extends Object>(
  String html,
  R Function(dom.DocumentFragment fragment) work, {
  Duration timeLimit = htmlParseTimeLimit,
}) => _inBackground(_parseFragmentThen<R>, (html: html, work: work), timeLimit);

/// The fragment itself, for [parseHtmlFragmentInBackground] when the caller
/// walks the tree on its own.
dom.DocumentFragment wholeHtmlFragment(dom.DocumentFragment fragment) =>
    fragment;

Future<R?> _inBackground<A, R extends Object>(
  R? Function(A request) parse,
  A request,
  Duration timeLimit,
) async {
  try {
    return await runIsolated(parse, request, timeLimit: timeLimit);
  } on IsolatedWorkFailed {
    rethrow;
  } catch (_) {
    // The parser or the work threw — in a debug build, also one of the
    // parser's own assertions on malformed markup: not rendered.
    return null;
  }
}

R? _parseDocumentThen<R extends Object>(
  ({String html, R Function(dom.Document document) work}) request,
) {
  final dom.Document? document = parseBoundedHtml(request.html);
  return document == null ? null : request.work(document);
}

R? _parseFragmentThen<R extends Object>(
  ({String html, R Function(dom.DocumentFragment fragment) work}) request,
) {
  final dom.DocumentFragment? fragment = parseBoundedHtmlFragment(request.html);
  return fragment == null ? null : request.work(fragment);
}
