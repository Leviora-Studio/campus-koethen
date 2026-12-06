// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:campus_koethen/core/site/campus_site.dart';
import 'package:campus_koethen/features/campusmap/presentation/campus_overview_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every overview drawing is sized by its own proportions', () {
    // The panel is cut to the drawing so it sits flush under the campus
    // chips. A redrawn SVG with new proportions must update the table too,
    // or the drawing floats in an empty band again.
    final RegExp viewBox = RegExp(r'viewBox="0 0 ([\d.]+) ([\d.]+)"');
    for (final CampusSite campus in CampusSite.values) {
      final String svg = File(
        'assets/maps/campus/${campus.storageValue}.svg',
      ).readAsStringSync();
      final RegExpMatch match = viewBox.firstMatch(svg)!;
      final double width = double.parse(match.group(1)!);
      final double height = double.parse(match.group(2)!);

      expect(
        campusOverviewAspect[campus],
        closeTo(width / height, 0.001),
        reason: campus.storageValue,
      );
    }
  });
}
