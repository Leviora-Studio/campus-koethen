// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_modules.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/sheet_body.dart';
import '../../../l10n/l10n.dart';
import '../application/start_layout_controller.dart';
import '../domain/start_layout.dart';
import 'start_screen.dart';

/// Lets the reader choose and order the blocks of Start and its shortcuts.
/// Every change is stored at once; there is nothing to confirm.
Future<void> showStartCustomizeSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (BuildContext _) => const _StartCustomizeSheet(),
    );

class _StartCustomizeSheet extends ConsumerWidget {
  const _StartCustomizeSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final StartLayout layout = ref.watch(startLayoutProvider);
    final StartLayoutController controller = ref.read(
      startLayoutProvider.notifier,
    );
    final bool full = layout.shortcuts.length >= StartLayout.maxShortcuts;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        context.metrics.screenPadding,
        0,
        context.metrics.screenPadding,
        AppSpacing.xl,
      ),
      child: SheetBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(l10n.startCustomize, style: text.headlineSmall),
            ),
            const SizedBox(height: AppSpacing.lg),
            Semantics(
              header: true,
              child: Text(l10n.startBlocksSection, style: text.titleMedium),
            ),
            for (int i = 0; i < layout.blocks.length; i++) ...<Widget>[
              _BlockRow(
                block: layout.blocks[i],
                shown: true,
                onShown: (bool v) =>
                    controller.setBlockShown(layout.blocks[i], v),
                onUp: i == 0
                    ? null
                    : () => controller.moveBlock(layout.blocks[i], -1),
                onDown: i == layout.blocks.length - 1
                    ? null
                    : () => controller.moveBlock(layout.blocks[i], 1),
              ),
              // What the block counts, right under it.
              if (layout.blocks[i] == StartBlock.unreadTodos)
                for (final StartCount count in StartCount.values)
                  CheckboxListTile(
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: AppSpacing.lg,
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    secondary: Icon(count.module.icon),
                    title: Text(count.module.title(l10n)),
                    value: layout.counts.contains(count),
                    onChanged: (bool? v) =>
                        controller.setCountShown(count, v ?? false),
                  ),
            ],
            for (final StartBlock block in layout.hiddenBlocks)
              _BlockRow(
                block: block,
                shown: false,
                onShown: (bool v) => controller.setBlockShown(block, v),
              ),
            const SizedBox(height: AppSpacing.lg),
            Semantics(
              header: true,
              child: Text(l10n.startShortcutsSection, style: text.titleMedium),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              l10n.startShortcutsLimit(StartLayout.maxShortcuts),
              style: text.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: <Widget>[
                for (final AppModule module in AppModule.values)
                  if (module != AppModule.start)
                    FilterChip(
                      avatar: layout.shortcuts.contains(module)
                          ? null
                          : Icon(module.icon, size: AppSizes.iconSmall),
                      label: Text(module.title(l10n)),
                      selected: layout.shortcuts.contains(module),
                      onSelected: layout.shortcuts.contains(module) || !full
                          ? (bool v) => controller.setShortcut(module, v)
                          : null,
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BlockRow extends StatelessWidget {
  const _BlockRow({
    required this.block,
    required this.shown,
    required this.onShown,
    this.onUp,
    this.onDown,
  });

  final StartBlock block;
  final bool shown;
  final ValueChanged<bool> onShown;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String title = block.title(l10n);
    return Row(
      children: <Widget>[
        Expanded(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            value: shown,
            onChanged: onShown,
          ),
        ),
        if (shown) ...<Widget>[
          IconButton(
            tooltip: l10n.startMoveUp(title),
            onPressed: onUp,
            icon: const Icon(AppIcons.keyboard_arrow_up),
          ),
          IconButton(
            tooltip: l10n.startMoveDown(title),
            onPressed: onDown,
            icon: const Icon(AppIcons.keyboard_arrow_down),
          ),
        ] else
          const SizedBox(width: 2 * AppSizes.minTouchTarget),
      ],
    );
  }
}
