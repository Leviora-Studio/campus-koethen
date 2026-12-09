// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/text/truncate.dart';
import 'package:flutter_test/flutter_test.dart';

/// Whether [text] holds half of a character outside the Basic Multilingual
/// Plane, which neither a text field nor a native JSON decoder accepts.
bool hasUnpairedSurrogate(String text) => RegExp(
  r'[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
).hasMatch(text);

void main() {
  test('leaves a text within the limit as it is', () {
    expect(truncateText('Mensa', 5), 'Mensa');
    expect(truncateText('', 0), '');
  });

  test('cuts at the limit', () {
    expect(truncateText('Stundenplan', 7), 'Stunden');
    expect(truncateText('abc', 0), '');
  });

  test('never keeps half of an emoji', () {
    // The emoji occupies code units 3 and 4.
    const String text = 'abc😀def';
    expect(truncateText(text, 4), 'abc');
    expect(truncateText(text, 5), 'abc😀');
    for (int max = 0; max <= text.length; max++) {
      expect(hasUnpairedSurrogate(truncateText(text, max)), isFalse);
    }
  });
}
