// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/section_header.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../domain/chat_list.dart';
import '../domain/community_folders.dart';
import '../domain/talk_room.dart';
import '../domain/talk_tags.dart';
import 'community_messages.dart';
import 'community_widgets.dart';

/// Sections ("Abschnitte") of the chat list are Talk's conversation tags
/// (`docs/community-groups.md` § 7.2); a chat can be in several.

/// The heading of [section]: its own name or the label of a built-in one.
String sectionName(AppLocalizations l10n, ChatSectionView section) =>
    section.name ?? _builtInLabel(l10n, section.kind);

/// [folder]'s name, or the label of a built-in section.
String folderLabel(AppLocalizations l10n, ChatFolder folder) =>
    folder.isCustom ? folder.name : _builtInLabel(l10n, folder.kind);

String _builtInLabel(AppLocalizations l10n, TalkTagKind? kind) =>
    kind == TalkTagKind.favorites
    ? l10n.chatsSectionFavorites
    : l10n.chatsSectionOther;

/// Asks for a new name of section [id] and renames it in Talk.
Future<void> renameSection(
  BuildContext context,
  WidgetRef ref,
  String id,
  String name,
) async {
  final String? renamed = await askSectionName(
    context,
    initial: name,
    creating: false,
  );
  if (renamed == null || !context.mounted) return;
  await _guard(
    context,
    () => ref.read(chatFoldersControllerProvider.notifier).rename(id, renamed),
  );
}

/// Asks before deleting section [id]; its chats stay.
Future<void> deleteSection(
  BuildContext context,
  WidgetRef ref,
  String id,
  String name,
) async {
  final AppLocalizations l10n = context.l10n;
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(l10n.chatsSectionDeleteTitle(name)),
      content: Text(l10n.chatsSectionDeleteBody),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.communityCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.communityDelete),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await _guard(
    context,
    () => ref.read(chatFoldersControllerProvider.notifier).delete(id),
  );
}

/// Runs [change] and reports a failure — a duplicate name, too many
/// sections, Talk unreachable — as a snackbar on [context].
Future<bool> guardSectionChange(
  BuildContext context,
  Future<void> Function() change,
) => _guard(context, change);

Future<bool> _guard(
  BuildContext context,
  Future<void> Function() change,
) async {
  final AppLocalizations l10n = context.l10n;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  try {
    await change();
    return true;
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text(communityFailureMessage(l10n, error))),
    );
    return false;
  }
}

/// Asks for a section name. `null` when cancelled.
Future<String?> askSectionName(
  BuildContext context, {
  String initial = '',
  bool creating = true,
}) => showDialog<String>(
  context: context,
  builder: (BuildContext _) =>
      _SectionNameDialog(initial: initial, creating: creating),
);

/// Asks for a name and creates the section; returns its id. Only the
/// picker of a chat calls it, which then adds the chat: Talk makes a
/// section by tagging a chat.
Future<String?> _createSection(BuildContext context, WidgetRef ref) async {
  final String? name = await askSectionName(context);
  if (name == null || !context.mounted) return null;
  String? id;
  await _guard(context, () async {
    id = await ref.read(chatFoldersControllerProvider.notifier).create(name);
  });
  return id;
}

/// "Zu Abschnitt hinzufügen": every section with a tick box, and a new one.
Future<void> showSectionPicker(BuildContext context, TalkRoom room) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) => _SectionPicker(room: room),
    );

/// The options of a section heading, opened by a long press.
Future<void> showSectionMenu(BuildContext context, ChatSectionView section) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) =>
          _SectionMenu(section: section, outer: context),
    );

/// Owns its text controller, so the controller lives exactly as long as the
/// field. Disposing it when the dialog's future completes is too early: the
/// route still animates out with the field mounted, which asserted.
class _SectionNameDialog extends StatefulWidget {
  const _SectionNameDialog({required this.initial, required this.creating});

  final String initial;
  final bool creating;

  @override
  State<_SectionNameDialog> createState() => _SectionNameDialogState();
}

