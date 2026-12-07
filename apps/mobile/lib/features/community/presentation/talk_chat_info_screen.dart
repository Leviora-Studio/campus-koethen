// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/chat_appearance_controller.dart';
import '../application/community_controllers.dart';
import '../domain/community_folders.dart';
import '../domain/community_tags.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
import '../domain/talk_user_status.dart';
import 'chat_actions_sheet.dart';
import 'chat_appearance_screen.dart';
import 'chat_sections.dart';
import 'community_group_form_screen.dart';
import 'community_messages.dart';
import 'community_moderator_sheet.dart';
import 'community_widgets.dart';
import 'talk_status_widgets.dart';

/// What a chat is and what can be set for it, opened from the chat header:
/// picture, name and description, the reader's settings, the members of a
/// group and, by role, moderation, leaving and deleting. Everything stays
/// in Talk; the app keeps no copy of the member list.
class TalkChatInfoScreen extends ConsumerWidget {
  const TalkChatInfoScreen({required this.token, super.key});

  final String token;

  static const double _avatarSize = 96;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TalkRoom? room = ref
        .watch(talkRoomsControllerProvider)
        .value
        ?.rooms
        .where((TalkRoom r) => r.token == token)
        .firstOrNull;
    if (room == null) {
      return ScreenScaffold(
        title: l10n.communityInfoGroup,
        body: const LoadingView(),
      );
    }
    final bool group = room.type.isGroupLike;
    return ScreenScaffold(
      title: group ? l10n.communityInfoGroup : l10n.communityInfoPerson,
      body: _InfoBody(room: room, avatarSize: _avatarSize),
    );
  }
}

class _InfoBody extends ConsumerWidget {
  const _InfoBody({required this.room, required this.avatarSize});

