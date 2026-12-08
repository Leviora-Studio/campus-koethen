// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:html/dom.dart' as dom;

export '../domain/mail_text_history.dart';

/// A message body divided into what the sender wrote and the quoted history
/// below it (earlier messages of a reply or forward). [history] is empty
/// when no history was found — or when nothing would be left above it, so a
/// bare forward is never collapsed into a single button.
typedef MailHtmlSplit = ({List<dom.Node> main, List<dom.Node> history});

/// The markers mail clients put where the quoted history begins, in the
/// order they are tried. The first one found in document order wins.
const List<String> _historySelectors = <String>[
  // Outlook on the web, Outlook for iOS/Android, new Outlook.
  'div#appendonsend',
  'div#divRplyFwdMsg',
  'div#mail-editor-reference-message-container',
  'div#OLK_SRC_BODY_SECTION',
  'div.OutlookMessageHeader',
  'hr#stopSpelling',
  // Gmail.
  'div.gmail_quote_container',
  'div.gmail_quote',
  // Thunderbird ("Am … schrieb …:" line before the quote).
  'div.moz-cite-prefix',
  // Apple Mail, Thunderbird and most others.
  'blockquote[type="cite"]',
];

/// Splits [body] at the beginning of the quoted history.
MailHtmlSplit splitHtmlHistory(dom.Element body) {
  final dom.Element? marker = _historyMarker(body);
  if (marker == null) {
    return (main: body.nodes.toList(), history: const <dom.Node>[]);
  }
  final List<int> path = _pathFrom(body, marker);
  final dom.Element main = body.clone(true);
  _removeFrom(main, path, inclusive: true, following: true);
  if (!_hasContent(main)) {
    return (main: body.nodes.toList(), history: const <dom.Node>[]);
  }
  final dom.Element history = body.clone(true);
  _removeFrom(history, path, inclusive: false, following: false);
  return (main: main.nodes.toList(), history: history.nodes.toList());
}

dom.Element? _historyMarker(dom.Element body) {
  final Set<dom.Element> candidates = <dom.Element>{
    for (final String selector in _historySelectors)
      ...body.querySelectorAll(selector),
    // Classic Outlook on Windows: the "Von:/From:" block is a div whose top
    // border is the only thing that marks it.
    for (final dom.Element div in body.querySelectorAll('div'))
      if (_isOutlookHeaderBlock(div)) div,
  };
  if (candidates.isEmpty) return null;
  // Earliest in document order; a marker nested inside another one (a quote
  // within the quoted history) never comes first.
  dom.Element? first;
  for (final dom.Element element in body.querySelectorAll('*')) {
    if (candidates.contains(element)) {
      first = element;
      break;
    }
  }
  return first;
}

bool _isOutlookHeaderBlock(dom.Element div) {
  final String style = (div.attributes['style'] ?? '').toLowerCase().replaceAll(
    ' ',
    '',
  );
  return style.contains('border-top:solid#e1e1e1') ||
      style.contains('border-top:solid#b5c4df');
}

List<int> _pathFrom(dom.Element root, dom.Node node) {
  final List<int> path = <int>[];
  dom.Node current = node;
  while (!identical(current, root)) {
    final dom.Node parent = current.parentNode!;
    path.insert(0, parent.nodes.indexOf(current));
    current = parent;
  }
  return path;
}

/// Walks [path] down from [root] and removes, at every level, the siblings
/// after ([following]) or before the path — and at the last level the target
/// itself when [inclusive].
///
/// One range per level: removing the siblings one by one searches and
/// shifts the list each time, which a body of many siblings turns into
/// minutes.
void _removeFrom(
  dom.Element root,
  List<int> path, {
  required bool inclusive,
  required bool following,
}) {
  dom.Node parent = root;
  for (int depth = 0; depth < path.length; depth++) {
    final int index = path[depth];
    final bool target = inclusive && depth == path.length - 1;
    final dom.Node child = parent.nodes[index];
    final dom.NodeList siblings = parent.nodes;
    if (following) {
      siblings.removeRange(target ? index : index + 1, siblings.length);
    } else {
      siblings.removeRange(0, target ? index + 1 : index);
    }
    parent = child;
  }
}

bool _hasContent(dom.Element element) =>
    element.text.replaceAll(' ', ' ').trim().isNotEmpty ||
    element.querySelector('img') != null;
