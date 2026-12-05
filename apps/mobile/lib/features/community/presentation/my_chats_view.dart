// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/marker.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../data/group_picture.dart';
import '../domain/community_folders.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_room.dart';
import 'community_group_form_screen.dart';
import 'community_messages.dart';
import 'community_widgets.dart';

/// § 7.2 "Meine Chats": every conversation one belongs to, grouped by the
/// local folders, with unread counters.
class MyChatsView extends ConsumerStatefulWidget {
  const MyChatsView({super.key});

  @override
  ConsumerState<MyChatsView> createState() => _MyChatsViewState();
}

class _MyChatsViewState extends ConsumerState<MyChatsView> {
  Timer? _refresh;
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    // While the list is open it refreshes regularly (§ 8).
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) ref.invalidate(talkRoomsControllerProvider);
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<TalkRoomsState> rooms = ref.watch(
      talkRoomsControllerProvider,
    );
    final ChatFolders folders =
        ref.watch(chatFoldersControllerProvider).value ?? ChatFolders.empty;
    return rooms.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => const LoadingView(),
      error: (Object error, StackTrace _) => EmptyView(
        icon: AppIcons.error_outline,
        message: communityFailureMessage(l10n, error),
        action: FilledButton.icon(
          onPressed: () => ref.invalidate(talkRoomsControllerProvider),
          icon: const Icon(AppIcons.refresh),
          label: Text(l10n.actionRetry),
        ),
      ),
      data: (TalkRoomsState state) {
        final List<TalkRoom> visible = <TalkRoom>[
          for (final TalkRoom r in state.rooms)
            if (_showArchived || !r.isArchived) r,
        ]..sort(_byActivity);
        final bool anyArchived = state.rooms.any((TalkRoom r) => r.isArchived);
        final Map<String?, List<String>> grouped = folders.group(
          visible.map((TalkRoom r) => r.token),
        );
        final Map<String, TalkRoom> byToken = <String, TalkRoom>{
          for (final TalkRoom r in visible) r.token: r,
        };
        return RefreshIndicator(
          onRefresh: () =>
              ref.read(talkRoomsControllerProvider.notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
            children: <Widget>[
              if (state.fromCache)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: StatusBanner(
                    title: l10n.communityChatsOffline,
                    tone: StatusTone.warning,
                    icon: AppIcons.cloud_off_outlined,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  0,
                ),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  children: <Widget>[
                    TextButton.icon(
                      onPressed: () => _manageFolders(context),
                      icon: const Icon(AppIcons.folder_outlined),
                      label: Text(l10n.communityManageFolders),
                    ),
                    if (anyArchived)
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _showArchived = !_showArchived),
                        icon: const Icon(AppIcons.archive_outlined),
                        label: Text(
                          _showArchived
                              ? l10n.communityHideArchived
                              : l10n.communityShowArchived,
                        ),
                      ),
                  ],
                ),
              ),
              if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Text(
                    l10n.communityChatsEmpty,
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final ChatFolder folder in folders.folders)
                if (grouped[folder.id]?.isNotEmpty ?? false) ...<Widget>[
                  SectionHeader(label: folder.name),
                  for (final String token in grouped[folder.id]!)
                    _RoomTile(room: byToken[token]!),
                ],
              if (grouped[null]?.isNotEmpty ?? false) ...<Widget>[
                if (folders.folders.isNotEmpty)
                  SectionHeader(label: l10n.communityNoFolder),
                for (final String token in grouped[null]!)
                  _RoomTile(room: byToken[token]!),
              ],
            ],
          ),
        );
      },
    );
  }

  static int _byActivity(TalkRoom a, TalkRoom b) {
    if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
    final DateTime? x = a.lastActivity, y = b.lastActivity;
    if (x != null && y != null && x != y) return y.compareTo(x);
    if ((x == null) != (y == null)) return x == null ? 1 : -1;
    return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  }

  Future<void> _manageFolders(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (BuildContext _) => const _FolderManager(),
      );
}

