// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:meta/meta.dart';

import '../domain/mail_html_limits.dart';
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
  /// `blockquote` the way common mail clients mark quoted history.
  String html(String reply) {
    final StringBuffer out = StringBuffer()
      ..write('<!DOCTYPE html><html><head><meta charset="utf-8"></head>')
      ..write('<body>')
      ..write('<div>${_textToHtml(reply.trimRight())}</div>');
    if (forwarded) {
      return (out
            ..write('<br><div>${_textToHtml(attribution)}</div><br>')
            ..write(_prepared().html)
            ..write('</body></html>'))
          .toString();
    }
    out
      ..write('<br><div>${_escape.convert(attribution)}</div>')
      ..write(
        '<blockquote type="cite" style="margin:0 0 0 0.8ex;'
        'border-left:2px solid #cccccc;padding-left:1ex">',
      )
      ..write(_prepared().html)
      ..write('</blockquote></body></html>');
    return out.toString();
  }

  /// The pictures the quoted original shows, to send along as inline parts.
  List<OutgoingInlineImage> get inlineImages => _prepared().images;

  /// The original's body, cleaned for sending: no active content, and each
  /// embedded picture either pointing at a part that travels with the reply
  /// or left out — never a reference the recipient cannot resolve.
  ({String html, List<OutgoingInlineImage> images}) _prepared() {
    final String? source = original.html;
    final dom.Document? document =
        source == null || exceedsMailHtmlNesting(source)
        ? null
        : html_parser.parse(source);
    // Measured before the recursive walks below; a tree too deep or too
    // large to walk is quoted as the original's text.
    if (document == null ||
        domExceedsMailHtmlNesting(
          document,
          maxNodes: mailHtmlNodeBudget(source!),
        )) {
      return (
        html: '<div>${_textToHtml(original.body)}</div>',
        images: const <OutgoingInlineImage>[],
      );
    }
    final dom.Element? body = document.body;
    if (body == null) {
      return (html: '', images: const <OutgoingInlineImage>[]);
    }
    for (final dom.Element element in body.querySelectorAll(_inactive)) {
      element.remove();
    }
    final Map<String, OutgoingInlineImage> images =
        <String, OutgoingInlineImage>{};
    for (final dom.Element img in body.querySelectorAll('img')) {
      final String? src = img.attributes['src'];
      final String? id = mailImageContentId(src);
      if (id == null) continue;
      final Uint8List? bytes = original.inlineImages[id];
      final String? type = bytes == null ? null : sniffMailImageType(bytes);
      if (bytes == null || type == null) {
        img.remove();
        continue;
      }
      img.attributes['src'] = 'cid:$id';
      images[id] = OutgoingInlineImage(
        contentId: id,
        mediaType: type,
        bytes: bytes,
      );
    }
    return (html: body.innerHtml, images: images.values.toList());
  }
}

/// Elements that would act rather than show; none of them belongs in a quote.
const String _inactive =
    'script, iframe, object, embed, form, input, button, select, textarea, '
    'meta, link, base, style';

const HtmlEscape _escape = HtmlEscape(HtmlEscapeMode.element);

String _textToHtml(String text) =>
    _escape.convert(text).replaceAll('\r\n', '\n').replaceAll('\n', '<br>');
