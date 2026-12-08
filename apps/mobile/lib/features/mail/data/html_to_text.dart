// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/text/bounded_html.dart';

// Every pattern here runs over a body any sender chooses, during the
// automatic prefetch — in the background, within a time limit, which a body
// must not be able to exhaust. Each one must therefore be linear: no
// character may be rescanned from a later start position. `[^<>]` stops at
// the next angle bracket for that reason, and trailing whitespace is trimmed
// by hand — `[^>]+` and `[ \t]+$` turned a run of unclosed brackets or spaces
// into seconds per 32 KiB, growing with the square of its length.
final RegExp _scriptStyleOpenPattern = RegExp(
  r'<(script|style)[^<>]*>',
  caseSensitive: false,
);
final RegExp _scriptStyleClosePattern = RegExp(
  r'</(script|style)\s*>',
  caseSensitive: false,
);
final RegExp _brPattern = RegExp(r'<\s*br\s*/?>', caseSensitive: false);
final RegExp _blockClosePattern = RegExp(
  r'</\s*(p|div|tr|li|h[1-6])\s*>',
  caseSensitive: false,
);
final RegExp _allTagsPattern = RegExp(r'<[^<>]+>');
final RegExp _blankLinesPattern = RegExp(r'\n\n\n+');

/// The most characters of a mail's text that are kept: the message view lays
/// out the whole body at once, and any sender chooses its length. A
/// mebibyte is some four hundred pages.
const int maxMailBodyChars = 1024 * 1024;

/// Keeps paragraph breaks while removing transport line endings and excess
/// whitespace from both plain and HTML-derived mail bodies, of which it
/// keeps the first [maxMailBodyChars] characters.
String normalizeMailBody(String text) =>
    _bounded(text)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00a0', ' ')
        .split('\n')
        .map(_trimLineEnd)
        .join('\n')
        .replaceAll(_blankLinesPattern, '\n\n')
        .trim();

/// The first [maxMailBodyChars] code units of [text], never cutting a
/// character outside the Basic Multilingual Plane in half.
String _bounded(String text) {
  if (text.length <= maxMailBodyChars) return text;
  int end = maxMailBodyChars;
  final int last = text.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--; // a high surrogate
  return text.substring(0, end);
}

/// Drops spaces and tabs at the end of [line].
String _trimLineEnd(String line) {
  int end = line.length;
  while (end > 0) {
    final int unit = line.codeUnitAt(end - 1);
    if (unit != 0x20 && unit != 0x09) break;
    end--;
  }
  return end == line.length ? line : line.substring(0, end);
}

/// [html] without its comments, each replaced by nothing — Outlook's
/// conditional ones (`<!--[if mso]>…<![endif]-->`) included, with every tag
/// inside them. As in a browser, `<!-->` and `<!--->` are empty comments and
/// an unclosed one hides the rest. A pointer only ever moves forward.
String _dropComments(String html) {
  int open = html.indexOf('<!--');
  if (open < 0) return html;
  final StringBuffer out = StringBuffer();
  int cursor = 0;
  while (open >= 0) {
    out.write(html.substring(cursor, open));
    final int body = open + 4;
    if (html.startsWith('>', body)) {
      cursor = body + 1;
    } else if (html.startsWith('->', body)) {
      cursor = body + 2;
    } else {
      final int close = html.indexOf('-->', body);
      if (close < 0) return out.toString();
      cursor = close + 3;
    }
    open = html.indexOf('<!--', cursor);
  }
  out.write(html.substring(cursor));
  return out.toString();
}

/// Replaces every closed `<script>` or `<style>` block, content included,
/// with a space. An opener without its closer is left to the tag stripper,
/// as before. One pass over the openers and one per closer kind: a pointer
/// only ever moves forward, so unclosed openers cannot each rescan the rest.
String _dropScriptsAndStyles(String html) {
  final Map<String, List<RegExpMatch>> closers = <String, List<RegExpMatch>>{
    'script': <RegExpMatch>[],
    'style': <RegExpMatch>[],
  };
  for (final RegExpMatch closer in _scriptStyleClosePattern.allMatches(html)) {
    closers[closer.group(1)!.toLowerCase()]!.add(closer);
  }
  if (closers.values.every((List<RegExpMatch> list) => list.isEmpty)) {
    return html;
  }
  final Map<String, int> next = <String, int>{'script': 0, 'style': 0};
  final StringBuffer out = StringBuffer();
  int cursor = 0;
  for (final RegExpMatch opener in _scriptStyleOpenPattern.allMatches(html)) {
    if (opener.start < cursor) continue;
    final String name = opener.group(1)!.toLowerCase();
    final List<RegExpMatch> candidates = closers[name]!;
    int index = next[name]!;
    while (index < candidates.length && candidates[index].start < opener.end) {
      index++;
    }
    next[name] = index;
    if (index == candidates.length) continue;
    out
      ..write(html.substring(cursor, opener.start))
      ..write(' ');
    cursor = candidates[index].end;
  }
  out.write(html.substring(cursor));
  return out.toString();
}

/// Reduces an HTML mail body to safe plain text.
///
/// This is intentionally lossy: the MVP renders TEXT only. No HTML is shown, no
/// WebView is used, and — because the output is plain text — no remote image is
/// ever fetched. Scripts, styles and tags are removed rather than interpreted.
String htmlToPlainText(String? html) {
  if (html == null || html.trim().isEmpty) return '';
  // Drop comments, then script/style blocks, entirely, content included.
  String text = _dropComments(html);
  text = _dropScriptsAndStyles(text);
  // Turn common block/line breaks into newlines before stripping tags.
  text = text.replaceAll(_brPattern, '\n');
  text = text.replaceAll(_blockClosePattern, '\n');
  // Remove all remaining tags.
  text = text.replaceAll(_allTagsPattern, '');
  text = _decodeCharacterReferences(text);
  // Collapse excessive blank lines and trailing whitespace.
  return normalizeMailBody(text);
}

/// Decodes every HTML character reference — named (`&uuml;`), decimal
/// (`&#8364;`) and hexadecimal (`&#x20AC;`) — in a single pass, with the
/// HTML5 parser's own entity table, so `&amp;lt;` yields the literal `&lt;`
/// instead of being decoded twice.
///
/// Every remaining `<` is escaped first: the parser then only ever sees
/// character data, so neither leftover tag-shaped text nor a decoded `&lt;`
/// can turn into markup. The result is plain text either way. A reference
/// past the last character is U+FFFD, as the parser would read it if it
/// did not throw ([withoutOverlongCharacterReferences]). The parser keeps
/// none of the errors it meets ([QuietHtmlParser]).
String _decodeCharacterReferences(String text) {
  if (!text.contains('&')) return text;
  return QuietHtmlParser(
        withoutOverlongCharacterReferences(text).replaceAll('<', '&lt;'),
      ).parseFragment().text ??
      '';
}
