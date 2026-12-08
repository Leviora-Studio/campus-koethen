// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:meta/meta.dart';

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

/// The original's body, cleaned for sending: no active content, and each
/// embedded picture either pointing at a part that travels with the reply
/// or left out — never a reference the recipient cannot resolve. Runs in
/// the background isolate for a large original.
_Prepared _prepareDocument(
  dom.Document document,
  Map<String, Uint8List> pictures,
) {
  final dom.Element? body = document.body;
  if (body == null) {
    return (html: '', images: const <OutgoingInlineImage>[]);
  }
  _removeAll(body.querySelectorAll(_inactive));
  final Map<String, OutgoingInlineImage> images =
      <String, OutgoingInlineImage>{};
  final List<dom.Element> unresolved = <dom.Element>[];
  for (final dom.Element img in body.querySelectorAll('img')) {
    final String? src = img.attributes['src'];
    final String? id = mailImageContentId(src);
    if (id == null) continue;
    final Uint8List? bytes = pictures[id];
    final String? type = bytes == null ? null : sniffMailImageType(bytes);
    if (bytes == null || type == null) {
      unresolved.add(img);
      continue;
    }
    img.attributes['src'] = 'cid:$id';
    images[id] = OutgoingInlineImage(
      contentId: id,
      mediaType: type,
      bytes: bytes,
    );
  }
  _removeAll(unresolved);
  return (html: body.innerHtml, images: images.values.toList());
}

/// Removes [nodes] with one rebuild of each parent's children. Removing them
/// one by one searches and shifts the sibling list every time: a body of
/// tens of thousands of `<meta>` took half a minute.
void _removeAll(Iterable<dom.Node> nodes) {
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

/// Elements that would act rather than show; none of them belongs in a quote.
const String _inactive =
    'script, iframe, object, embed, form, input, button, select, textarea, '
    'meta, link, base, style';

const HtmlEscape _escape = HtmlEscape(HtmlEscapeMode.element);

String _textToHtml(String text) =>
    _escape.convert(text).replaceAll('\r\n', '\n').replaceAll('\n', '<br>');
