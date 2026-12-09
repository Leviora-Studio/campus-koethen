// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:math' as math;

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// HTML from mail senders and Moodle course editors alike is parsed here:
// whoever wrote it chose how the parser spends time, memory and stack.

/// How deep untrusted HTML may nest before it is shown as plain text.
///
/// Parsing HTML into a DOM costs time that grows with the square of its
/// nesting, and walking the DOM recurses once per level, so a few hundred
/// kilobytes of nested `<div>` would freeze the app and then overflow the
/// stack. Real mail stays far below this: an Outlook newsletter nests a few
/// dozen levels.
const int maxHtmlNesting = 512;

/// The nodes the parser may add beyond one per character of the source: the
/// `html`, `head` and `body` it always creates, the `tbody` and `tr` of a
/// table written without them.
const int htmlImpliedNodeAllowance = 1024;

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
  'colgroup', 'option',
};

/// The parts of a ruby annotation: closed on their own only inside a ruby.
const Set<String> _rubyParts = <String>{'rb', 'rt', 'rtc', 'rp'};

/// Whether the parser closes an unclosed [name] on its own where the open
/// elements are [openByName], so that it is no level of nesting. Ruby parts
/// do so only inside a `ruby`, option groups only inside a `select`:
/// anywhere else each of them nests in the one before.
bool _closesOnItsOwn(String name, Map<String, int> openByName) {
  if (_rubyParts.contains(name)) return (openByName['ruby'] ?? 0) > 0;
  if (name == 'optgroup') return (openByName['select'] ?? 0) > 0;
  return _optionalEndElements.contains(name);
}

/// The parts of a table, which the parser ignores outside one.
const Set<String> _partsOfATable = <String>{
  'tr', 'td', 'th', 'thead', 'tbody', 'tfoot', 'colgroup', //
};

/// The elements the parser reads inside a select; it ignores all others.
const Set<String> _partsOfASelect = <String>{'select', 'option', 'optgroup'};

// Where the parser stops looking for an element to close: the elements that
// bound its scopes.
const Set<String> _defaultScope = <String>{
  'applet', 'caption', 'html', 'table', 'td', 'th', 'marquee', 'object', //
  'template', 'svg', 'math',
};
const Set<String> _buttonScope = <String>{..._defaultScope, 'button'};
const Set<String> _listItemScope = <String>{..._defaultScope, 'ol', 'ul'};
const Set<String> _definitionScope = <String>{..._defaultScope, 'dl'};
const Set<String> _rubyScope = <String>{..._defaultScope, 'ruby'};
const Set<String> _tableScope = <String>{'html', 'table', 'template'};

/// Elements whose start tag closes an open paragraph first.
const Set<String> _closesParagraph = <String>{
  'address', 'article', 'aside', 'blockquote', 'center', 'details', //
  'dialog', 'dir', 'div', 'dl', 'fieldset', 'figcaption', 'figure', //
  'footer', 'header', 'hgroup', 'main', 'menu', 'nav', 'ol', 'p', //
  'search', 'section', 'summary', 'ul', 'h1', 'h2', 'h3', 'h4', 'h5', //
  'h6', 'pre', 'listing', 'form', 'plaintext',
};

/// What the parser closes before it opens [name]: the nearest open element
/// named in the first of these that has one in its scope, with everything
/// opened inside it — the cell before a cell, the paragraph before a block.
/// A scope of `null` means the current element only, and those below it as
/// long as they are named too.
List<({Set<String> names, Set<String>? scope})> _closedBefore(String name) =>
    switch (name) {
      'td' || 'th' => const [
        (names: {'td', 'th'}, scope: _tableScope),
      ],
      'tr' => const [
        (names: {'tr'}, scope: _tableScope),
        (names: {'td', 'th'}, scope: _tableScope),
      ],
      'thead' || 'tbody' || 'tfoot' => const [
        (names: {'thead', 'tbody', 'tfoot'}, scope: _tableScope),
        (names: {'tr', 'td', 'th'}, scope: _tableScope),
      ],
      'colgroup' => const [
        (names: {'colgroup'}, scope: _tableScope),
      ],
      'li' => const [
        (names: {'li'}, scope: _listItemScope),
        (names: {'p'}, scope: _buttonScope),
      ],
      'dd' || 'dt' => const [
        (names: {'dd', 'dt'}, scope: _definitionScope),
        (names: {'p'}, scope: _buttonScope),
      ],
      'option' => const [
        (names: {'option'}, scope: null),
      ],
      'optgroup' => const [
        (names: {'option', 'optgroup'}, scope: null),
      ],
      'rb' || 'rtc' => const [
        (names: {'rb', 'rt', 'rtc', 'rp'}, scope: _rubyScope),
      ],
      'rt' || 'rp' => const [
        (names: {'rb', 'rt', 'rp'}, scope: _rubyScope),
      ],
      _ when _closesParagraph.contains(name) => const [
        (names: {'p'}, scope: _buttonScope),
      ],
      _ => const [],
    };

