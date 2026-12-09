// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The first [maxLength] UTF-16 code units of [text], never ending on half of
/// a character outside the Basic Multilingual Plane.
///
/// `String.substring` counts code units, and an emoji is two of them. A cut
/// between the two leaves a lone surrogate, which renders as a replacement
/// box and which a native JSON decoder refuses outright.
String truncateText(String text, int maxLength) {
  if (text.length <= maxLength) return text;
  int end = maxLength < 0 ? 0 : maxLength;
  if (end > 0) {
    final int last = text.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--; // a high surrogate
  }
  return text.substring(0, end);
}