class _SectionNameDialogState extends State<_SectionNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return AlertDialog(
      title: Text(
        widget.creating ? l10n.chatsNewSection : l10n.chatsSectionRename,
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: l10n.chatsSectionName),
        onSubmitted: (String v) => Navigator.of(context).pop(v),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.communityCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.communitySave),
        ),
      ],
    );
  }
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final String? sub = subtitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(header: true, child: Text(title, style: text.titleLarge)),
          if (sub != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(
              sub,
              style: text.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionPicker extends ConsumerWidget {
  const _SectionPicker({required this.room});

  final TalkRoom room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final ChatFolders folders =
        ref.watch(chatFoldersProvider).value ?? ChatFolders.empty;
    final ChatFoldersController controller = ref.read(
      chatFoldersControllerProvider.notifier,
    );
    final Set<String> mine = folders.foldersOf(room.token).toSet();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SheetTitle(
              title: l10n.chatsAddToSection,
              subtitle: '${room.displayName}\n${l10n.chatsSectionsTalkNote}',
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final ChatFolder f in folders.custom)
                    CheckboxListTile(
                      // The box carries its own inset; this lines its
                      // edge up with the icons below.
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: AppSpacing.xl - AppSpacing.sm,
                        end: AppSpacing.xl,
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      value: mine.contains(f.id),
                      title: Text(f.name),
                      onChanged: (bool? on) => _guard(
                        context,
                        () => on ?? false
                            ? controller.add(room.token, f.id)
                            : controller.remove(room.token, f.id),
                      ),
                    ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xl,
                    ),
                    leading: const Icon(AppIcons.add),
                    title: Text(l10n.chatsSectionCreate),
                    onTap: () async {
                      final String? id = await _createSection(context, ref);
                      if (id == null || !context.mounted) return;
                      await _guard(
                        context,
                        () => controller.add(room.token, id),
                      );
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.sm,
                AppSpacing.xl,
                AppSpacing.lg,
              ),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.chatsDone),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionMenu extends ConsumerWidget {
  const _SectionMenu({required this.section, required this.outer});

  final ChatSectionView section;
  final BuildContext outer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final ChatFolders folders =
        ref.watch(chatFoldersProvider).value ?? ChatFolders.empty;
    final ChatFoldersController controller = ref.read(
      chatFoldersControllerProvider.notifier,
    );
    // Own sections can be renamed, filled and deleted; Talk's built-in
    // ones ("Favoriten", "Weitere Chats") only moved and folded.
    final String? id = section.isUserSection ? section.id : null;
    final String? movable = section.id == ChatFolders.unfiledId
        ? null
        : section.id;
    final List<String>? up = movable == null
        ? null
        : folders.orderAfterMove(movable, up: true);
    final List<String>? down = movable == null
        ? null
        : folders.orderAfterMove(movable, up: false);
    final String name = sectionName(l10n, section);
    void close() => Navigator.of(context).pop();
    void change(Future<void> Function() action) {
      close();
      _guard(outer, action);
    }

    Widget item(IconData icon, String label, VoidCallback? onTap) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      leading: Icon(icon),
      title: Text(label),
      enabled: onTap != null,
      onTap: onTap,
    );

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SheetTitle(title: name),
            if (id != null) ...<Widget>[
              item(AppIcons.edit_outlined, l10n.chatsSectionRename, () {
                close();
                renameSection(outer, ref, id, name);
              }),
              item(AppIcons.checklist, l10n.chatsSectionChooseChats, () {
                close();
                showModalBottomSheet<void>(
                  context: outer,
                  showDragHandle: true,
                  isScrollControlled: true,
                  builder: (BuildContext _) =>
                      _SectionChats(id: id, name: name),
                );
              }),
            ],
            if (movable != null) ...<Widget>[
              item(
                AppIcons.keyboard_arrow_up,
                l10n.chatsSectionMoveUp,
                up == null
                    ? null
                    : () => change(() => controller.move(movable, up: true)),
              ),
              item(
                AppIcons.keyboard_arrow_down,
                l10n.chatsSectionMoveDown,
                down == null
                    ? null
                    : () => change(() => controller.move(movable, up: false)),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                child: HairRule(),
              ),
            ],
            item(
              AppIcons.unfold_less,
              l10n.chatsSectionsCollapseAll,
              () => change(() => controller.setAllCollapsed(true)),
            ),
            item(
              AppIcons.unfold_more,
              l10n.chatsSectionsExpandAll,
              () => change(() => controller.setAllCollapsed(false)),
            ),
            if (id != null) ...<Widget>[
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                child: HairRule(),
              ),
              item(AppIcons.delete_outline, l10n.chatsSectionDelete, () {
                close();
                deleteSection(outer, ref, id, name);
              }),
            ],
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
  }
}

/// "Chats auswählen": ticks every chat that belongs in the section.
class _SectionChats extends ConsumerStatefulWidget {
  const _SectionChats({required this.id, required this.name});

  final String id;
  final String name;

  @override
  ConsumerState<_SectionChats> createState() => _SectionChatsState();
}

class _SectionChatsState extends ConsumerState<_SectionChats> {
  late final Set<String> _selected = <String>{
    for (final MapEntry<String, Set<String>> e
        in (ref.read(chatFoldersProvider).value ?? ChatFolders.empty)
            .assignments
            .entries)
      if (e.value.contains(widget.id)) e.key,
  };

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<TalkRoom> rooms = filterChats(
      ref.watch(talkRoomsControllerProvider).value?.rooms ?? const <TalkRoom>[],
      kind: ChatKind.all,
      query: '',
      options: const ChatListOptions(
        sort: ChatSort.name,
        favoritesFirst: false,
      ),
      scope: ChatScope.everything,
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SheetTitle(
              title: l10n.chatsSectionChooseChats,
              subtitle: widget.name,
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final TalkRoom room in rooms)
                    CheckboxListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xl,
                      ),
                      value: _selected.contains(room.token),
                      secondary: TalkRoomAvatar(room: room),
                      title: Text(
                        room.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onChanged: (bool? on) => setState(
                        () => on ?? false
                            ? _selected.add(room.token)
                            : _selected.remove(room.token),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.sm,
                AppSpacing.xl,
                AppSpacing.lg,
              ),
              child: FilledButton(
                onPressed: () async {
                  final NavigatorState navigator = Navigator.of(context);
                  await _guard(
                    context,
                    () => ref
                        .read(chatFoldersControllerProvider.notifier)
                        .setChats(widget.id, _selected),
                  );
                  navigator.pop();
                },
                child: Text(l10n.chatsDone),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
