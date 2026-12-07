// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../domain/chat_list.dart';
import '../domain/community_folders.dart';
import '../domain/talk_room.dart';
import 'chat_sections.dart';

/// "Schlagworte verwalten" (§ 7.2): every tag in Talk's order with the
/// number of chats it holds. Tags can be renamed, deleted and put in order
/// here, the unused ones too, which the chat list hides until a chat is
/// added. Talk's two built-in tags only move.
class ChatTagsScreen extends ConsumerWidget {
  const ChatTagsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<ChatFolders> folders = ref.watch(chatFoldersProvider);
    final List<TalkRoom> rooms =
        ref.watch(talkRoomsControllerProvider).value?.rooms ??
        const <TalkRoom>[];
    return ScreenScaffold(
      title: l10n.chatsTagsManage,
      body: switch (folders) {
        AsyncData<ChatFolders>(:final ChatFolders value) => _TagList(
          folders: value,
          counts: chatCountsBySection(rooms, value),
        ),
        AsyncError<ChatFolders>(:final Object error) => ErrorView(
          failure: error,
          onRetry: () => ref.invalidate(chatFoldersControllerProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}

class _TagList extends ConsumerStatefulWidget {
  const _TagList({required this.folders, required this.counts});

  final ChatFolders folders;
  final Map<String, int> counts;

  @override
  ConsumerState<_TagList> createState() => _TagListState();
}

class _TagListState extends ConsumerState<_TagList> {
  /// The order just chosen, shown until Talk confirms it, so a dragged row
  /// does not jump back meanwhile.
  List<String>? _pending;

  /// Every tag Talk listed; a synthetic "other" cannot be ordered.
  List<ChatFolder> get _tags => <ChatFolder>[
    for (final ChatFolder f in widget.folders.folders)
      if (f.id != ChatFolders.unfiledId) f,
  ];

  List<ChatFolder> get _shown {
    final List<String>? pending = _pending;
    final List<ChatFolder> tags = _tags;
    if (pending == null) return tags;
    final Map<String, ChatFolder> byId = <String, ChatFolder>{
      for (final ChatFolder f in tags) f.id: f,
    };
    final List<ChatFolder> ordered = <ChatFolder>[
      for (final String id in pending)
        if (byId[id] case final ChatFolder f) f,
    ];
    return ordered.length == tags.length ? ordered : tags;
  }

  Future<void> _reorder(List<String> order) async {
    setState(() => _pending = order);
    await guardSectionChange(
      context,
      () => ref.read(chatFoldersControllerProvider.notifier).reorder(order),
    );
    if (mounted) setState(() => _pending = null);
  }

  void _move(int from, int to) {
    final List<String> ids = <String>[for (final ChatFolder f in _shown) f.id];
    if (from < 0 || from >= ids.length || to < 0 || to >= ids.length) return;
    ids.insert(to, ids.removeAt(from));
    _reorder(ids);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<ChatFolder> shown = _shown;
    final TextStyle? note = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: context.colors.textSecondary);
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.sm,
          AppSpacing.gutter,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l10n.chatsTagsIntro, style: note),
            if (widget.folders.custom.isEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(l10n.chatsTagsEmpty, style: note),
            ],
          ],
        ),
      ),
      itemCount: shown.length,
      onReorderItem: _move,
      itemBuilder: (BuildContext context, int index) {
        final ChatFolder tag = shown[index];
        return _TagRow(
          key: ValueKey<String>(tag.id),
          tag: tag,
          index: index,
          count: widget.counts[tag.id] ?? 0,
          onMoveUp: index == 0 ? null : () => _move(index, index - 1),
          onMoveDown: index == shown.length - 1
              ? null
              : () => _move(index, index + 1),
        );
      },
    );
  }
}

enum _TagAction { rename, up, down, delete }

class _TagRow extends ConsumerWidget {
  const _TagRow({
    required this.tag,
    required this.index,
    required this.count,
    required this.onMoveUp,
    required this.onMoveDown,
    super.key,
  });

  final ChatFolder tag;
  final int index;
  final int count;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final String name = folderLabel(l10n, tag);
    final String chats = l10n.chatsTagChatCount(count);
    return ListTile(
      contentPadding: const EdgeInsets.only(
        left: AppSpacing.xs,
        right: AppSpacing.xs,
      ),
      leading: ReorderableDragStartListener(
        index: index,
        child: Tooltip(
          message: l10n.chatsTagDrag(name),
          child: const SizedBox.square(
            dimension: AppSizes.minTouchTarget,
            child: Icon(AppIcons.drag_handle),
          ),
        ),
      ),
      title: Text(name),
      subtitle: Text(tag.isCustom ? chats : l10n.chatsTagBuiltIn(chats)),
      trailing: PopupMenuButton<_TagAction>(
        tooltip: l10n.chatsTagOptions(name),
        icon: const Icon(AppIcons.more_horiz),
        onSelected: (_TagAction action) => switch (action) {
          _TagAction.rename => renameSection(context, ref, tag.id, name),
          _TagAction.up => onMoveUp?.call(),
          _TagAction.down => onMoveDown?.call(),
          _TagAction.delete => deleteSection(context, ref, tag.id, name),
        },
        itemBuilder: (BuildContext _) => <PopupMenuEntry<_TagAction>>[
          if (tag.isCustom)
            _item(
              _TagAction.rename,
              AppIcons.edit_outlined,
              l10n.chatsSectionRename,
            ),
          _item(
            _TagAction.up,
            AppIcons.keyboard_arrow_up,
            l10n.chatsSectionMoveUp,
            enabled: onMoveUp != null,
          ),
          _item(
            _TagAction.down,
            AppIcons.keyboard_arrow_down,
            l10n.chatsSectionMoveDown,
            enabled: onMoveDown != null,
          ),
          if (tag.isCustom)
            _item(
              _TagAction.delete,
              AppIcons.delete_outline,
              l10n.chatsSectionDelete,
            ),
        ],
      ),
    );
  }

  static PopupMenuItem<_TagAction> _item(
    _TagAction value,
    IconData icon,
    String label, {
    bool enabled = true,
  }) => PopupMenuItem<_TagAction>(
    value: value,
    enabled: enabled,
    child: ListTile(leading: Icon(icon), title: Text(label)),
  );
}