class _RoomTile extends ConsumerWidget {
  const _RoomTile({required this.room});

  final TalkRoom room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final List<String> flags = <String>[
      if (room.isFavorite) l10n.communityFavorite,
      if (room.isArchived) l10n.communityArchived,
      if (room.unreadMention) l10n.communityMentioned,
    ];
    return ListTile(
      minTileHeight: AppSizes.minTouchTarget,
      leading: TalkRoomAvatar(room: room),
      title: Row(
        children: <Widget>[
          if (room.isFavorite) ...<Widget>[
            Icon(AppIcons.star, size: AppSizes.iconSmall, color: colors.accent),
            const SizedBox(width: AppSpacing.xs),
          ],
          Expanded(
            child: Text(
              room.displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: room.unreadMessages > 0
                  ? const TextStyle(fontWeight: FontWeight.w600)
                  : null,
            ),
          ),
        ],
      ),
      subtitle: Text(
        <String>[
          ...flags,
          if (room.lastMessagePreview case final String preview
              when preview.isNotEmpty)
            preview,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (room.unreadMessages > 0)
            MarkerBadge(
              label: room.unreadMessages > 99
                  ? '99+'
                  : '${room.unreadMessages}',
              semanticLabel: l10n.communityUnread(room.unreadMessages),
            ),
          IconButton(
            tooltip: l10n.communityChatActions(room.displayName),
            icon: const Icon(AppIcons.more_horiz),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              isScrollControlled: true,
              builder: (BuildContext _) =>
                  _RoomActions(room: room, outer: context),
            ),
          ),
        ],
      ),
      onTap: () => context.push(AppRoutes.communityChat(room.token)),
    );
  }
}

class _RoomActions extends ConsumerWidget {
  const _RoomActions({required this.room, required this.outer});

