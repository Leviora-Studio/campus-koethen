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
import '../domain/talk_room.dart';
import 'chat_list_view.dart';
import 'community_messages.dart';

/// "Archivierte Chats" (§ 7.2): the chats archived in Talk, newest first.
/// Each row opens its chat like in the list and has "Zurückholen" right
/// next to it, which puts the chat back in the list — with an undo, as
/// the chat then leaves this screen.
class ChatArchiveScreen extends ConsumerWidget {
  const ChatArchiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<TalkRoomsState> rooms = ref.watch(
      talkRoomsControllerProvider,
    );
    return ScreenScaffold(
      title: l10n.chatsArchiveTitle,
      body: rooms.when(
        skipLoadingOnRefresh: true,
        // Reloaded only for another Talk session: its list is still loading.
        skipLoadingOnReload: false,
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
        data: (TalkRoomsState state) => _ArchiveList(
          rooms: filterChats(
            state.rooms,
            kind: ChatKind.all,
            query: '',
            options: const ChatListOptions(favoritesFirst: false),
            scope: ChatScope.archive,
          ),
        ),
      ),
    );
  }
}

class _ArchiveList extends ConsumerStatefulWidget {
  const _ArchiveList({required this.rooms});

  final List<TalkRoom> rooms;

  @override
  ConsumerState<_ArchiveList> createState() => _ArchiveListState();
}

class _ArchiveListState extends ConsumerState<_ArchiveList> {
  /// Chats whose restore is on its way, so a second tap does nothing.
  final Set<String> _busy = <String>{};

  Future<void> _restore(TalkRoom room) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final TalkRoomsController rooms = ref.read(
      talkRoomsControllerProvider.notifier,
    );
    setState(() => _busy.add(room.token));
    try {
      await rooms.setArchived(room.token, false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.chatsUnarchived(room.displayName)),
            // A note with undo still goes by itself: Flutter keeps it
            // otherwise until it is tapped.
            persist: false,
            action: SnackBarAction(
              label: l10n.actionUndo,
              onPressed: () => _undo(messenger, l10n, rooms, room),
            ),
          ),
        );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(room.token));
    }
  }

  static Future<void> _undo(
    ScaffoldMessengerState messenger,
    AppLocalizations l10n,
    TalkRoomsController rooms,
    TalkRoom room,
  ) async {
    try {
      await rooms.setArchived(room.token, true);
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    if (widget.rooms.isEmpty) {
      return EmptyView(
        icon: AppIcons.archive_outlined,
        message: l10n.chatsArchiveEmpty,
      );
    }
    final DateTime now = DateTime.now();
    return RefreshIndicator(
      onRefresh: () => ref.read(talkRoomsControllerProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.sm,
              AppSpacing.gutter,
              AppSpacing.md,
            ),
            child: Text(
              l10n.chatsArchiveHint,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
          for (final TalkRoom room in widget.rooms)
            ChatRow(
              key: ValueKey<String>(room.token),
              room: room,
              now: now,
              markArchived: false,
              trailing: _RestoreButton(
                label: l10n.chatsUnarchiveSemantics(room.displayName),
                onPressed: _busy.contains(room.token)
                    ? null
                    : () => _restore(room),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Zurückholen" next to an archived chat. Screen readers hear which chat
/// it restores, as the word alone does not say.
class _RestoreButton extends StatelessWidget {
  const _RestoreButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onPressed != null,
    label: label,
    onTap: onPressed,
    excludeSemantics: true,
    child: TextButton(
      onPressed: onPressed,
      child: Text(context.l10n.chatsUnarchiveButton),
    ),
  );
}
