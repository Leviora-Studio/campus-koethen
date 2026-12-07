// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_modules.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/panel.dart';
import '../../../core/widgets/section_header.dart';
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

/// The switch that shows or hides [block], for tests.
Key startBlockSwitchKey(StartBlock block) =>
    ValueKey<String>('start-block-switch-${block.storageValue}');

class _StartCustomizeSheet extends ConsumerWidget {
  const _StartCustomizeSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    final StartLayout layout = ref.watch(startLayoutProvider);
    final StartLayoutController controller = ref.read(
      startLayoutProvider.notifier,
    );
    final bool full = layout.shortcuts.length >= StartLayout.maxShortcuts;
    final List<AppModule> others = <AppModule>[
      for (final AppModule module in AppModule.values)
        if (module != AppModule.start && !layout.shortcuts.contains(module))
          module,
    ];

    Widget heading(String label, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              header: true,
              child: Text(label, style: text.titleSmall),
            ),
          ),
          ?trailing,
        ],
      ),
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        context.metrics.screenPadding,
        0,
        context.metrics.screenPadding,
        AppSpacing.xl,
      ),
      child: SheetBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(l10n.startCustomize, style: text.headlineSmall),
            ),
            const SizedBox(height: AppSpacing.lg),

            // The blocks on the page, in their order: what can move, moves
            // here, and every switch sits on the same edge.
            heading(l10n.startBlocksSection),
            if (layout.blocks.isNotEmpty)
              _RowsPanel(
                children: <Widget>[
                  for (int i = 0; i < layout.blocks.length; i++)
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
                      details: layout.blocks[i] == StartBlock.unreadTodos
                          ? _CountChoice(
                              counts: layout.counts,
                              onChanged: controller.setCountShown,
                            )
                          : null,
                    ),
                ],
              ),

            // Hidden ones wait apart, out of the order.
            if (layout.hiddenBlocks.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.startHiddenBlocks,
                style: text.labelLarge?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              _RowsPanel(
                children: <Widget>[
                  for (final StartBlock block in layout.hiddenBlocks)
                    _BlockRow(
                      block: block,
                      shown: false,
                      onShown: (bool v) => controller.setBlockShown(block, v),
                    ),
                ],
              ),
            ],

            const SizedBox(height: AppSpacing.xl),
            heading(
              l10n.startShortcutsSection,
              trailing: Text(
                l10n.startShortcutsCount(
                  layout.shortcuts.length,
                  StartLayout.maxShortcuts,
                ),
                style: text.labelLarge?.copyWith(color: colors.textSecondary),
              ),
            ),
            Text(
              l10n.startShortcutsLimit(StartLayout.maxShortcuts),
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.md),
            // The chosen ones first, in the order they appear on Start;
            // each is dragged by its handle to another place.
            if (layout.shortcuts.isNotEmpty)
              _ShortcutList(
                shortcuts: layout.shortcuts,
                onMove: controller.moveShortcut,
                onRemove: (AppModule module) =>
                    controller.setShortcut(module, false),
              ),
            if (others.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.lg),
              Text(
                l10n.startShortcutsMore,
                style: text.labelLarge?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.sm),
              _Chips(
                children: <Widget>[
                  for (final AppModule module in others)
                    FilterChip(
                      label: Text(module.title(l10n)),
                      selected: false,
                      onSelected: full
                          ? null
                          : (_) => controller.setShortcut(module, true),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The handle that drags a chosen shortcut to another place, for tests.
Key startShortcutHandleKey(AppModule module) =>
    ValueKey<String>('start-shortcut-handle-${module.storageValue}');

/// The chosen shortcuts in their order: a handle to drag each one, its name
/// and a button that takes it off Start. Screen readers get the list's own
/// move actions.
class _ShortcutList extends StatelessWidget {
  const _ShortcutList({
    required this.shortcuts,
    required this.onMove,
    required this.onRemove,
  });

  final List<AppModule> shortcuts;
  final void Function(AppModule module, int to) onMove;
  final ValueChanged<AppModule> onRemove;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final AppColors colors = context.colors;
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        itemCount: shortcuts.length,
        onReorderItem: (int from, int to) => onMove(shortcuts[from], to),
        proxyDecorator: (Widget child, int _, Animation<double> _) => Material(
          color: theme.colorScheme.surfaceContainerHigh,
          elevation: AppSpacing.xs,
          borderRadius: BorderRadius.circular(AppRadius.card),
          child: child,
        ),
        itemBuilder: (BuildContext context, int i) {
          final AppModule module = shortcuts[i];
          final String title = module.title(l10n);
          return Padding(
            key: ValueKey<AppModule>(module),
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
            child: Row(
              children: <Widget>[
                ReorderableDragStartListener(
                  index: i,
                  child: SizedBox.square(
                    key: startShortcutHandleKey(module),
                    dimension: AppSizes.minTouchTarget,
                    child: Icon(
                      AppIcons.drag_handle,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Icon(module.icon, color: theme.colorScheme.primary),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: Text(title, style: theme.textTheme.bodyLarge)),
                IconButton(
                  tooltip: l10n.startShortcutRemove(title),
                  onPressed: () => onRemove(module),
                  icon: const Icon(AppIcons.remove_circle_outline),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: children,
  );
}

/// Rows of one kind in a card, a hairline between them.
class _RowsPanel extends StatelessWidget {
  const _RowsPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < children.length; i++) ...<Widget>[
          if (i > 0) const HairRule(indent: AppSpacing.lg),
          children[i],
        ],
      ],
    ),
  );
}

/// One block: its name, the arrows while it is shown, and its switch always
/// on the trailing edge. [details] hangs underneath, aligned with the name.
class _BlockRow extends StatelessWidget {
  const _BlockRow({
    required this.block,
    required this.shown,
    required this.onShown,
    this.onUp,
    this.onDown,
    this.details,
  });

  final StartBlock block;
  final bool shown;
  final ValueChanged<bool> onShown;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final Widget? details;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String title = block.title(l10n);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: AppSpacing.lg,
        end: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.bodyLarge,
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
              ],
              Semantics(
                label: title,
                child: Switch(
                  key: startBlockSwitchKey(block),
                  value: shown,
                  onChanged: onShown,
                ),
              ),
            ],
          ),
          if (details case final Widget extra?)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: extra,
            ),
        ],
      ),
    );
  }
}

/// What "Ungelesen & Aufgaben" counts, one chip per area.
class _CountChoice extends StatelessWidget {
  const _CountChoice({required this.counts, required this.onChanged});

  final List<StartCount> counts;
  final void Function(StartCount count, bool shown) onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return _Chips(
      children: <Widget>[
        for (final StartCount count in StartCount.values)
          FilterChip(
            label: Text(count.module.shortTitle(l10n)),
            selected: counts.contains(count),
            onSelected: (bool v) => onChanged(count, v),
          ),
      ],
    );
  }
}