  final TalkRoom room;
  final double avatarSize;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action, {
    String? done,
  }) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    }
  }

  Future<void> _changePicture(BuildContext context, WidgetRef ref) async {
    final AppLocalizations l10n = context.l10n;
    final Uint8List? png;
    try {
      png = await ref.read(groupPicturePickerProvider).pickGroupPicture();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(communityFailureMessage(l10n, error))),
        );
      }
      return;
    }
    if (png == null || !context.mounted) return;
    await _run(
      context,
      () => ref
          .read(talkRoomsControllerProvider.notifier)
          .setAvatar(room.token, png!),
      done: l10n.communityPictureUpdated,
    );
  }

  Future<void> _editDescription(BuildContext context, WidgetRef ref) async {
    final AppLocalizations l10n = context.l10n;
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext _) =>
          _DescriptionDialog(initial: stripCommunityTagBlock(room.description)),
    );
    if (value == null || !context.mounted) return;
    await _run(
      context,
      () => ref
          .read(communityGroupServiceProvider)
          .updateDescription(room, value),
      done: l10n.communityDescriptionSaved,
    );
  }

  /// Leaving or deleting ends at the chat list; the chat is gone.
  Future<void> _leaveOrDelete(
    BuildContext context,
    WidgetRef ref, {
    required bool delete,
  }) async {
    final AppLocalizations l10n = context.l10n;
    final bool ok = delete
        ? await confirmDeleteChat(context, room)
        : await confirmLeaveChat(context, room);
    if (!ok || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final TalkRoomsController rooms = ref.read(
      talkRoomsControllerProvider.notifier,
    );
    try {
      if (delete) {
        await rooms.delete(room.token);
      } else {
        await rooms.leave(room.token);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            delete
                ? l10n.communityDeleted(room.displayName)
                : l10n.communityLeft(room.displayName),
          ),
        ),
      );
      if (context.mounted) context.go(AppRoutes.community);
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final TalkCapabilities caps =
        ref.watch(talkCapabilitiesProvider).value ?? TalkCapabilities.none;
    final TalkRoomsController rooms = ref.read(
      talkRoomsControllerProvider.notifier,
    );
    final bool group = room.type.isGroupLike;
    final bool moderator = group && room.isModerator;
    final String description = stripCommunityTagBlock(room.description);
    final ChatFolders folders =
        ref.watch(chatFoldersProvider).value ?? ChatFolders.empty;
    final List<String> sections = <String>[
      for (final String id in folders.foldersOf(room.token))
        ?folders.folder(id)?.name,
    ];
    return ListTileTheme.merge(
      contentPadding: EdgeInsets.symmetric(
        horizontal: context.metrics.screenPadding,
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        children: <Widget>[
          Center(
            child: WithPresence(
              presence: room.peerStatus?.presence,
              size: avatarSize / 4,
              child: TalkRoomAvatar(room: room, size: avatarSize),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Semantics(
            header: true,
            child: Text(
              room.displayName,
              textAlign: TextAlign.center,
              style: text.titleLarge,
            ),
          ),
          Text(
            group ? l10n.communityInfoKindGroup : l10n.communityInfoKindDirect,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          if (room.peerStatus case final TalkUserStatus status?)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  ExcludeSemantics(
                    child: Icon(
                      presenceIcon(status.presence),
                      size: AppSizes.iconSmall,
                      color: presenceColour(context, status.presence),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      statusSummary(l10n, status),
                      textAlign: TextAlign.center,
                      style: text.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          if (moderator && caps.canSetAvatar)
            Wrap(
              alignment: WrapAlignment.center,
              children: <Widget>[
                TextButton.icon(
                  onPressed: () => _changePicture(context, ref),
                  icon: const Icon(AppIcons.image_outlined),
                  label: Text(l10n.communityPictureChange),
                ),
                if (room.isCustomAvatar)
                  TextButton.icon(
                    onPressed: () => _run(
                      context,
                      () => rooms.removeAvatar(room.token),
                      done: l10n.communityPictureRemoved,
                    ),
                    icon: const Icon(AppIcons.image_not_supported_outlined),
                    label: Text(l10n.communityPictureRemove),
                  ),
              ],
            ),
          if (group) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.metrics.screenPadding,
              ),
              child: Text(
                description.isEmpty
                    ? l10n.communityInfoNoDescription
                    : description,
                style: description.isEmpty
                    ? text.bodyMedium?.copyWith(color: colors.textSecondary)
                    : text.bodyMedium,
              ),
            ),
            if (moderator && caps.canEditDescription)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  child: TextButton.icon(
                    onPressed: () => _editDescription(context, ref),
                    icon: const Icon(AppIcons.edit_outlined),
                    label: Text(l10n.communityDescriptionEdit),
                  ),
                ),
              ),
          ],
          _Heading(l10n.communityInfoSettings),
          if (caps.canFavorite)
            SwitchListTile(
              secondary: const Icon(AppIcons.star_border),
              title: Text(l10n.communityInfoFavorite),
              value: room.isFavorite,
              onChanged: (bool v) =>
                  _run(context, () => rooms.setFavorite(room.token, v)),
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
          if (caps.canArchive)
            SwitchListTile(
              secondary: const Icon(AppIcons.archive_outlined),
              title: Text(l10n.communityInfoArchived),
              value: room.isArchived,
              onChanged: (bool v) =>
                  _run(context, () => rooms.setArchived(room.token, v)),
            ),
          ListTile(
            leading: const Icon(AppIcons.tune),
            title: Text(l10n.chatLookColourAndBackground),
            subtitle: Text(
              ref.watch(chatLookOverrideProvider(room.token)) == null
                  ? l10n.chatLookLikeAll
                  : l10n.chatLookOwn,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext _) =>
                    ChatAppearanceScreen(token: room.token),
              ),
            ),
          ),
          if (caps.canTagConversations)
            ListTile(
              leading: const Icon(AppIcons.playlist_add),
              title: Text(l10n.chatsAddToSection),
              subtitle: sections.isEmpty
                  ? null
                  : Text(l10n.chatsInSections(sections.join(', '))),
              onTap: () => showSectionPicker(context, room),
            ),
          if (group) _Members(room: room, moderator: moderator),
          if (moderator && caps.canEditDescription)
            ListTile(
              leading: const Icon(AppIcons.label_outline),
              title: Text(l10n.communityEditTags),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) =>
                      CommunityGroupFormScreen(editing: room),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          if (group)
            ListTile(
              leading: const Icon(AppIcons.report_outlined),
              title: Text(l10n.communityReport),
              onTap: () => showCommunityReportDialog(context, room),
            ),
          if (room.canLeaveConversation)
            ListTile(
              leading: const Icon(AppIcons.logout),
              title: Text(group ? l10n.communityLeave : l10n.chatsLeaveChat),
              onTap: () => _leaveOrDelete(context, ref, delete: false),
            ),
          if (room.canDeleteConversation)
            ListTile(
              leading: Icon(AppIcons.delete_outline, color: colors.error),
              title: Text(
                group ? l10n.communityDeleteGroup : l10n.chatsDeleteChat,
                style: TextStyle(color: colors.error),
              ),
              onTap: () => _leaveOrDelete(context, ref, delete: true),
            ),
        ],
      ),
    );
  }
}