  final TalkRoom room;
  final BuildContext outer;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action, {
    String? done,
  }) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(outer);
    Navigator.of(context).pop();
    try {
      await action();
      if (done != null) {
        messenger.showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    }
  }

  /// Closes the sheet, lets the user pick a photo and uploads it. A
  /// cancelled picker changes nothing and says nothing.
  Future<void> _changePicture(BuildContext context, WidgetRef ref) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(outer);
    final GroupPicturePicker picker = ref.read(groupPicturePickerProvider);
    final TalkRoomsController rooms = ref.read(
      talkRoomsControllerProvider.notifier,
    );
    Navigator.of(context).pop();
    try {
      final Uint8List? png = await picker.pickGroupPicture();
      if (png == null) return;
      await rooms.setAvatar(room.token, png);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.communityPictureUpdated)),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TalkCapabilities caps =
        ref.watch(talkCapabilitiesProvider).value ?? TalkCapabilities.none;
    final TalkRoomsController rooms = ref.read(
      talkRoomsControllerProvider.notifier,
    );
    final bool group = room.type.isGroupLike;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Semantics(
                header: true,
                child: Text(
                  room.displayName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(AppIcons.folder_outlined),
              title: Text(l10n.communityMoveToFolder),
              onTap: () {
                Navigator.of(context).pop();
                showModalBottomSheet<void>(
                  context: outer,
                  showDragHandle: true,
                  builder: (BuildContext _) => _FolderPicker(token: room.token),
                );
              },
            ),
            if (caps.canFavorite)
              ListTile(
                leading: Icon(
                  room.isFavorite ? AppIcons.star_border : AppIcons.star,
                ),
                title: Text(
                  room.isFavorite
                      ? l10n.communityFavoriteRemove
                      : l10n.communityFavoriteAdd,
                ),
                onTap: () => _run(
                  context,
                  () => rooms.setFavorite(room.token, !room.isFavorite),
                ),
              ),
            if (caps.canArchive)
              ListTile(
                leading: const Icon(AppIcons.archive_outlined),
                title: Text(
                  room.isArchived
                      ? l10n.communityUnarchive
                      : l10n.communityArchive,
                ),
                onTap: () => _run(
                  context,
                  () => rooms.setArchived(room.token, !room.isArchived),
                ),
              ),
            if (caps.canSetNotificationLevel)
              ListTile(
                leading: const Icon(AppIcons.notifications_outlined),
                title: Text(l10n.communityNotificationLevel),
                subtitle: Text(_levelLabel(l10n, room.notificationLevel)),
                onTap: () async {
                  final TalkNotificationLevel? level =
                      await showDialog<TalkNotificationLevel>(
                        context: context,
                        builder: (BuildContext dialogContext) => SimpleDialog(
                          title: Text(l10n.communityNotificationLevel),
                          children: <Widget>[
                            for (final TalkNotificationLevel l
                                in TalkNotificationLevel.values)
                              ListTile(
                                leading: Icon(
                                  l == room.notificationLevel
                                      ? AppIcons.radio_button_checked
                                      : AppIcons.radio_button_unchecked,
                                ),
                                title: Text(_levelLabel(l10n, l)),
                                onTap: () => Navigator.of(dialogContext).pop(l),
                              ),
                          ],
                        ),
                      );
                  if (level == null || !context.mounted) return;
                  await _run(
                    context,
                    () => rooms.setNotificationLevel(room.token, level),
                  );
                },
              ),
            if (group && room.isModerator && caps.canEditDescription)
              ListTile(
                leading: const Icon(AppIcons.label_outline),
                title: Text(l10n.communityEditTags),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(outer).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) =>
                          CommunityGroupFormScreen(editing: room),
                    ),
                  );
                },
              ),
            if (group && room.isModerator && caps.canSetAvatar) ...<Widget>[
              ListTile(
                leading: const Icon(AppIcons.image_outlined),
                title: Text(l10n.communityPictureChange),
                onTap: () => _changePicture(context, ref),
              ),
              if (room.isCustomAvatar)
                ListTile(
                  leading: const Icon(AppIcons.image_not_supported_outlined),
                  title: Text(l10n.communityPictureRemove),
                  onTap: () => _run(
                    context,
                    () => rooms.removeAvatar(room.token),
                    done: l10n.communityPictureRemoved,
                  ),
                ),
            ],
            if (group)
              ListTile(
                leading: const Icon(AppIcons.report_outlined),
                title: Text(l10n.communityReport),
                onTap: () {
                  Navigator.of(context).pop();
                  showCommunityReportDialog(outer, room);
                },
              ),
            if (room.canLeaveConversation)
              ListTile(
                leading: const Icon(AppIcons.logout),
                title: Text(l10n.communityLeave),
                onTap: () async {
                  final bool? ok = await showDialog<bool>(
                    context: context,
                    builder: (BuildContext dialogContext) => AlertDialog(
                      title: Text(l10n.communityLeaveTitle(room.displayName)),
                      content: Text(l10n.communityLeaveBody),
                      actions: <Widget>[
                        TextButton(
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(false),
                          child: Text(l10n.communityCancel),
                        ),
                        FilledButton(
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(true),
                          child: Text(l10n.communityLeave),
                        ),
                      ],
                    ),
                  );
                  if (ok != true || !context.mounted) return;
                  await _run(
                    context,
                    () => rooms.leave(room.token),
                    done: l10n.communityLeft(room.displayName),
                  );
                },
              ),
            if (room.canDeleteConversation)
              ListTile(
                leading: const Icon(AppIcons.delete_outline),
                title: Text(l10n.communityDeleteGroup),
                onTap: () async {
                  final bool? ok = await showDialog<bool>(
                    context: context,
                    builder: (BuildContext dialogContext) {
                      final ColorScheme scheme = Theme.of(
                        dialogContext,
                      ).colorScheme;
                      return AlertDialog(
                        title: Text(
                          l10n.communityDeleteGroupTitle(room.displayName),
                        ),
                        content: Text(l10n.communityDeleteGroupBody),
                        actions: <Widget>[
                          TextButton(
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(false),
                            child: Text(l10n.communityCancel),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: scheme.error,
                              foregroundColor: scheme.onError,
                            ),
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(true),
                            child: Text(l10n.communityDeleteGroupConfirm),
                          ),
                        ],
                      );
                    },
                  );
                  if (ok != true || !context.mounted) return;
                  await _run(
                    context,
                    () => rooms.delete(room.token),
                    done: l10n.communityDeleted(room.displayName),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

String _levelLabel(AppLocalizations l10n, TalkNotificationLevel level) =>
    switch (level) {
      TalkNotificationLevel.standard => l10n.communityNotifyDefault,
      TalkNotificationLevel.always => l10n.communityNotifyAlways,
      TalkNotificationLevel.mention => l10n.communityNotifyMention,
      TalkNotificationLevel.never => l10n.communityNotifyNever,
    };

class _FolderPicker extends ConsumerWidget {
  const _FolderPicker({required this.token});

  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final ChatFolders folders =
        ref.watch(chatFoldersControllerProvider).value ?? ChatFolders.empty;
    final String? current = folders.folderOf(token);
    final ChatFoldersController controller = ref.read(
      chatFoldersControllerProvider.notifier,
    );
    Widget option(String? id, String label) => ListTile(
      leading: Icon(
        current == id
            ? AppIcons.radio_button_checked
            : AppIcons.radio_button_unchecked,
      ),
      title: Text(label),
      onTap: () async {
        await controller.assign(token, id);
        if (context.mounted) Navigator.of(context).pop();
      },
    );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            option(null, l10n.communityNoFolder),
            for (final ChatFolder f in folders.folders) option(f.id, f.name),
          ],
        ),
      ),
    );
  }
}

