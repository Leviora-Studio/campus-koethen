// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Linear-time pre-parse guard for untrusted XML documents.
///
/// Rejects inputs whose element nesting depth exceeds [maxDepth] or whose
/// total element count exceeds [maxElements] before `XmlDocument.parse` builds
/// a DOM tree or recurses deeply on untrusted network payloads.
bool isBoundedXml(String source, {int maxDepth = 32, int maxElements = 50000}) {
  final int length = source.length;
  int depth = 0;
  int elements = 0;
  int i = 0;

  while (i < length) {
    final int lt = source.indexOf('<', i);
    if (lt < 0 || lt + 1 >= length) break;
    final int next = source.codeUnitAt(lt + 1);

    if (next == 0x3F) {
      // Processing instruction `<?...?>`
      final int end = source.indexOf('?>', lt + 2);
      if (end < 0) return true;
      i = end + 2;
      continue;
    }

    if (next == 0x21) {
      // Comment `<!--...-->`, CDATA `<![CDATA[...]]>`, or declaration `<!...>`
      if (source.startsWith('<!--', lt)) {
        final int end = source.indexOf('-->', lt + 4);
        if (end < 0) return true;
        i = end + 3;
      } else if (source.startsWith('<![CDATA[', lt)) {
        final int end = source.indexOf(']]>', lt + 9);
        if (end < 0) return true;
        i = end + 3;
      } else {
        final int end = source.indexOf('>', lt + 2);
        if (end < 0) return true;
        i = end + 1;
      }
      continue;
    }

    final bool closing = next == 0x2F; // '/'
    int j = lt + (closing ? 2 : 1);
    int quote = 0;
    int lastNonWs = 0;
    while (j < length) {
      final int unit = source.codeUnitAt(j);
      if (quote != 0) {
        if (unit == quote) quote = 0;
      } else if (unit == 0x22 || unit == 0x27) {
        quote = unit;
      } else if (unit == 0x3E) {
        break;
      } else if (unit != 0x20 && unit != 0x09 && unit != 0x0A && unit != 0x0D) {
        lastNonWs = unit;
      }
      j++;
    }
    if (j >= length) return true;

    if (closing) {
      if (depth > 0) depth--;
    } else {
      elements++;
      if (elements > maxElements) return false;
      final bool selfClosing = lastNonWs == 0x2F;
      if (!selfClosing) {
        depth++;
        if (depth > maxDepth) return false;
      }
    }
    i = j + 1;
  }
  return true;
}
