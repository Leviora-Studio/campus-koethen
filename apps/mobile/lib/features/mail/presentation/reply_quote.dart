// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:meta/meta.dart';

import '../../../core/links/safe_link_launcher.dart';
import '../../../core/text/html_in_background.dart';
import '../data/mail_html_parsing.dart';
import '../data/mail_html_vetting.dart';
import '../domain/mail_image_source.dart';
import '../domain/mail_message.dart';
import 'compose_draft.dart' show quotedBody;

/// The message a reply answers, kept apart from what the writer types.
///
/// The compose screen shows the original below the text field the way the
/// message view shows it, pictures included, and only on sending is it put
/// together with the answer: as a formatted quote for every client that
/// reads HTML and as `> ` lines in the plain-text alternative beside it.
@immutable
class ReplyQuote {
  const ReplyQuote({
    required this.attribution,
    required this.original,
    this.forwarded = false,
  });

  /// "Am … schrieb …:", set above the quoted original — for a forward the
  /// header block naming sender, date, subject and recipients.
  final String attribution;
  final MailMessageDetail original;

  /// A forward passes the original on as it is: below its header, not
  /// cited line by line.
  final bool forwarded;

  /// The plain-text alternative: the answer, then the original line by line.
  String plainText(String reply) => forwarded
      ? '${reply.trimRight()}\n\n$attribution\n\n${original.body}'
      : '${reply.trimRight()}${quotedBody(original.body, attribution)}';

  /// The formatted message: the answer as text, then the original in a
  /// `blockquote` the way common mail clients mark quoted history. Parses
  /// the original on the spot; sending uses [formatted].
  @visibleForTesting
  String html(String reply) => _compose(reply, _prepared().html);

  /// The pictures the quoted original shows, to send along as inline parts.
  /// Parses the original on the spot; sending uses [formatted].
  @visibleForTesting
  List<OutgoingInlineImage> get inlineImages => _prepared().images;

  /// The formatted message and its pictures, with the original prepared
  /// once — on the spot only when it is short and cheap to parse
  /// ([parseHtmlInline]), otherwise off the UI isolate, where parsing a body
  /// any sender chose can take seconds.
  Future<ReplyQuoteParts> formatted(String reply) async {
    final _Prepared prepared = await _preparedOffTheUi();
    return (
      html: _compose(reply, prepared.html),
      inlineImages: prepared.images,
    );
  }

  Future<_Prepared> _preparedOffTheUi() async {
    final String? source = original.html;
    if (source == null) return _asText();
    final Map<String, Uint8List> pictures = original.inlineImages;
    if (parseHtmlInline(source) case (tree: final dom.Document? document)) {
      return document == null
          ? _asText()
          : _prepareDocument(document, pictures);
    }
    return await parseMailHtmlInBackground(
          source,
          (dom.Document document) => _prepareDocument(document, pictures),
        ) ??
        _asText();
  }

  String _compose(String reply, String quoted) {
    final StringBuffer out = StringBuffer()
      ..write('<!DOCTYPE html><html><head><meta charset="utf-8"></head>')
      ..write('<body>')
      ..write('<div>${_textToHtml(reply.trimRight())}</div>');
    if (forwarded) {
      return (out
            ..write('<br><div>${_textToHtml(attribution)}</div><br>')
            ..write(quoted)
            ..write('</body></html>'))
          .toString();
    }
    out
      ..write('<br><div>${_escape.convert(attribution)}</div>')
      ..write(
        '<blockquote type="cite" style="margin:0 0 0 0.8ex;'
        'border-left:2px solid #cccccc;padding-left:1ex">',
      )
      ..write(quoted)
      ..write('</blockquote></body></html>');
    return out.toString();
  }

  /// The original's body, cleaned for sending ([_prepareDocument]), parsed on
  /// the spot whatever its size: for [html] and [inlineImages]; sending uses
  /// [formatted]. The tree is measured before the recursive walks there; one
  /// too deep or too large to walk is quoted as the original's text
  /// ([parseMailHtml]).
  _Prepared _prepared() {
    final String? source = original.html;
    final dom.Document? document = source == null
        ? null
        : parseMailHtml(source);
    return document == null
        ? _asText()
        : _prepareDocument(document, original.inlineImages);
  }

