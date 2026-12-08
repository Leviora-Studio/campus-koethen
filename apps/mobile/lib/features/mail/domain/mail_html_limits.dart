// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:math' as math;

import 'package:html/dom.dart' as dom;

/// How deep a mail's HTML may nest before it is shown as plain text.
///
/// Any sender can choose a body, and it arrives with the automatic prefetch.
/// Parsing HTML into a DOM costs time that grows with the square of its
/// nesting, and walking the DOM recurses once per level, so a few hundred
/// kilobytes of nested `<div>` would freeze the app and then overflow the
/// stack. Real mail stays far below this: an Outlook newsletter nests a few
/// dozen levels.
const int maxMailHtmlNesting = 512;

/// The nodes the parser may add beyond one per character of the source: the
/// `html`, `head` and `body` it always creates, the `tbody` and `tr` of a
/// table written without them.
const int mailHtmlImpliedNodeAllowance = 1024;

// Linear: the lookahead lets a tag name end in one place only, and `[^<>]`
// stops at the next angle bracket, so a start position scans no further than
// the next bracket. Without the lookahead, `<d` followed by a long run of
// letters is tried at every split between the name and the rest — seconds
// for a few ten thousand letters.
final RegExp _tagPattern = RegExp(
  r'<(/?)([A-Za-z][A-Za-z0-9:-]*)(?![A-Za-z0-9:-])[^<>]*>',
);

/// Elements that never contain anything.
const Set<String> _voidElements = <String>{
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'param', 'source', 'track', 'wbr',
};

/// Elements whose end tag HTML allows to be left out: the parser closes them
/// on its own, so an unclosed one is not a level of nesting.
const Set<String> _optionalEndElements = <String>{
  'p', 'li', 'dt', 'dd', 'tr', 'td', 'th', 'thead', 'tbody', 'tfoot', //
  'colgroup', 'option', 'optgroup', 'rb', 'rt', 'rtc', 'rp',
};

/// Whether [html] obviously nests deeper than [limit] levels, judged in one
/// linear pass over its tags without building a DOM.
///
/// A cheap first refusal, not the authority: the parser builds its tree by
/// rules no scan of the tags can follow — it reopens formatting elements,
/// ignores end tags inside comments, quoted attributes and style blocks.
/// Whether a tree is sane is decided on the parsed tree itself
/// ([domExceedsMailHtmlNesting]).
bool exceedsMailHtmlNesting(String html, {int limit = maxMailHtmlNesting}) {
  final List<String> open = <String>[];
  final Map<String, int> openByName = <String, int>{};
  for (final RegExpMatch tag in _tagPattern.allMatches(html)) {
    final String name = tag.group(2)!.toLowerCase();
    if (_voidElements.contains(name) || _optionalEndElements.contains(name)) {
      continue;
    }
    if (tag.group(1)!.isNotEmpty) {
      // The parser ignores an end tag with nothing of its name open; one
      // that matches closes everything opened inside that element as well.
      if ((openByName[name] ?? 0) == 0) continue;
      String closed;
      do {
        closed = open.removeLast();
        openByName[closed] = openByName[closed]! - 1;
      } while (closed != name);
      continue;
    }
    // A slash closes an element only inside SVG or MathML: `<div/>` opens a
    // div like any `<div>`.
    if (tag.group(0)!.endsWith('/>') &&
        ((openByName['svg'] ?? 0) > 0 || (openByName['math'] ?? 0) > 0)) {
      continue;
    }
    open.add(name);
    openByName[name] = (openByName[name] ?? 0) + 1;
    if (open.length > limit) return true;
  }
  return false;
}

/// Whether the parsed tree under [root] nests deeper than [limit] levels or,
/// when [maxNodes] is given, holds more nodes than that.
///
/// The parser can build far more than its source spells out: it reopens the
/// formatting elements a block closed in every block that follows, so a
/// shallow-looking body of a few kilobytes can become a hundred thousand
/// nodes. Ordinary HTML yields at most a node per character of its source
/// and a few the parser adds ([mailHtmlImpliedNodeAllowance]).
///
/// Iterative, so measuring a tree too deep to walk recursively cannot itself
/// overflow the stack; it stops at the first node over either limit.
bool domExceedsMailHtmlNesting(
  dom.Node root, {
  int limit = maxMailHtmlNesting,
  int? maxNodes,
}) {
  final List<(dom.Node, int)> pending = <(dom.Node, int)>[(root, 0)];
  int seen = 0;
  while (pending.isNotEmpty) {
    final (dom.Node node, int depth) = pending.removeLast();
    if (depth > limit) return true;
    if (maxNodes != null && ++seen > maxNodes) return true;
    for (final dom.Node child in node.nodes) {
      pending.add((child, depth + 1));
    }
  }
  return false;
}

/// The most nodes a mail's HTML may have, however long its source: every
/// one becomes part of a widget when the message opens, all at once. A long
/// newsletter has a few thousand.
const int maxMailHtmlNodes = 25000;

/// The node budget of a mail whose HTML source is [html].
int mailHtmlNodeBudget(String html) =>
    math.min(html.length + mailHtmlImpliedNodeAllowance, maxMailHtmlNodes);

/// The most nodes the parser may build for one mail, judged from its source
/// before anything is built: the tree is held in memory whole before it can
/// be measured, and the isolates of the app share one heap.
const int maxMailHtmlParseNodes = 4 * maxMailHtmlNodes;

/// How many nodes the parser can build at most for [html], counted in one
/// pass over its characters — sound once the formatting elements the parser
/// would reopen are out of the way (`parseMailHtml`).
///
/// Every node comes from a tag, a comment or the text between them. A start
/// tag builds its element and at most two the parser implies with it (a
/// `<td>` directly in a table brings a `tbody` and a `tr`); an end tag,
/// comment or doctype at most one; the text before each of them one node.
/// `<` followed by anything else is text and starts nothing. The parser
/// adds `html`, `head` and `body`, and the document holds them.
int mailHtmlMostParsedNodes(String html) {
  int startTags = 0;
  int markup = 0;
  for (int i = 0; i + 1 < html.length; i++) {
    if (html.codeUnitAt(i) != 0x3C) continue; // <
    final int next = html.codeUnitAt(i + 1);
    final int letter = next | 0x20; // ASCII lower case
    if (letter >= 0x61 && letter <= 0x7A) {
      startTags++;
      markup++;
    } else if (next == 0x2F || next == 0x21 || next == 0x3F) {
      markup++; // `/`, `!`, `?`
    }
  }
  return 3 * startTags + 2 * markup + 8;
}
