// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'moodle_profile.dart';

Uri? resolveMoodleEmbeddedImageUri(String raw, {Uri? base}) {
  final direct = parseMoodleEmbeddedImageUri(raw);
  if (direct != null || base == null) return direct;
  if (!const MoodleProfile().allows(base) ||
      base.hasQuery ||
      base.hasFragment) {
    return null;
  }
  final parts = base.pathSegments;
  if (parts.length != 7 ||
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
  return parseMoodleEmbeddedImageUri(base.resolveUri(relative).toString());
}

/// Converts a token-free Moodle plugin-file URL to its webservice equivalent.
/// Unknown origins, URL parameters and non-raster file names are rejected.
Uri? parseMoodleEmbeddedImageUri(String raw) {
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
  final parts = uri.pathSegments;
  final start = prefix.startsWith('/webservice/') ? 2 : 1;
  if (parts.length < start + 4 ||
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
      !RegExp(
        r'\.(png|jpe?g|webp|gif)$',
        caseSensitive: false,
      ).hasMatch(parts.last)) {
    return null;
  }
  if (prefix.startsWith('/webservice/')) return uri;
  return uri.replace(path: '/webservice${uri.path}');
}
