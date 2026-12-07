// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../data/group_picture.dart';
import '../domain/community_folders.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_room.dart';
import 'chat_sections.dart';
import 'community_group_form_screen.dart';
import 'community_messages.dart';
import 'community_widgets.dart';

/// The options of one chat, opened by a long press on its row: sections,
/// favourite, archive, notifications and, depending on the kind and role,
/// picture, tags, report, leave and delete.
Future<void> showChatActions(BuildContext context, TalkRoom room) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) => _RoomActions(room: room, outer: context),
    );

class _RoomActions extends ConsumerWidget {
  const _RoomActions({required this.room, required this.outer});

  final TalkRoom room;
  final BuildContext outer;

  /// Closes the sheet and runs [action]. [done] confirms it; with [undo]
  /// the confirmation offers to take it back.
  Future<void> _run(
    BuildContext context,
    Future<void> Function() action, {
    String? done,
    Future<void> Function()? undo,
  }) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(outer);
    Navigator.of(context).pop();
    try {
      await action();
      if (done != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(done),
            // A note with undo still goes by itself: Flutter keeps it
            // otherwise until it is tapped.
            persist: false,
            action: undo == null
                ? null
                : SnackBarAction(
                    label: l10n.actionUndo,
                    onPressed: () async {
                      try {
                        await undo();
                      } catch (error) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(communityFailureMessage(l10n, error)),
                          ),
                        );
                      }
                    },
                  ),
          ),
        );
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
    final ChatFolders folders =
        ref.watch(chatFoldersProvider).value ?? ChatFolders.empty;
    final List<String> sections = <String>[
      for (final String id in folders.foldersOf(room.token))
        ?folders.folder(id)?.name,
    ];
    return SafeArea(
      child: SingleChildScrollView(
        // Rows start where the heading does.
        child: ListTileTheme.merge(
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _Heading(room: room, sections: sections),
              const SizedBox(height: AppSpacing.sm),
              if (caps.canTagConversations)
                ListTile(
                  leading: const Icon(AppIcons.playlist_add),
                  title: Text(l10n.chatsAddToSection),
                  onTap: () {
                    Navigator.of(context).pop();
                    showSectionPicker(outer, room);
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
                    done: room.isArchived
                        ? l10n.chatsUnarchived(room.displayName)
                        : l10n.chatsArchivedNotice(room.displayName),
                    undo: () => rooms.setArchived(room.token, room.isArchived),
                  ),
                ),
              if (caps.canSetNotificationLevel)
                ListTile(
                  leading: const Icon(AppIcons.notifications_outlined),
                  title: Text(l10n.communityNotificationLevel),
                  subtitle: Text(
                    notificationLevelLabel(l10n, room.notificationLevel),
                  ),
                  onTap: () async {
                    final TalkNotificationLevel? level =
                        await pickNotificationLevel(context, room);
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
                  title: Text(
                    group ? l10n.communityLeave : l10n.chatsLeaveChat,
                  ),
                  onTap: () async {
                    final bool ok = await confirmLeaveChat(context, room);
                    if (!ok || !context.mounted) return;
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
                  title: Text(
                    group ? l10n.communityDeleteGroup : l10n.chatsDeleteChat,
                  ),
                  onTap: () async {
                    final bool ok = await confirmDeleteChat(context, room);
                    if (!ok || !context.mounted) return;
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
      ),
    );
  }
}

/// Asks for the Talk notification level of [room].
Future<TalkNotificationLevel?> pickNotificationLevel(
  BuildContext context,
  TalkRoom room,
) {
  final AppLocalizations l10n = context.l10n;
  return showDialog<TalkNotificationLevel>(
    context: context,
    builder: (BuildContext dialogContext) => SimpleDialog(
      title: Text(l10n.communityNotificationLevel),
      children: <Widget>[
        for (final TalkNotificationLevel l in TalkNotificationLevel.values)
          ListTile(
            leading: Icon(
              l == room.notificationLevel
                  ? AppIcons.radio_button_checked
                  : AppIcons.radio_button_unchecked,
            ),
            title: Text(notificationLevelLabel(l10n, l)),
            onTap: () => Navigator.of(dialogContext).pop(l),
          ),
      ],
    ),
  );
}

/// Confirms leaving [room]; `true` only on an explicit yes.
Future<bool> confirmLeaveChat(BuildContext context, TalkRoom room) async {
  final AppLocalizations l10n = context.l10n;
  final bool group = room.type.isGroupLike;
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(l10n.communityLeaveTitle(room.displayName)),
      content: Text(group ? l10n.communityLeaveBody : l10n.chatsLeaveChatBody),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.communityCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(group ? l10n.communityLeave : l10n.chatsLeaveChat),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Confirms deleting [room] for everyone; `true` only on an explicit yes.
Future<bool> confirmDeleteChat(BuildContext context, TalkRoom room) async {
  final AppLocalizations l10n = context.l10n;
  final bool group = room.type.isGroupLike;
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final ColorScheme scheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(l10n.communityDeleteGroupTitle(room.displayName)),
        content: Text(
          group ? l10n.communityDeleteGroupBody : l10n.chatsDeleteChatBody,
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.communityCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.communityDeleteGroupConfirm),
          ),
        ],
      );
    },
  );
  return ok ?? false;
}

String notificationLevelLabel(
  AppLocalizations l10n,
  TalkNotificationLevel level,
) => switch (level) {
  TalkNotificationLevel.standard => l10n.communityNotifyDefault,
  TalkNotificationLevel.always => l10n.communityNotifyAlways,
  TalkNotificationLevel.mention => l10n.communityNotifyMention,
  TalkNotificationLevel.never => l10n.communityNotifyNever,
};

/// Picture, name and the sections the chat is in.
class _Heading extends StatelessWidget {
  const _Heading({required this.room, required this.sections});

  final TalkRoom room;
  final List<String> sections;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Row(
        children: <Widget>[
          TalkRoomAvatar(room: room),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    room.displayName,
                    style: text.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (sections.isNotEmpty)
                  Text(
                    context.l10n.chatsInSections(sections.join(', ')),
                    style: text.bodySmall?.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
