// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../domain/mail_html_limits.dart';

/// Parses a mail's [html] into a tree that holds about as many nodes as its
/// source has tags — or returns `null` when it is to be shown as its text.
///
/// Any sender chooses the body. The parser keeps the formatting elements a
/// block closed (`b`, `i`, `font`, `a` and the like) open in spirit and
/// reopens every one of them in each block that follows: 500 bold openers
/// in a div and 10,000 paragraphs after it are five million elements, built
/// in memory before anything could count them. `isindex` turns into six.
///
/// Here the parser never sees those elements: they are renamed before the
/// parse and named back after it, so each is the one element its tags
/// spell out. A misnested `</b>` then no longer ends the bold early, nor
/// carries it into the next block — that is all that changes. What is left
/// builds at most [mailHtmlMostParsedNodes] nodes, and a source that could
/// build more than [maxMailHtmlParseNodes] is refused before the parse; one
/// whose tree is too deep or too large is refused after it
/// ([domExceedsMailHtmlNesting]). [exceedsMailHtmlNesting] refuses the
/// obvious cases first, for free.
///
/// Neither the renaming nor the walk back recurses, so no tree is too deep
/// for them. How long the parse takes still does not follow from the size of
/// the source; large bodies are parsed in a background isolate with a time
/// limit (`parseMailHtmlInBackground`).
dom.Document? parseMailHtml(String html) {
  if (exceedsMailHtmlNesting(html) ||
      mailHtmlMostParsedNodes(html) > maxMailHtmlParseNodes) {
    return null;
  }
  final dom.Document document = html_parser.parse(
    html.replaceAllMapped(_renamed, (Match tag) => '<${tag[1]}$_alias'),
  );
  if (domExceedsMailHtmlNesting(document, maxNodes: mailHtmlNodeBudget(html))) {
    return null;
  }
  _nameBack(document);
  return document;
}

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
// an attribute, come out different — nothing a message shows.
final RegExp _renamedInText = RegExp('<(/?)$_alias');

/// Names every renamed element back, and restores the text the renaming
/// touched, in one walk without recursion.
void _nameBack(dom.Document document) {
  final List<dom.Node> pending = <dom.Node>[document];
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
          _isRenamed(child)
              ? _namedBack(document, child as dom.Element)
              : child,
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
dom.Element _namedBack(dom.Document document, dom.Element renamed) {
  final dom.Element element = document.createElementNS(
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