/// Owns its text controller, so the controller lives exactly as long as the
/// field. Disposing it when the dialog's future completes is too early: the
/// route still animates out with the field mounted, which asserted.
class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({required this.initial});

  final String initial;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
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
      title: Text(l10n.communityFolderName),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 60,
        decoration: InputDecoration(labelText: l10n.communityFolderName),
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

class _FolderManager extends ConsumerWidget {
  const _FolderManager();

  Future<String?> _askName(BuildContext context, {String initial = ''}) =>
      showDialog<String>(
        context: context,
        builder: (BuildContext _) => _FolderNameDialog(initial: initial),
      );

  Future<void> _guard(BuildContext context, Future<void> Function() f) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await f();
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final ChatFolders folders =
        ref.watch(chatFoldersControllerProvider).value ?? ChatFolders.empty;
    final ChatFoldersController controller = ref.read(
      chatFoldersControllerProvider.notifier,
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(
                l10n.communityManageFolders,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.communityFoldersLocalNote),
            for (final ChatFolder f in folders.folders)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(AppIcons.folder_outlined),
                title: Text(f.name),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      tooltip: l10n.communityFolderRename(f.name),
                      icon: const Icon(AppIcons.edit_outlined),
                      onPressed: () async {
                        final String? name = await _askName(
                          context,
                          initial: f.name,
                        );
                        if (name == null || !context.mounted) return;
                        await _guard(
                          context,
                          () => controller.rename(f.id, name),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: l10n.communityFolderDelete(f.name),
                      icon: const Icon(AppIcons.delete_outline),
                      onPressed: () async {
                        final bool? ok = await showDialog<bool>(
                          context: context,
                          builder: (BuildContext dialogContext) => AlertDialog(
                            title: Text(l10n.communityFolderDelete(f.name)),
                            content: Text(l10n.communityFolderDeleteBody),
                            actions: <Widget>[
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(false),
                                child: Text(l10n.communityCancel),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(true),
                                child: Text(l10n.communityDelete),
                              ),
                            ],
                          ),
                        );
                        if (ok != true || !context.mounted) return;
                        await _guard(context, () => controller.delete(f.id));
                      },
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            FilledButton.icon(
              onPressed: () async {
                final String? name = await _askName(context);
                if (name == null || !context.mounted) return;
                await _guard(context, () => controller.create(name));
              },
              icon: const Icon(AppIcons.add),
              label: Text(l10n.communityFolderCreate),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
        ),
      ),
    );
  }
}
