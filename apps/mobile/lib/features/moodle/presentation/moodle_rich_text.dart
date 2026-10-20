// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

/// Renders a deliberately small text-only subset of untrusted Moodle HTML.
/// It never executes markup or loads images, frames, styles or other resources.
class MoodleRichText extends StatelessWidget {
  const MoodleRichText({
    required this.htmlSource,
    required this.fallback,
    super.key,
  });

  final String? htmlSource;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final String? source = htmlSource;
    if (source == null || source.isEmpty) return Text(fallback);
    final dom.DocumentFragment fragment = html.parseFragment(source);
    final List<InlineSpan> spans = <InlineSpan>[];
    void visit(dom.Node node, TextStyle style) {
      if (node is dom.Text) {
        spans.add(
          TextSpan(
            text: node.text.replaceAll(RegExp(r'[\t\r\n ]+'), ' '),
            style: style,
          ),
        );
        return;
      }
      if (node is! dom.Element) return;
      final String tag = node.localName ?? '';
      if (const <String>{
        'script',
        'style',
        'iframe',
        'object',
        'embed',
        'svg',
        'math',
        'video',
        'audio',
        'form',
        'template',
      }.contains(tag)) {
        return;
      }
      if (tag == 'br') {
        spans.add(const TextSpan(text: '\n'));
        return;
      }
      final bool block = const <String>{
        'p',
        'div',
        'li',
        'tr',
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
        'blockquote',
        'pre',
      }.contains(tag);
      if (block && spans.isNotEmpty) spans.add(const TextSpan(text: '\n'));
      if (tag == 'li') spans.add(const TextSpan(text: '• '));
      TextStyle next = style;
      if (tag == 'strong' ||
          tag == 'b' ||
          tag.startsWith('h') &&
              tag.length == 2 &&
              int.tryParse(tag[1]) != null) {
        next = next.copyWith(fontWeight: FontWeight.bold);
      }
      if (tag == 'em' || tag == 'i') {
        next = next.copyWith(fontStyle: FontStyle.italic);
      }
      for (final dom.Node child in node.nodes) {
        visit(child, next);
      }
    }

    for (final dom.Node node in fragment.nodes) {
      visit(node, const TextStyle());
    }
    return Text.rich(TextSpan(children: spans));
  }
}
