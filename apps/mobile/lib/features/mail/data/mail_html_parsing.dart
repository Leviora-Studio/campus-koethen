// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:html/dom.dart' as dom;

import '../../../core/text/bounded_html.dart';

/// Parses a mail's [html] into a tree that holds about as many nodes as its
/// source has tags — or returns `null` when it is to be shown as its text.
///
/// Any sender chooses the body, and it arrives with the automatic prefetch:
/// the parse is that of all untrusted HTML ([parseBoundedHtml]), which never
/// lets the parser reopen formatting elements, refuses a source that could
/// build too many nodes before parsing it, and a tree too deep or too large
/// after. How long the parse takes still does not follow from the size of
/// the source; large bodies are parsed in a background isolate with a time
/// limit (`parseMailHtmlInBackground`).
dom.Document? parseMailHtml(String html) => parseBoundedHtml(html);
