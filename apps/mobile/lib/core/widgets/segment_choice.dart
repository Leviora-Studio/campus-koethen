// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import '../theme/app_dimensions.dart';
import '../theme/app_icons.dart';
import '../theme/app_metrics.dart';

/// One of a few short choices side by side across the measure, the chosen
/// one filled and ticked — a density, a view.
///
/// Labels stay on one line: the tick takes room from the chosen segment,
/// and a label that would wrap there shrinks a little instead, so the row
/// keeps its height whichever segment is chosen.
class SegmentChoice<T extends Object> extends StatelessWidget {
  const SegmentChoice({
    required this.value,
    required this.segments,
    required this.onChanged,
    super.key,
  });

  final T value;

  /// Each choice with its visible label, in order.
  final List<(T, String)> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.metrics.screenPadding),
      child: SegmentedButton<T>(
        segments: <ButtonSegment<T>>[
          for (final (T choice, String label) in segments)
            ButtonSegment<T>(
              value: choice,
              label: Semantics(
                label: label,
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1, softWrap: false),
                ),
              ),
            ),
        ],
        selected: <T>{value},
        showSelectedIcon: true,
        selectedIcon: const Icon(AppIcons.check),
        style: SegmentedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        ),
        onSelectionChanged: (Set<T> s) => onChanged(s.single),
      ),
    );
  }
}
