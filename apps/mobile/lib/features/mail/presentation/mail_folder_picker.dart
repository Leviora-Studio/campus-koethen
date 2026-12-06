// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/mail_folders.dart';
import '../domain/mail_folder.dart';
import 'mail_error_messages.dart';
import 'mail_folder_labels.dart';

/// Opens the folder picker as a modal sheet and switches the selected mailbox.
Future<void> showMailFolderPicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    // Above the tab bar, so the end of a long folder list is reachable.
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext _) => const _MailFolderPickerSheet(),
  );
}

class _MailFolderPickerSheet extends ConsumerStatefulWidget {
  const _MailFolderPickerSheet();

  @override
  ConsumerState<_MailFolderPickerSheet> createState() =>
      _MailFolderPickerSheetState();
}

class _MailFolderPickerSheetState
    extends ConsumerState<_MailFolderPickerSheet> {
  /// While arranging: the list as the person is ordering it.
  List<MailFolder>? _arranging;

  void _move(int from, int to) {
    final List<MailFolder> list = <MailFolder>[...?_arranging];
    final MailFolder moved = list.removeAt(from);
    list.insert(to, moved);
    setState(() => _arranging = list);
    ref.read(mailFolderOrderProvider.notifier).arrange(list);
  }

  Future<void> _reset() async {
    await ref.read(mailFolderOrderProvider.notifier).reset();
    if (!mounted) return;
    setState(() => _arranging = ref.read(orderedMailFoldersProvider).value);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<MailFolder>> folders = ref.watch(
      orderedMailFoldersProvider,
    );
    final MailFolder selected = ref.watch(selectedMailboxProvider);
    final List<MailFolder>? arranging = _arranging;
    final bool hasOwnOrder =
        ref.watch(mailFolderOrderProvider).value?.isNotEmpty ?? false;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                context.metrics.screenPadding,
                0,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        l10n.mailFoldersTitle,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ),
                  if (folders.hasValue)
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _arranging = arranging == null
                            ? folders.value
                            : null,
                      ),
                      icon: Icon(
                        arranging == null ? AppIcons.reorder : AppIcons.check,
                        size: AppSizes.iconSmall,
                      ),
                      label: Text(
                        arranging == null
                            ? l10n.mailFoldersArrange
                            : l10n.mailFoldersArrangeDone,
                      ),
                    ),
                ],
              ),
            ),
            if (arranging != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  context.metrics.screenPadding,
                  0,
                  context.metrics.screenPadding,
                  AppSpacing.sm,
                ),
                child: Text(
                  l10n.mailFoldersArrangeHint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            Flexible(
              child: arranging != null
                  ? _ArrangeList(folders: arranging, onMove: _move)
                  : folders.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.all(AppSpacing.xl),
                        child: LoadingView(),
                      ),
                      // The provider is not `autoDispose`, so a failed LIST
                      // is kept and every reopen of the sheet watches the
                      // same error. Without a retry here the folder switch
                      // stayed dead until the app was restarted — "just open
                      // it again" never worked.
                      error: (Object error, _) => Padding(
                        padding: EdgeInsets.all(context.metrics.screenPadding),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(mailFailureMessage(l10n, error)),
                            const SizedBox(height: AppSpacing.md),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FilledButton.icon(
                                onPressed: () =>
                                    ref.invalidate(mailFoldersProvider),
                                icon: const Icon(AppIcons.refresh),
                                label: Text(l10n.mailFoldersRetry),
                              ),
                            ),
                          ],
                        ),
                      ),
                      data: (List<MailFolder> selectable) => ListView.builder(
                        shrinkWrap: true,
                        itemCount: selectable.length,
                        itemBuilder: (BuildContext context, int index) {
                          final MailFolder folder = selectable[index];
                          final bool isCurrent = folder.path == selected.path;
                          final String label = folderLabel(l10n, folder);
                          return ListTile(
                            leading: Icon(folderIcon(folder.role)),
                            title: Tooltip(
                              message: label,
                              excludeFromSemantics: true,
                              child: Text(
                                label,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            trailing: isCurrent
                                ? const Icon(AppIcons.check)
                                : null,
                            selected: isCurrent,
                            onTap: () {
                              ref
                                  .read(selectedMailboxProvider.notifier)
                                  .select(folder);
                              Navigator.of(context).pop();
                            },
                          );
                        },
                      ),
                    ),
            ),
            if (arranging != null && hasOwnOrder)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  context.metrics.screenPadding,
                  AppSpacing.xs,
                  context.metrics.screenPadding,
                  AppSpacing.sm,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _reset,
                    icon: const Icon(
                      AppIcons.refresh,
                      size: AppSizes.iconSmall,
                    ),
                    label: Text(l10n.mailFoldersArrangeReset),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The folders with a drag handle each. Screen readers get Flutter's own
/// "move up/down" actions on every row.
class _ArrangeList extends StatelessWidget {
  const _ArrangeList({required this.folders, required this.onMove});

  final List<MailFolder> folders;

  /// [to] is already adjusted for the removed item.
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ReorderableListView.builder(
      shrinkWrap: true,
      buildDefaultDragHandles: false,
      itemCount: folders.length,
      onReorderItem: onMove,
      itemBuilder: (BuildContext context, int index) {
        final MailFolder folder = folders[index];
        final String label = folderLabel(l10n, folder);
        return Material(
          key: ValueKey<String>(folder.path),
          type: MaterialType.transparency,
          child: ListTile(
            leading: Icon(folderIcon(folder.role)),
            title: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: ReorderableDragStartListener(
              index: index,
              child: Semantics(
                label: l10n.mailFolderMoveHandle(label),
                child: const SizedBox.square(
                  dimension: AppSizes.minTouchTarget,
                  child: Icon(AppIcons.grip_vertical),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
