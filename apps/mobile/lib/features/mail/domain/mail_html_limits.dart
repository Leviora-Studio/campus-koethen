// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:html/dom.dart' as dom;

import '../../../core/text/bounded_html.dart';

// The limits a mail's HTML is held to: any sender chooses the body, and it
// arrives with the automatic prefetch. They are those of all untrusted HTML
// (`core/text/bounded_html.dart`), under the names the mail code uses.

/// How deep a mail's HTML may nest before it is shown as plain text.
const int maxMailHtmlNesting = maxHtmlNesting;

/// The nodes the parser may add beyond one per character of the source.
const int mailHtmlImpliedNodeAllowance = htmlImpliedNodeAllowance;

/// Whether [html] obviously nests deeper than [limit] levels
/// ([htmlTagsNestDeeperThan]).
bool exceedsMailHtmlNesting(String html, {int limit = maxMailHtmlNesting}) =>
    htmlTagsNestDeeperThan(html, limit: limit);

/// Whether the parsed tree under [root] nests deeper than [limit] levels or
/// holds more than [maxNodes] nodes ([domNestsDeeperThan]).
bool domExceedsMailHtmlNesting(
  dom.Node root, {
  int limit = maxMailHtmlNesting,
  int? maxNodes,
}) => domNestsDeeperThan(root, limit: limit, maxNodes: maxNodes);

/// The most nodes a mail's HTML may have, however long its source.
const int maxMailHtmlNodes = maxHtmlNodes;

/// The node budget of a mail whose HTML source is [html].
int mailHtmlNodeBudget(String html) => htmlNodeBudget(html);

/// The most nodes the parser may build for one mail, judged from its source.
const int maxMailHtmlParseNodes = maxHtmlParseNodes;

/// How many nodes the parser can build at most for [html]
/// ([htmlMostParsedNodes]).
int mailHtmlMostParsedNodes(String html) => htmlMostParsedNodes(html);

/// The most cells a mail's table may have to keep its grid; a larger one is
/// laid out row by row. A timetable or price list has a few hundred.
const int maxMailDataTableCells = 1000;
