// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import '../theme/app_dimensions.dart';
import '../theme/app_metrics.dart';

/// The hairline between the rows of a list whose rows lead with an icon.
///
/// It starts under the text column, past the icon, and ends on the page
/// measure, like the masthead rule above it. A full-bleed line would cut
/// past both and make one list look unlike the others.
class ListRowDivider extends StatelessWidget {
  const ListRowDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final double measure = context.metrics.screenPadding;
    return Divider(
      height: AppSizes.hairline,
      // A ListTile's leading icon plus its default title gap.
      indent: measure + AppSizes.icon + AppSpacing.lg,
      endIndent: measure,
    );
  }
}