  _Prepared _asText() => (
    html: '<div>${_textToHtml(original.body)}</div>',
    images: const <OutgoingInlineImage>[],
  );
}

/// The formatted reply: its HTML and the pictures that travel with it.
typedef ReplyQuoteParts = ({
  String html,
  List<OutgoingInlineImage> inlineImages,
});

typedef _Prepared = ({String html, List<OutgoingInlineImage> images});

/// The original's body, cleaned for sending with a strict element and
/// attribute allowlist: no active content, no event handlers, no styles, no
/// comments, and no remote tracking images — each embedded picture either
/// points at a sniff-verified `cid:` part that travels with the reply or is
/// removed. Runs iteratively in linear time so deep trees cannot overflow the
/// stack.
_Prepared _prepareDocument(
  dom.Document document,
  Map<String, Uint8List> pictures,
) {
  final dom.Element? body = document.body;
  if (body == null) {
    return (html: '', images: const <OutgoingInlineImage>[]);
  }
  final Map<String, OutgoingInlineImage> images =
      <String, OutgoingInlineImage>{};
  final List<dom.Element> stack = <dom.Element>[body];

  while (stack.isNotEmpty) {
    final dom.Element parent = stack.removeLast();
    final List<dom.Node> children = List<dom.Node>.of(parent.nodes);
    final List<dom.Node> kept = <dom.Node>[];
    final List<dom.Element> nextParents = <dom.Element>[];

    for (final dom.Node node in children) {
      if (node.nodeType == dom.Node.TEXT_NODE) {
        kept.add(node);
        continue;
      }
      if (node is! dom.Element) {
        // Drop comments (including conditional MSO comments) and processing nodes.
        continue;
      }
      final String tag = (node.localName ?? '').toLowerCase();
      if (_droppedSubtreeTags.contains(tag)) {
        continue;
      }
      if (!_allowedQuoteTags.contains(tag)) {
        // Unwrap unknown non-active container elements so text stays readable
        // without preserving arbitrary tags or attributes.
        _spliceUnwrapped(node, pictures, images, kept, nextParents);
        continue;
      }
      if (tag == 'img') {
        if (_sanitizeImage(node, pictures, images)) {
          kept.add(node);
        }
        continue;
      }
      _scrubAttributes(node, tag);
      kept.add(node);
      if (node.nodes.isNotEmpty) {
        nextParents.add(node);
      }
    }

    parent.nodes
      ..clear()
      ..addAll(kept);
    for (int i = nextParents.length - 1; i >= 0; i--) {
      stack.add(nextParents[i]);
    }
  }

  return (html: body.innerHtml, images: images.values.toList());
}

bool _sanitizeImage(
  dom.Element node,
  Map<String, Uint8List> pictures,
  Map<String, OutgoingInlineImage> images,
) {
  final String? src = node.attributes['src'];
  final String? id = mailImageContentId(src);
  final Uint8List? bytes = id == null ? null : pictures[id];
  final String? type = bytes == null ? null : sniffMailImageType(bytes);
  if (id == null || bytes == null || type == null) {
    return false;
  }
  final String? alt = node.attributes['alt'];
  node.attributes
    ..clear()
    ..['src'] = 'cid:$id';
  if (alt != null && alt.isNotEmpty) {
    node.attributes['alt'] = alt;
  }
  images[id] = OutgoingInlineImage(
    contentId: id,
    mediaType: type,
    bytes: bytes,
  );
  return true;
}

void _spliceUnwrapped(
  dom.Element root,
  Map<String, Uint8List> pictures,
  Map<String, OutgoingInlineImage> images,
  List<dom.Node> kept,
  List<dom.Element> nextParents,
) {
  final List<dom.Node> work = List<dom.Node>.of(root.nodes.reversed);
  while (work.isNotEmpty) {
    final dom.Node node = work.removeLast();
    if (node.nodeType == dom.Node.TEXT_NODE) {
      kept.add(node);
      continue;
    }
    if (node is! dom.Element) continue;
    final String tag = (node.localName ?? '').toLowerCase();
    if (_droppedSubtreeTags.contains(tag)) continue;
    if (!_allowedQuoteTags.contains(tag)) {
      final List<dom.Node> nested = node.nodes;
      for (int i = nested.length - 1; i >= 0; i--) {
        work.add(nested[i]);
      }
      continue;
    }
    if (tag == 'img') {
      if (_sanitizeImage(node, pictures, images)) {
        kept.add(node);
      }
      continue;
    }
    _scrubAttributes(node, tag);
    kept.add(node);
    if (node.nodes.isNotEmpty) {
      nextParents.add(node);
    }
  }
}

