// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The longest run of text shown without a place to break a line.
///
/// The line breaker searches an unbreakable run again for every line it has
/// to cut from it, so laying one out takes time that grows with the square
/// of its length: a mebibyte of letters — a mail body any sender can write —
/// took twenty seconds on the UI isolate. Cut into pieces of this length,
/// the same text lays out in a fraction of a second, and no word, link or
/// number of real text is anywhere near it.
const int maxUnbrokenRun = 1024;

const int _zeroWidthSpace = 0x200B;

/// Adds an invisible break opportunity, a zero-width space, after every
/// [maxUnbrokenRun] code units of text that offer none — for showing text,
/// never for what is opened, sent or stored.
///
/// The run is counted across calls, for text laid out in one paragraph from
/// several pieces; [reset] starts a new paragraph. A break after a zero-width
/// space takes precedence even over a word joiner beside it (Unicode line
/// breaking, rule LB8), and a character outside the Basic Multilingual Plane
/// is never cut in half. Copying such a run copies the zero-width spaces.
class UnbrokenRunBreaker {
  int _run = 0;

  /// [text], with a break opportunity wherever a run reaches
  /// [maxUnbrokenRun]; [text] itself when there is none to add.
  String apply(String text) {
    StringBuffer? out;
    int copied = 0;
    for (int i = 0; i < text.length; i++) {
      final int unit = text.codeUnitAt(i);
      if (_breaks(unit)) {
        _run = 0;
        continue;
      }
      // A high surrogate waits for its low half.
      if (++_run < maxUnbrokenRun || (unit >= 0xD800 && unit <= 0xDBFF)) {
        continue;
      }
      (out ??= StringBuffer())
        ..write(text.substring(copied, i + 1))
        ..writeCharCode(_zeroWidthSpace);
      copied = i + 1;
      _run = 0;
    }
    if (out == null) return text;
    return (out..write(text.substring(copied))).toString();
  }

  /// Starts counting anew, for the next paragraph.
  void reset() => _run = 0;

  /// Whether the line breaker may break a line at [unit]: spaces, tabs and
  /// line ends, and the zero-width space itself.
  static bool _breaks(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0D ||
      unit == _zeroWidthSpace ||
      unit == 0x2028 ||
      unit == 0x2029;
}

/// [text] for showing in one paragraph: [UnbrokenRunBreaker.apply] on its
/// own.
String breakUnbrokenRuns(String text) => UnbrokenRunBreaker().apply(text);