/// How many of the elements [open] holds, from the top, the parser closes
/// before it opens [name] ([_closedBefore]): none when it closes nothing.
int _closedCount(String name, List<String> open) {
  for (final ({Set<String> names, Set<String>? scope}) rule in _closedBefore(
    name,
  )) {
    final Set<String>? scope = rule.scope;
    if (scope == null) {
      int count = 0;
      while (count < open.length &&
          rule.names.contains(open[open.length - 1 - count])) {
        count++;
      }
      if (count > 0) return count;
      continue;
    }
    for (int i = open.length - 1; i >= 0; i--) {
      final String element = open[i];
      if (rule.names.contains(element)) return open.length - i;
      if (scope.contains(element)) break;
    }
  }
  return 0;
}

/// How much searching of its open elements the parser may do for one
/// source, counted as the elements open at each tag ([htmlTagsNestDeeperThan]).
///
/// For many tags the parser searches its stack of open elements — for the
/// element an end tag closes, for a paragraph a block closes before it
/// starts — so its time grows with the number of tags times their depth.
/// Two million is a tenth of a second; an ordinary page of a few thousand
/// tags a few dozen levels deep spends a fraction of it.
const int maxHtmlParseWork = 2000000;

/// Whether [html] obviously nests deeper than [limit] levels, judged in one
/// linear pass over its tags without building a DOM — or, when [maxWork] is
/// given, holds so many tags so deep that parsing it would search the open
/// elements more often than that ([maxHtmlParseWork]).
///
/// A cheap first refusal, not the authority: the parser builds its tree by
/// rules no scan of the tags can follow — it reopens formatting elements,
/// ignores end tags inside comments, quoted attributes and style blocks.
/// Whether a tree is sane is decided on the parsed tree itself
/// ([domNestsDeeperThan]).
bool htmlTagsNestDeeperThan(
  String html, {
  int limit = maxHtmlNesting,
  int? maxWork,
}) {
  // The open elements, and for each whether it is a level of nesting: one
  // whose end tag may be left out is not ([_closesOnItsOwn]), but it is
  // open — what is opened inside it closes with it.
  final List<String> open = <String>[];
  final List<bool> nests = <bool>[];
  final Map<String, int> openByName = <String, int>{};
  int depth = 0;
  int work = 0;
  void close(int count) {
    for (int i = 0; i < count; i++) {
      final String closed = open.removeLast();
      openByName[closed] = openByName[closed]! - 1;
      if (nests.removeLast()) depth--;
    }
  }

  for (final RegExpMatch tag in _tagPattern.allMatches(html)) {
    final String name = tag.group(2)!.toLowerCase();
    work += tag.group(1)!.isNotEmpty && _headings.contains(name)
        ? _headingEndWalks * open.length
        : open.length;
    if (maxWork != null && work > maxWork) return true;
    if (_voidElements.contains(name)) continue;
    // Outside a table the parser ignores the parts of one; inside a select
    // everything but its options.
    if (_partsOfATable.contains(name) && (openByName['table'] ?? 0) == 0) {
      continue;
    }
    if ((openByName['select'] ?? 0) > 0 && !_partsOfASelect.contains(name)) {
      continue;
    }
    if (tag.group(1)!.isNotEmpty) {
      // The parser ignores an end tag with nothing of its name open; one
      // that matches closes everything opened inside that element as well.
      if ((openByName[name] ?? 0) == 0) continue;
      close(open.length - open.lastIndexOf(name));
      continue;
    }
    // A slash closes an element only inside SVG or MathML: `<div/>` opens a
    // div like any `<div>`.
    if (tag.group(0)!.endsWith('/>') &&
        ((openByName['svg'] ?? 0) > 0 || (openByName['math'] ?? 0) > 0)) {
      continue;
    }
    close(_closedCount(name, open));
    final bool level = !_closesOnItsOwn(name, openByName);
    open.add(name);
    nests.add(level);
    openByName[name] = (openByName[name] ?? 0) + 1;
    if (level && ++depth > limit) return true;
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
/// and a few the parser adds ([htmlImpliedNodeAllowance]).
///
/// Iterative, so measuring a tree too deep to walk recursively cannot itself
/// overflow the stack; it stops at the first node over either limit.
bool domNestsDeeperThan(
  dom.Node root, {
  int limit = maxHtmlNesting,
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

/// The most nodes untrusted HTML may have, however long its source: every
/// one becomes part of a widget when it is shown, all at once. A long
/// newsletter has a few thousand.
const int maxHtmlNodes = 25000;

/// The node budget of HTML whose source is [html].
int htmlNodeBudget(String html) =>
    math.min(html.length + htmlImpliedNodeAllowance, maxHtmlNodes);

/// The most nodes the parser may build for one source, judged from it
/// before anything is built: the tree is held in memory whole before it can
/// be measured, and the isolates of the app share one heap.
const int maxHtmlParseNodes = 4 * maxHtmlNodes;

/// How many nodes the parser can build at most for [html], counted in one
/// pass over its characters — sound once the formatting elements the parser
/// would reopen are out of the way ([parseBoundedHtml]).
///
/// Every node comes from a tag, a comment or the text between them. A start
/// tag builds its element and at most two the parser implies with it (a
/// `<td>` directly in a table brings a `tbody` and a `tr`); an end tag,
/// comment or doctype at most one; the text before each of them one node.
/// `<` followed by anything else is text and starts nothing. The parser
/// adds `html`, `head` and `body`, and the document holds them.
int htmlMostParsedNodes(String html) {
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

/// Parses untrusted [html] into a document that holds about as many nodes as
/// its source has tags — or returns `null` when it is to be shown as text.
///
/// Whoever wrote [html] chose it. The parser keeps the formatting elements a
/// block closed (`b`, `i`, `font`, `a` and the like) open in spirit and
/// reopens every one of them in each block that follows: 500 bold openers
/// in a div and 10,000 paragraphs after it are five million elements, built
/// in memory before anything could count them. `isindex` turns into six.
///
/// Here the parser never sees those elements: they are renamed before the
/// parse and named back after it, so each is the one element its tags
/// spell out. A misnested `</b>` then no longer ends the bold early, nor
/// carries it into the next block — that is all that changes. What is left
/// builds at most [htmlMostParsedNodes] nodes, and a source that could
/// build more than [maxHtmlParseNodes] is refused before the parse; one
/// whose tree is too deep or too large is refused after it
/// ([domNestsDeeperThan], [htmlNodeBudget]). [htmlTagsNestDeeperThan]
/// refuses the obvious cases first, for free.
///
/// Neither the renaming nor the walk back recurses, so no tree is too deep
/// for them. The parser itself is charged for its work as it goes
/// ([maxHtmlParseSteps]) and stopped when it is spent: a scan of the tags
/// cannot follow every rule by which it keeps elements open.
dom.Document? parseBoundedHtml(String html) =>
    _parseBounded(html, _parseDocument, maxHtmlParseSteps).tree;

/// [parseBoundedHtml] for a fragment: HTML that is part of a page, such as a
/// Moodle description, parsed without `html`, `head` and `body` around it.
dom.DocumentFragment? parseBoundedHtmlFragment(String html) =>
    _parseBounded(html, _parseFragment, maxHtmlParseSteps).tree;

/// [parseBoundedHtml] within [maxSteps] of parser work: `(tree: …)` with the
/// document, or with `null` when [html] is refused — or `null` itself when
/// the parse needs more than [maxSteps]. Then it may still be parsed, with
/// the full budget, somewhere it cannot hold up what the user sees.
({dom.Document? tree})? parseBoundedHtmlWithin(
  String html, {
  required int maxSteps,
}) {
  final ({dom.Document? tree, bool tooCostly}) outcome = _parseBounded(
    html,
    _parseDocument,
    maxSteps,
  );
  return outcome.tooCostly && maxSteps < maxHtmlParseSteps
      ? null
      : (tree: outcome.tree);
}

/// [parseBoundedHtmlWithin] for a fragment ([parseBoundedHtmlFragment]).
({dom.DocumentFragment? tree})? parseBoundedHtmlFragmentWithin(
  String html, {
  required int maxSteps,
}) {
  final ({dom.DocumentFragment? tree, bool tooCostly}) outcome = _parseBounded(
    html,
    _parseFragment,
    maxSteps,
  );
  return outcome.tooCostly && maxSteps < maxHtmlParseSteps
      ? null
      : (tree: outcome.tree);
}

dom.Document _parseDocument(String source, int maxSteps) =>
    _BoundedParser(source, maxSteps).parse();

dom.DocumentFragment _parseFragment(String source, int maxSteps) {
  // Parsed as the body of a document, which builds the same tree: after an
  // explicit `<body>` the parser keeps a `title` or `style` where it stands,
  // as a fragment parse does. The fragment parse itself moves every node out
  // of its root one at a time and searches the root's list each time —
  // seconds for tens of thousands of nodes; here they move in one go.
  final dom.Element body = _BoundedParser(
    '<body>$source',
    maxSteps,
  ).parse().body!;
  final List<dom.Node> nodes = body.nodes.toList();
  body.nodes.clear();
  return dom.DocumentFragment()..nodes.addAll(nodes);
}

/// Whether [parseBoundedHtml] and [parseBoundedHtmlFragment] refuse [html]
/// before they parse it: in a few linear passes, without building anything.
bool htmlRefusedBeforeParse(String html) =>
    htmlNamesLongerThanAllowed(html) ||
    htmlTagsNestDeeperThan(html, maxWork: maxHtmlParseWork) ||
    htmlMostParsedNodes(html) > maxHtmlParseNodes;

({T? tree, bool tooCostly}) _parseBounded<T extends dom.Node>(
  String html,
  T Function(String source, int maxSteps) parse,
  int maxSteps,
) {
  if (htmlRefusedBeforeParse(html)) return (tree: null, tooCostly: false);
  final T root;
  try {
    root = parse(
      withoutOverlongCharacterReferences(html)
          .replaceAllMapped(_renamed, (Match tag) => '<${tag[1]}$_alias'),
      maxSteps,
    );
  } on _ParseTooCostly {
    return (tree: null, tooCostly: true);
  } on FormatException {
    // Anything else the tokenizer cannot read: shown as text.
    return (tree: null, tooCostly: false);
  } on AssertionError {
    // Only in a debug build: the parser asserts things malformed markup can
    // break (`<table><svg><html>` ends with `html` open in a table).
    return (tree: null, tooCostly: false);
  } catch (_) {
    // Whatever else markup from a server can make the parser do (a range or
    // state error deep in the tree builder): shown as text, like the rest,
    // instead of failing the screen that renders it.
    return (tree: null, tooCostly: false);
  }
  if (domNestsDeeperThan(root, maxNodes: htmlNodeBudget(html))) {
    return (tree: null, tooCostly: false);
  }
  _nameBack(root);
  return (tree: root, tooCostly: false);
}

/// How much work the parser may do for one source, counted as it goes by
/// [_BoundedParser]: the elements open at each token it reads.
///
/// For many tokens the parser searches its stack of open elements — the
/// element an end tag closes, the paragraph a block closes before it starts —
/// so its time grows with its tokens times their depth. Four million is a
/// tenth of a second; a long newsletter of tables nested a dozen deep, every
/// tag on its own line, spends a fraction of it.
const int maxHtmlParseSteps = 4000000;

/// Thrown inside the parse once it has spent [maxHtmlParseSteps].
class _ParseTooCostly implements Exception {
  const _ParseTooCostly();
}

/// The elements that content written straight into a table is moved out of,
/// in front of the table ("foster parenting").
const Set<String> _tableParts = <String>{
  'table', 'tbody', 'tfoot', 'thead', 'tr', //
};

/// The parser, charged for its work as it reads each token: the elements it
/// has open, which it may search — twelve times over for a heading's end
/// tag — and, inside a table, where it moves content out in front of the
/// table, the nodes beside the table, which it searches for the table's
/// place. Inside SVG or MathML it is charged for the names it lowercases on
/// its way down the open elements, and for the encoding of an
/// `annotation-xml`, lowercased for every token inside it. Stops with
/// [_ParseTooCostly] once it has spent its budget: [maxHtmlParseSteps],
/// unless it is given less.
///
/// It keeps no parse errors ([QuietHtmlParser]).
class _BoundedParser extends QuietHtmlParser {
  _BoundedParser(super.input, this._maxSteps);

  final int _maxSteps;
  int _steps = 0;

  // The one method the parser calls for every token it reads, before it
  // processes it; [token] is the package's own token type.
  @override
  bool inForeignContent(dynamic token, int type) {
    final List<dom.Element> open = tree.openElements;
    _steps += open.length + 1;
    if (type == _endTagKind && _headings.contains(token.name)) {
      _steps += (_headingEndWalks - 1) * open.length;
    }
    if (open.isNotEmpty) {
      final dom.Element current = open.last;
      if (_tableParts.contains(current.localName)) {
        for (int i = open.length - 1; i >= 0; i--) {
          if (open[i].localName == 'table') {
            _steps += open[i].parentNode?.nodes.length ?? 0;
            break;
          }
        }
      } else if (current.namespaceUri != _htmlNamespace) {
        _steps += current.attributes['encoding']?.length ?? 0;
        for (int i = open.length - 1; i >= 0; i--) {
          if (open[i].namespaceUri == _htmlNamespace) break;
          _steps += open[i].localName?.length ?? 0;
        }
      }
    }
    if (_steps > _maxSteps) throw const _ParseTooCostly();
    return super.inForeignContent(token, type);
  }
}

/// Removes [nodes] from their parents with one rebuild of each parent's
/// children. Removing them one by one searches and shifts the sibling list
/// every time: thousands of siblings take the square of their number.
void removeHtmlNodes(Iterable<dom.Node> nodes) {
  final Map<dom.Node, Set<dom.Node>> byParent =
      Map<dom.Node, Set<dom.Node>>.identity();
  for (final dom.Node node in nodes) {
    final dom.Node? parent = node.parentNode;
    if (parent != null) {
      (byParent[parent] ??= Set<dom.Node>.identity()).add(node);
    }
  }
  byParent.forEach((dom.Node parent, Set<dom.Node> gone) {
    final List<dom.Node> kept = <dom.Node>[
      for (final dom.Node child in parent.nodes)
        if (!gone.contains(child)) child,
    ];
    parent.nodes
      ..clear()
      ..addAll(kept);
  });
}

/// An HTML parser that keeps no list of the errors in its input: nothing
/// reads them, and any sender can fill a body with them — a single tag can
/// report one for each of a million repeated attributes, every one kept
/// until the parse ends.
class QuietHtmlParser extends html_parser.HtmlParser {
  QuietHtmlParser(super.input);

  @override
  void parseError(
    Object? span,
    String errorcode, [
    Map<String, Object?>? datavars,
  ]) {}
}

const String _htmlNamespace = 'http://www.w3.org/1999/xhtml';

/// The kind of token the parser passes [_BoundedParser.inForeignContent]
/// for an end tag (`TokenKind.endTag` in the package's `src/token.dart`,
/// which is not exported). The tests of heading end tags fail should the
/// package ever number its kinds differently.
const int _endTagKind = 3;

const Set<String> _headings = <String>{'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

/// How often the parser walks its open elements for a heading's end tag:
/// it searches them for each of the six headings, then again for each to
/// close it.
const int _headingEndWalks = 12;

/// The longest name of a tag that untrusted HTML may hold. The longest an
/// HTML, SVG or Office tag has is about twenty-five characters.
///
/// The tokenizer builds a tag's name one character at a time, copying all
/// it has so far each time, so a name costs the square of its length: a
/// tag of 200,000 letters took two seconds.
const int maxHtmlNameLength = 128;

/// The longest doctype untrusted HTML may hold, for the same reason; the
/// longest standard one, with both its identifiers, has about 120
/// characters.
const int maxHtmlDoctypeLength = 1024;

/// Whether a tag name in [html] is longer than [maxHtmlNameLength] or a
/// doctype longer than [maxHtmlDoctypeLength], judged in one pass.
///
/// A name runs as far as the tokenizer reads it: from `<` or `</` and a
/// letter up to whitespace, `/` or `>` — a `<` inside does not end it. Text
/// that only looks like a tag, in a comment or a style block, counts too.
bool htmlNamesLongerThanAllowed(String html) {
  final int length = html.length;
  int i = html.indexOf('<');
  while (i >= 0 && i + 1 < length) {
    int start = i + 1;
    if (html.codeUnitAt(start) == 0x2F) start++; // `/`
    if (start < length && _isAsciiLetter(html.codeUnitAt(start))) {
      int end = start + 1;
      while (end < length && !_endsName(html.codeUnitAt(end))) {
        end++;
        if (end - start > maxHtmlNameLength) return true;
      }
      i = html.indexOf('<', end);
    } else if (_startsDoctype(html, i + 1)) {
      int end = html.indexOf('>', i);
      if (end < 0) end = length;
      if (end - i > maxHtmlDoctypeLength) return true;
      i = html.indexOf('<', end);
    } else {
      i = html.indexOf('<', i + 1);
    }
  }
  return false;
}

bool _isAsciiLetter(int unit) {
  final int letter = unit | 0x20; // ASCII lower case
  return letter >= 0x61 && letter <= 0x7A;
}

/// Whitespace, `/` or `>`: what ends a tag's name.
bool _endsName(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0A ||
    unit == 0x0C ||
    unit == 0x0D ||
    unit == 0x2F ||
    unit == 0x3E;

final RegExp _doctype = RegExp('!doctype', caseSensitive: false);

bool _startsDoctype(String html, int at) => html.startsWith(_doctype, at);

// Leading zeros aside, more digits than any character has: eight decimal or
// seven hexadecimal digits are past U+10FFFF.
final RegExp _overlongReference = RegExp(
  '&#(?:0*[1-9][0-9]{7,}|[xX]0*[1-9a-fA-F][0-9a-fA-F]{6,});?',
);

/// [html] with every numeric character reference past the last character,
/// U+10FFFF, written as the U+FFFD it stands for.
///
/// The parser reads such a reference as U+FFFD, as a browser does — unless
/// its number does not fit in an integer: then it throws instead, and any
/// sender could make a mail, or a course editor a whole Moodle course,
/// impossible to open with a single `&#99999999999999999999;`.
String withoutOverlongCharacterReferences(String html) =>
    html.contains('&#') ? html.replaceAll(_overlongReference, '\uFFFD') : html;

/// Put in front of a renamed element's name; a name that already starts
/// with it gets it twice, so naming back restores every name exactly.
const String _alias = 'campi-';

// The tags the tokenizer reads as one of these names: `<` or `</`, the name
// in any case, then whitespace, `/`, `>` or the end. The lookahead keeps the
// scan linear: it reads a few characters past each `<` and no more.
final RegExp _renamed = RegExp(
  r'<(/?)(?=(?:a|b|big|code|em|font|i|isindex|nobr|s|small|strike|strong|tt|'
  r'u)(?:[\t\n\f\r />]|$)|campi-)',
  caseSensitive: false,
);

// Where the renaming reached text instead of a tag: a style or script block,
// a comment, a quoted attribute value. Only `&lt;campi-` written as an
// entity, and a stray `<` inside a tag that the parser reads as the name of
// an attribute, come out different — nothing a page shows.
final RegExp _renamedInText = RegExp('<(/?)$_alias');

/// Names every renamed element back, and restores the text the renaming
/// touched, in one walk without recursion.
void _nameBack(dom.Node root) {
  final dom.Document factory = dom.Document();
  final List<dom.Node> pending = <dom.Node>[root];
  while (pending.isNotEmpty) {
    final dom.Node node = pending.removeLast();
    if (node is dom.Element) {
      node.attributes.updateAll((Object _, String value) => _unalias(value));
    } else if (node is dom.Text) {
      if (node.data.contains(_alias)) node.data = _unalias(node.data);
    } else if (node is dom.Comment) {
      if (node.data case final String data) node.data = _unalias(data);
    }
    final dom.NodeList children = node.nodes;
    if (children.any(_isRenamed)) {
      // One rebuild of the list: replacing children one by one searches
      // and shifts it every time.
      final List<dom.Node> named = <dom.Node>[
        for (final dom.Node child in children)
          _isRenamed(child) ? _namedBack(factory, child as dom.Element) : child,
      ];
      children
        ..clear()
        ..addAll(named);
    }
    pending.addAll(children);
  }
}

bool _isRenamed(dom.Node node) =>
    node is dom.Element && (node.localName?.startsWith(_alias) ?? false);

/// [renamed] under its own name, with its attributes and children.
dom.Element _namedBack(dom.Document factory, dom.Element renamed) {
  final dom.Element element = factory.createElementNS(
    renamed.namespaceUri,
    renamed.localName!.substring(_alias.length),
  )..attributes = renamed.attributes;
  final List<dom.Node> children = renamed.nodes.toList();
  renamed.nodes.clear();
  element.nodes.addAll(children);
  return element;
}

String _unalias(String text) => text.contains(_alias)
    ? text.replaceAllMapped(_renamedInText, (Match tag) => '<${tag[1]}')
    : text;