void _scrubAttributes(dom.Element element, String tag) {
  if (element.attributes.isEmpty) return;
  final Map<Object, String> sanitized = <Object, String>{};
  for (final MapEntry<Object, String> entry in element.attributes.entries) {
    final Object rawKey = entry.key;
    if (rawKey is! String) continue;
    final String name = rawKey.toLowerCase();
    final String value = entry.value;
    switch (name) {
      case 'dir':
        final String lower = value.trim().toLowerCase();
        if (lower == 'ltr' || lower == 'rtl' || lower == 'auto') {
          sanitized['dir'] = lower;
        }
      case 'lang':
        final String trimmed = value.trim();
        if (_safeLang.hasMatch(trimmed)) {
          sanitized['lang'] = trimmed;
        }
      case 'title':
        sanitized['title'] = value;
      case 'href':
        if (tag == 'a' && SafeLinkLauncher.isAllowed(value)) {
          sanitized['href'] = value.trim();
        }
      case 'type':
        if (tag == 'blockquote' && value.trim().toLowerCase() == 'cite') {
          sanitized['type'] = 'cite';
        }
      case 'colspan':
      case 'rowspan':
        if (tag == 'td' || tag == 'th') {
          final int? span = int.tryParse(value.trim());
          if (span != null && span >= 1 && span <= 100) {
            sanitized[name] = '$span';
          }
        }
      case 'align':
        if (tag == 'td' || tag == 'th') {
          final String lower = value.trim().toLowerCase();
          if (lower == 'left' ||
              lower == 'right' ||
              lower == 'center' ||
              lower == 'justify') {
            sanitized['align'] = lower;
          }
        }
      case 'start':
        if (tag == 'ol') {
          final int? start = int.tryParse(value.trim());
          if (start != null) {
            sanitized['start'] = '$start';
          }
        }
    }
  }
  element.attributes
    ..clear()
    ..addAll(sanitized);
}

final RegExp _safeLang = RegExp(r'^[A-Za-z0-9-]{1,32}$');

/// Elements whose entire subtree is discarded rather than unwrapped.
const Set<String> _droppedSubtreeTags = <String>{
  'applet',
  'area',
  'audio',
  'base',
  'button',
  'canvas',
  'dialog',
  'embed',
  'form',
  'frame',
  'frameset',
  'head',
  'iframe',
  'input',
  'link',
  'map',
  'math',
  'meta',
  'noembed',
  'noframes',
  'noscript',
  'object',
  'optgroup',
  'option',
  'portal',
  'script',
  'select',
  'slot',
  'source',
  'style',
  'svg',
  'template',
  'textarea',
  'title',
  'track',
  'video',
  'xmp',
};

/// Safe structural and inline formatting elements permitted in outgoing quotes.
const Set<String> _allowedQuoteTags = <String>{
  'a',
  'abbr',
  'b',
  'bdi',
  'bdo',
  'blockquote',
  'br',
  'caption',
  'cite',
  'code',
  'col',
  'colgroup',
  'dd',
  'del',
  'dfn',
  'div',
  'dl',
  'dt',
  'em',
  'figcaption',
  'figure',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'hr',
  'i',
  'img',
  'ins',
  'kbd',
  'li',
  'mark',
  'ol',
  'p',
  'pre',
  'q',
  'rp',
  'rt',
  'ruby',
  's',
  'samp',
  'small',
  'span',
  'strong',
  'sub',
  'sup',
  'table',
  'tbody',
  'td',
  'tfoot',
  'th',
  'thead',
  'time',
  'tr',
  'u',
  'ul',
  'var',
  'wbr',
};

const HtmlEscape _escape = HtmlEscape(HtmlEscapeMode.element);

String _textToHtml(String text) =>
    _escape.convert(text).replaceAll('\r\n', '\n').replaceAll('\n', '<br>');
