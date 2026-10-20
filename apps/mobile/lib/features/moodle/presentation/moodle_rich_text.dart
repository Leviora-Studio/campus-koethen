// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../../core/links/safe_link_launcher.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../domain/moodle_profile.dart';

/// Renders a deliberately small text-only subset of untrusted Moodle HTML.
/// It never executes markup or loads images, frames, styles or other resources.
class MoodleRichText extends ConsumerWidget {
  const MoodleRichText({
    required this.htmlSource,
    required this.fallback,
    super.key,
  });

  final String? htmlSource;
  final String fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? source = htmlSource;
    if (source == null || source.isEmpty) return Text(fallback);
    final dom.DocumentFragment fragment = html.parseFragment(source);
    final List<InlineSpan> spans = <InlineSpan>[];
    final Set<String> links = <String>{};
    bool blockedLinks = false;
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
      if (tag == 'a' && node.attributes.containsKey('href')) {
        final Uri? target = _safeLink(node.attributes['href']!);
        if (target == null) {
          blockedLinks = true;
        } else {
          links.add(target.toString());
        }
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text.rich(TextSpan(children: spans)),
        if (links.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            context.l10n.moodleContentLinks,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          for (final String link in links)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final l10n = context.l10n;
                  final result = await ref
                      .read(linkLauncherProvider)
                      .open(link);
                  if (messenger.mounted && result != LinkLaunchResult.opened) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.moodleOpenLinkFailed)),
                    );
                  }
                },
                icon: const Icon(AppIcons.open_in_new),
                label: Text(link),
              ),
            ),
        ],
        if (blockedLinks)
          Text(
            context.l10n.moodleContentSomeLinksUnavailable,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// Only absolute HTTPS without query/fragment, plus root-relative Moodle links
/// and Moodle activity links with one positive numeric id. Query strings may
/// contain credentials or one-use tokens, so no arbitrary query is shared.
Uri? _safeLink(String raw) {
  final String value = raw.trim();
  if (value.isEmpty ||
      value.length > 2048 ||
      value.contains(RegExp(r'[\x00-\x20\x7f]'))) {
    return null;
  }
  final Uri? parsed = Uri.tryParse(value);
  if (parsed == null) return null;
  final Uri uri;
  if (!parsed.hasScheme) {
    if (!value.startsWith('/') || value.startsWith('//')) return null;
    uri = Uri.parse(const MoodleProfile().webUrl).resolveUri(parsed);
  } else {
    uri = parsed;
  }
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    return null;
  }
  if (uri.hasQuery) {
    final Map<String, List<String>> parameters;
    try {
      parameters = uri.queryParametersAll;
    } on FormatException {
      return null;
    }
    if (!const MoodleProfile().allows(uri) ||
        parameters.length != 1 ||
        !parameters.containsKey('id') ||
        parameters['id']!.length != 1 ||
        !RegExp(r'^[1-9][0-9]*$').hasMatch(parameters['id']!.single)) {
      return null;
    }
  }
  return uri;
}
