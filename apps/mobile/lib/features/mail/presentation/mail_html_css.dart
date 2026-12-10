// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:ui' show Color;

import 'package:html/dom.dart' as dom;

/// The few inline CSS declarations of a mail element the native renderer
/// honours. Everything else in a `style` attribute is ignored: mail HTML is
/// written for desktop clients and their fixed widths, backgrounds and fonts
/// would only fight the app's own theme on a phone.
class MailInlineCss {
  MailInlineCss._(this._declarations);

  /// Parses an element's `style` attribute (and the legacy presentational
  /// attributes `color`, `align` that older mailers still send).
  factory MailInlineCss.of(dom.Element element) {
    final Map<String, String> declarations = <String, String>{};
    for (final String declaration in (element.attributes['style'] ?? '').split(
      ';',
    )) {
      final int colon = declaration.indexOf(':');
      if (colon <= 0) continue;
      final String name = declaration.substring(0, colon).trim().toLowerCase();
      final String value = declaration
          .substring(colon + 1)
          .replaceAll(RegExp(r'!important', caseSensitive: false), '')
          .trim()
          .toLowerCase();
      if (name.isNotEmpty && value.isNotEmpty) declarations[name] = value;
    }
    final String? color = element.attributes['color']?.trim().toLowerCase();
    if (color != null && color.isNotEmpty) {
      declarations.putIfAbsent('color', () => color);
    }
    final String? align = element.attributes['align']?.trim().toLowerCase();
    if (align != null && align.isNotEmpty && element.localName != 'img') {
      declarations.putIfAbsent('text-align', () => align);
    }
    return MailInlineCss._(declarations);
  }

  final Map<String, String> _declarations;

  String? operator [](String name) => _declarations[name];

  /// Whether the element is meant to be invisible. Newsletters hide a
  /// "preheader" (the preview line of desktop inboxes) with a mix of these;
  /// Outlook hides its own markup with `mso-hide`.
  bool get hidden {
    if (this['display'] == 'none') return true;
    if (this['visibility'] == 'hidden') return true;
    if (this['mso-hide'] == 'all') return true;
    if (this['opacity'] case final String o when double.tryParse(o) == 0) {
      return true;
    }
    if (_isZero(this['max-height']) && this['overflow'] == 'hidden') {
      return true;
    }
    final double? size = cssPixels(this['font-size']);
    return size != null && size <= 1;
  }

  bool get bold => switch (this['font-weight']) {
    'bold' || 'bolder' => true,
    final String w => (int.tryParse(w) ?? 0) >= 600,
    null => false,
  };

  bool get italic =>
      this['font-style'] == 'italic' || this['font-style'] == 'oblique';

  bool get underline => this['text-decoration']?.contains('underline') ?? false;

  bool get lineThrough =>
      this['text-decoration']?.contains('line-through') ?? false;

  Color? get color => parseCssColor(this['color']);

  /// `left`, `center`, `right` or `justify`, or null.
  String? get textAlign => switch (this['text-align']) {
    final String a when <String>{'center', 'right', 'justify'}.contains(a) => a,
    'left' || 'start' => 'left',
    _ => null,
  };

  /// The `font-size` as a factor of the mail's 16 px base, limited so a
  /// sender can neither shrink text below legibility nor blow it up into a
  /// poster on a phone screen.
  double? get fontScale {
    final String? value = this['font-size'];
    if (value == null) return null;
    final double? px = cssPixels(value);
    if (px != null) return px.isFinite ? (px / 16).clamp(0.8, 1.6) : null;
    final double? relative = switch (value) {
      'xx-small' || 'x-small' => 0.8,
      'small' || 'smaller' => 0.875,
      'medium' => 1,
      'large' || 'larger' => 1.125,
      'x-large' => 1.375,
      'xx-large' || 'xxx-large' => 1.6,
      final String v when v.endsWith('%') => switch (double.tryParse(
        v.substring(0, v.length - 1),
      )) {
        final double p => p / 100,
        null => null,
      },
      final String v when v.endsWith('em') => double.tryParse(
        v.substring(0, v.length - (v.endsWith('rem') ? 3 : 2)),
      ),
      _ => null,
    };
    if (relative == null || !relative.isFinite) return null;
    return relative.clamp(0.8, 1.6);
  }

  static bool _isZero(String? value) =>
      value != null && (cssPixels(value) ?? 1) == 0;
}

final RegExp _cssLength = RegExp(r'^(-?\d+(?:\.\d+)?)[ \t]*(px|pt)?$');

/// A CSS length in pixels: `12px`, `9pt`, a bare number. Null for relative
/// units, percentages and anything unparseable.
double? cssPixels(String? value) {
  if (value == null) return null;
  // Trimmed first, and longer than any length a mailer writes is not one:
  // with spaces on both sides of an optional unit, the pattern tried every
  // split of a long run of them — minutes for a style attribute of a body
  // any sender chose.
  final String trimmed = value.trim();
  if (trimmed.length > 32) return null;
  final RegExpMatch? match = _cssLength.firstMatch(trimmed.toLowerCase());
  if (match == null) return null;
  final double number = double.parse(match.group(1)!);
  return match.group(2) == 'pt' ? number * 4 / 3 : number;
}

/// The legacy `<font size="1…7">` scale as a factor of the base size.
double? fontTagScale(String? size) => switch (size?.trim()) {
  '1' => 0.8,
  '2' => 0.875,
  '3' => 1,
  '4' => 1.125,
  '5' => 1.375,
  '6' || '7' => 1.6,
  _ => null,
};

/// `#rgb`, `#rrggbb`, `rgb(…)`/`rgba(…)` and the common colour names. Null
/// for anything else, including transparent and fully see-through colours.
Color? parseCssColor(String? value) {
  if (value == null) return null;
  final String v = value.trim().toLowerCase();
  if (v.startsWith('#')) {
    String hex = v.substring(1);
    if (hex.length == 3) hex = hex.split('').map((String c) => '$c$c').join();
    if (hex.length != 6) return null;
    final int? rgb = int.tryParse(hex, radix: 16);
    return rgb == null ? null : Color(0xFF000000 | rgb);
  }
  final RegExpMatch? rgb = RegExp(
    r'^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,\s*([\d.]+)\s*)?\)$',
  ).firstMatch(v);
  if (rgb != null) {
    final double alpha = double.tryParse(rgb.group(4) ?? '1') ?? 1;
    if (alpha <= 0) return null;
    int channel(int group) => int.parse(rgb.group(group)!).clamp(0, 255);
    return Color.fromARGB(255, channel(1), channel(2), channel(3));
  }
  final int? named = _namedColors[v];
  return named == null ? null : Color(named);
}

const Map<String, int> _namedColors = <String, int>{
  'black': 0xFF000000,
  'white': 0xFFFFFFFF,
  'gray': 0xFF808080,
  'grey': 0xFF808080,
  'silver': 0xFFC0C0C0,
  'red': 0xFFFF0000,
  'maroon': 0xFF800000,
  'darkred': 0xFF8B0000,
  'orange': 0xFFFFA500,
  'green': 0xFF008000,
  'darkgreen': 0xFF006400,
  'teal': 0xFF008080,
  'blue': 0xFF0000FF,
  'navy': 0xFF000080,
  'darkblue': 0xFF00008B,
  'purple': 0xFF800080,
};
