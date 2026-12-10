// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/network/uri_segments.dart';
import '../../../core/text/bounded_xml.dart';
import 'moodle_profile.dart';

import 'package:xml/xml.dart';

final _xmlDeclaration = RegExp(
  r'^﻿?\s*<\?xml version="1\.[01]"(?: encoding="[A-Za-z0-9._-]{1,40}")?(?: standalone="(?:yes|no)")?\s*\?>',
);

/// Restricts SVG to passive geometry. It cannot reference files, CSS, fonts,
/// scripts, external resources or entity declarations, nor dash a stroke.
bool isSafeMoodleSvg(String source) {
  if (source.length > 512 * 1024) return false;
  // Only a plain leading XML declaration is inert; every other processing
  // instruction (stylesheets) and any declaration (DOCTYPE, entities, CDATA,
  // comments) stays refused.
  final body = source.replaceFirst(_xmlDeclaration, '');
  if (body.contains('<!') || body.contains('<?')) return false;
  if (!isBoundedXml(body, maxDepth: 32, maxElements: 5000)) return false;
  try {
    final document = XmlDocument.parse(body);
    final root = document.rootElement;
    if (root.name.local != 'svg' ||
        (root.name.namespaceUri != null &&
            root.name.namespaceUri != 'http://www.w3.org/2000/svg')) {
      return false;
    }
    const elements = {
      'svg',
      'g',
      'path',
      'rect',
      'circle',
      'ellipse',
      'line',
      'polyline',
      'polygon',
      'title',
      'desc',
    };
    const attributes = {
      'xmlns',
      'viewBox',
      'width',
      'height',
      'x',
      'y',
      'x1',
      'x2',
      'y1',
      'y2',
      'cx',
      'cy',
      'r',
      'rx',
      'ry',
      'd',
      'points',
      'fill',
      'fill-opacity',
      'fill-rule',
      'stroke',
      'stroke-width',
      'stroke-opacity',
      'stroke-linecap',
      'stroke-linejoin',
      'stroke-miterlimit',
      // No `stroke-dasharray` or `stroke-dashoffset`: the renderer cuts a
      // dashed stroke into its dashes itself, with no limit — a dash of a
      // thousandth along a scaled-up path is millions of pieces, and a
      // negative or zero one never ends.
      'opacity',
      'transform',
    };
    final pending = <(XmlElement, int)>[(root, 0)];
    var count = 0;
    while (pending.isNotEmpty) {
      final (element, depth) = pending.removeLast();
      if (++count > 5000 ||
          depth > 32 ||
          !elements.contains(element.name.local) ||
          element.name.prefix != null) {
        return false;
      }
      for (final attr in element.attributes) {
        if (attr.name.prefix != null ||
            !attributes.contains(attr.name.local) ||
            attr.value.length > 100000 ||
            RegExp(
              r'url\s*\(|javascript:|data:',
              caseSensitive: false,
            ).hasMatch(attr.value)) {
          return false;
        }
        if (attr.name.local == 'xmlns' &&
            attr.value != 'http://www.w3.org/2000/svg') {
          return false;
        }
      }
      for (final child in element.childElements) {
        pending.add((child, depth + 1));
      }
    }
    return true;
  } catch (_) {
    return false;
  }
}

Uri? resolveMoodleEmbeddedImageUri(String raw, {Uri? base}) =>
    _resolveEmbeddedUri(raw, base, _imageExtensions);
Uri? resolveMoodleEmbeddedAudioUri(String raw, {Uri? base}) =>
    _resolveEmbeddedUri(raw, base, _audioExtensions);
final _imageExtensions = RegExp(
  r'\.(png|jpe?g|webp|gif|bmp|svg)$',
  caseSensitive: false,
);
final _audioExtensions = RegExp(
  r'\.(mp3|m4a|aac|wav|ogg|opus)$',
  caseSensitive: false,
);

Uri? _resolveEmbeddedUri(String raw, Uri? base, RegExp extensions) {
  final direct = _parseEmbeddedUri(raw, extensions);
  if (direct != null || base == null) return direct;
  if (!const MoodleProfile().allows(base) ||
      base.hasQuery ||
      base.hasFragment) {
    return null;
  }
  final parts = decodedPathSegments(base);
  if (parts == null ||
      parts.length != 7 ||
      parts[0] != 'webservice' ||
      parts[1] != 'pluginfile.php' ||
      !RegExp(r'^[1-9][0-9]*$').hasMatch(parts[2]) ||
      parts[3] != 'mod_book' ||
      parts[4] != 'chapter' ||
      !RegExp(r'^[1-9][0-9]*$').hasMatch(parts[5]) ||
      parts[6] != 'index.html') {
    return null;
  }
  final value = raw.trim();
  final relative = Uri.tryParse(value);
  if (value.isEmpty ||
      value.startsWith('/') ||
      relative == null ||
      relative.hasScheme ||
      relative.hasQuery ||
      relative.hasFragment ||
      value.contains(RegExp(r'[\x00-\x20\x7f\\]')) ||
      RegExp(r'%(?:2e|2f|5c|25)', caseSensitive: false).hasMatch(value) ||
      RegExp(r'(?:^|/)\.{1,2}(?:/|$)').hasMatch(value)) {
    return null;
  }
  return _parseEmbeddedUri(base.resolveUri(relative).toString(), extensions);
}

/// Converts a token-free Moodle plugin-file URL to its webservice equivalent.
/// Unknown origins, URL parameters and unsupported file names are rejected.
Uri? parseMoodleEmbeddedImageUri(String raw) =>
    _parseEmbeddedUri(raw, _imageExtensions);

Uri? _parseEmbeddedUri(String raw, RegExp extensions) {
  final value = raw.trim();
  if (value.isEmpty ||
      value.length > 2048 ||
      value.contains(RegExp(r'[\x00-\x20\x7f\\]')) ||
      RegExp(r'%(?:2e|2f|5c|25)', caseSensitive: false).hasMatch(value) ||
      RegExp(r'(?:^|/)\.{1,2}(?:/|$)').hasMatch(value)) {
    return null;
  }
  final parsed = Uri.tryParse(value);
  if (parsed == null || parsed.hasQuery || parsed.hasFragment) return null;
  final Uri uri;
  if (!parsed.hasScheme) {
    if (!value.startsWith('/') || value.startsWith('//')) return null;
    uri = Uri.parse(const MoodleProfile().baseUrl).resolveUri(parsed);
  } else {
    uri = parsed;
  }
  if (!const MoodleProfile().allows(uri)) return null;
  final prefix = uri.path.startsWith('/webservice/pluginfile.php/')
      ? '/webservice/pluginfile.php/'
      : uri.path.startsWith('/pluginfile.php/')
      ? '/pluginfile.php/'
      : null;
  if (prefix == null) return null;
  // Null for escapes that are not UTF-8: no Moodle file, not an exception
  // in the page that embeds it.
  final parts = decodedPathSegments(uri);
  final start = prefix.startsWith('/webservice/') ? 2 : 1;
  if (parts == null ||
      parts.length < start + 4 ||
      !RegExp(r'^[1-9][0-9]*$').hasMatch(parts[start]) ||
      parts
          .skip(start)
          .any(
            (part) =>
                part.isEmpty ||
                part == '.' ||
                part == '..' ||
                part.contains(RegExp(r'[/\\\x00-\x1f\x7f]')),
          ) ||
      !extensions.hasMatch(parts.last)) {
    return null;
  }
  if (prefix.startsWith('/webservice/')) return uri;
  return uri.replace(path: '/webservice${uri.path}');
}
