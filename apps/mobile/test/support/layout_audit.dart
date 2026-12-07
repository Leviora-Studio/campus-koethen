// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/theme/app_dimensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fails when two form fields on screen are squeezed together: closer than
/// [AppSpacing.fieldGap] above one another, or closer than
/// [AppSpacing.fieldGapInline] side by side. A field's box includes its
/// label, helper, error and counter.
void expectFieldsSpaced(WidgetTester tester) {
  final List<Rect> fields = <Rect>[
    for (final Element e in find.byType(InputDecorator).evaluate())
      tester.getRect(find.byElementPredicate((Element x) => x == e)),
  ];
  final List<String> squeezed = <String>[];
  for (int i = 0; i < fields.length; i++) {
    for (int j = i + 1; j < fields.length; j++) {
      final Rect a = fields[i];
      final Rect b = fields[j];
      if (a.overlaps(b)) continue; // nested, as in an autocomplete
      final double across =
          (a.right < b.right ? a.right : b.right) -
          (a.left > b.left ? a.left : b.left);
      final double along =
          (a.bottom < b.bottom ? a.bottom : b.bottom) -
          (a.top > b.top ? a.top : b.top);
      if (across > 0) {
        final double gap = -along;
        if (gap < AppSpacing.fieldGap - 0.5) {
          squeezed.add('fields $i and $j are ${gap.toStringAsFixed(1)} apart');
        }
      } else if (along > 0) {
        final double gap = -across;
        if (gap < AppSpacing.fieldGapInline - 0.5) {
          squeezed.add(
            'fields $i and $j are ${gap.toStringAsFixed(1)} apart in a row',
          );
        }
      }
    }
  }
  expect(squeezed, isEmpty, reason: 'form fields squeezed together');
}
