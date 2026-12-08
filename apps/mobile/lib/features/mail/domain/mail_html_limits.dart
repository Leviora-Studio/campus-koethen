// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// How deep a mail's HTML may nest before it is shown as plain text.
///
/// Any sender can choose a body, and it arrives with the automatic prefetch.
/// Parsing HTML into a DOM costs time that grows with the square of its
/// nesting, and walking the DOM recurses once per level, so a few hundred
/// kilobytes of nested `<div>` would freeze the app and then overflow the
/// stack. Real mail stays far below this: an Outlook newsletter nests a few
/// dozen levels.
const int maxMailHtmlNesting = 512;

// Linear by construction: `[^<>]` stops at the next angle bracket, so no
// character is scanned from more than one start position.
final RegExp _tagPattern = RegExp(r'<(/?)([A-Za-z][A-Za-z0-9:-]*)[^<>]*>');

/// Elements that never contain anything.
const Set<String> _voidElements = <String>{
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'param', 'source', 'track', 'wbr',
};

/// Elements whose end tag HTML allows to be left out: the parser closes them
/// on its own, so an unclosed one is not a level of nesting.
const Set<String> _optionalEndElements = <String>{
  'p', 'li', 'dt', 'dd', 'tr', 'td', 'th', 'thead', 'tbody', 'tfoot', //
  'colgroup', 'option', 'optgroup', 'rb', 'rt', 'rtc', 'rp',
};

/// Whether [html] nests deeper than [limit] levels, judged in one linear pass
/// over its tags without building a DOM.
///
/// An estimate on the safe side: an unclosed container counts as open for the
/// rest of the body, so sloppy markup can only make it refuse earlier.
bool exceedsMailHtmlNesting(String html, {int limit = maxMailHtmlNesting}) {
  int depth = 0;
  for (final RegExpMatch tag in _tagPattern.allMatches(html)) {
    final String name = tag.group(2)!.toLowerCase();
    if (_voidElements.contains(name) || _optionalEndElements.contains(name)) {
      continue;
    }
    if (tag.group(0)!.endsWith('/>')) continue;
    if (tag.group(1)!.isNotEmpty) {
      if (depth > 0) depth--;
    } else if (++depth > limit) {
      return true;
    }
  }
  return false;
}
