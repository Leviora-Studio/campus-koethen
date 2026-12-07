// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/theme/app_icons.dart';
import 'package:campus_koethen/core/theme/app_theme.dart';
import 'package:campus_koethen/core/widgets/segment_choice.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

enum _Size { roomy, standard, compact }

void main() {
  testWidgets('a chosen segment keeps its label on one line', (
    WidgetTester tester,
  ) async {
    tester.view
      ..physicalSize = const Size(375 * 3, 812 * 3)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SegmentChoice<_Size>(
            value: _Size.roomy,
            onChanged: (_) {},
            segments: const <(_Size, String)>[
              (_Size.roomy, 'Großzügig'),
              (_Size.standard, 'Standard'),
              (_Size.compact, 'Kompakt'),
            ],
          ),
        ),
      ),
    );

    final RenderParagraph label = tester.renderObject<RenderParagraph>(
      find.text('Großzügig'),
    );
    expect(label.didExceedMaxLines, isFalse);
    final double line = tester.getSize(find.text('Standard')).height;
    expect(tester.getSize(find.text('Großzügig')).height, line);
    // The choice is marked by more than colour.
    expect(find.byIcon(AppIcons.check), findsOneWidget);
  });
}