/// The group's members; moderators are named as such in words.
class _Members extends ConsumerWidget {
  const _Members({required this.room, required this.moderator});

  final TalkRoom room;
  final bool moderator;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<TalkParticipant>> people = ref.watch(
      talkParticipantsProvider(room.token),
    );
    final List<TalkParticipant>? list = people.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Heading(
          list == null
              ? l10n.communityInfoMembersHeading
              : l10n.communityInfoMembers(list.length),
        ),
        if (moderator)
          ListTile(
            leading: const Icon(AppIcons.add),
            title: Text(l10n.communityInfoAddModerator),
            onTap: () async {
              await showCommunityModeratorSheet(context, room.token);
              // The info page can close under the sheet; `ref` is gone then.
              if (context.mounted) {
                ref.invalidate(talkParticipantsProvider(room.token));
              }
            },
          ),
        if (list != null)
          for (final TalkParticipant p in _sorted(list))
            ListTile(
              leading: const Icon(AppIcons.person_outline),
              title: Text(p.displayName.isEmpty ? p.actorId : p.displayName),
              subtitle: p.isModerator
                  ? Text(l10n.communityInfoModerator)
                  : null,
            )
        else if (people.hasError)
          ListTile(
            leading: const Icon(AppIcons.error_outline),
            title: Text(communityFailureMessage(l10n, people.error!)),
            trailing: IconButton(
              tooltip: l10n.actionRetry,
              icon: const Icon(AppIcons.refresh),
              onPressed: () =>
                  ref.invalidate(talkParticipantsProvider(room.token)),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }

  /// Moderators first, then by name.
  static List<TalkParticipant> _sorted(List<TalkParticipant> people) =>
      <TalkParticipant>[...people]
        ..sort((TalkParticipant a, TalkParticipant b) {
          if (a.isModerator != b.isModerator) return a.isModerator ? -1 : 1;
          return a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          );
        });
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      context.metrics.screenPadding,
      AppSpacing.xl,
      context.metrics.screenPadding,
      AppSpacing.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: context.colors.textSecondary),
      ),
    ),
  );
}

/// Edits a group's own text; the tag block is not shown and stays as it is.
class _DescriptionDialog extends StatefulWidget {
  const _DescriptionDialog({required this.initial});

  final String initial;

  @override
  State<_DescriptionDialog> createState() => _DescriptionDialogState();
}

class _DescriptionDialogState extends State<_DescriptionDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.communityDescriptionEdit),
      content: TextField(
        controller: _text,
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: l10n.communityGroupDescription),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.communityCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: Text(l10n.communitySave),
        ),
      ],
    );
  }
}
