// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';

/// A compact header for a draggable modal bottom sheet with its default
/// drag handle disabled.
class SheetHeader extends StatelessWidget {
  const SheetHeader({this.title, super.key});

  final String? title;

  @override
  Widget build(BuildContext context) {
    final String? heading = title;
    return Stack(
      alignment: Alignment.topCenter,
      children: <Widget>[
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            AppSpacing.lg,
            heading == null ? 0 : AppSpacing.md,
            AppSpacing.lg,
            0,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: heading == null
                    ? const SizedBox.shrink()
                    : Semantics(
                        header: true,
                        child: Text(
                          heading,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
              ),
              const CloseButton(),
            ],
          ),
        ),
        Positioned(
          top: heading == null
              ? (AppSizes.minTouchTarget - AppSizes.beam) / 2
              : AppSpacing.sm,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.colors.textSecondary.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: const SizedBox(
                width: AppSpacing.xxl,
                height: AppSizes.beam,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
