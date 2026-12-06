// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';

import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import '../application/community_controllers.dart';
import '../application/talk_account_controller.dart';
import '../application/talk_status_controller.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_user_status.dart';
import 'chat_appearance_screen.dart';
import 'chat_filter_sheet.dart';
import 'chat_list_view.dart';
import 'chat_tags_screen.dart';
import 'chat_new_sheet.dart';
import 'community_messages.dart';
import 'community_notification_toggle.dart';
import 'talk_status_screen.dart';
import 'talk_status_widgets.dart';

/// Entry "Chats" under More (`docs/community-groups.md` § 7): direct chats
/// and groups in Nextcloud Talk.
class CommunityScreen extends ConsumerWidget {
  const CommunityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<NextcloudAccount?> account = ref.watch(
      talkAccountControllerProvider,
    );
    final TalkAccountController controller = ref.read(
      talkAccountControllerProvider.notifier,
    );
    final NextcloudAccount? connected = account.value;
    final Widget body;
    if (account.isLoading && controller.loginPending) {
      body = _LoginPending(onCancel: controller.cancelPendingLogin);
    } else if (account.isLoading) {
      body = const LoadingView();
    } else if (connected == null) {
      body = _SignedOut(
        error: account.error,
        onConnect: controller.connect,
        onRetry: controller.retry,
        retryReadsStorage: controller.retryReadsStorage,
      );
    } else {
      body = _Connected(account: connected);
    }
    return ScreenScaffold(
      title: l10n.communityTitle,
      actions: connected == null || account.isLoading
          ? null
          : <Widget>[
              const ChatFilterButton(),
              const NewChatButton(),
              _Menu(account: connected),
            ],
      controls: connected == null || account.isLoading
          ? null
          : const ChatListControls(),
      body: body,
    );
  }
}

class _SignedOut extends StatelessWidget {
  const _SignedOut({
    required this.error,
    required this.onConnect,
    required this.onRetry,
    required this.retryReadsStorage,
  });

  final Object? error;
  final VoidCallback onConnect;
  final VoidCallback onRetry;

  /// After a key store read failure the button reads again; after a failed
  /// login it signs in again. The icon says which.
  final bool retryReadsStorage;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return EmptyView(
      icon: error == null ? AppIcons.forum_outlined : AppIcons.error_outline,
      title: error == null ? l10n.communityTitle : null,
      message: error == null
          ? '${l10n.communitySignedOutBody}\n\n${l10n.communityDirectoryNeedsLogin}'
          : communityFailureMessage(l10n, error),
      action: FilledButton.icon(
        onPressed: error == null ? onConnect : onRetry,
        icon: Icon(
          error != null && retryReadsStorage
              ? AppIcons.refresh
              : AppIcons.login,
        ),
        label: Text(error == null ? l10n.communityConnect : l10n.actionRetry),
      ),
    );
  }
}

class _LoginPending extends StatelessWidget {
  const _LoginPending({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Semantics(
      liveRegion: true,
      label: l10n.communityConnecting,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const CircularProgressIndicator(),
              const SizedBox(height: AppSpacing.lg),
              Text(l10n.communityConnecting, textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton(
                onPressed: onCancel,
                child: Text(l10n.communityCancelLogin),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Connected extends ConsumerWidget {
  const _Connected({required this.account});

  final NextcloudAccount account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<Object> caps = ref.watch(talkCapabilitiesProvider);
    if (caps.hasError && !caps.hasValue) {
      return EmptyView(
        icon: AppIcons.error_outline,
        message: communityFailureMessage(l10n, caps.error),
        action: FilledButton.icon(
          onPressed: () => ref.invalidate(talkCapabilitiesProvider),
          icon: const Icon(AppIcons.refresh),
          label: Text(l10n.actionRetry),
        ),
      );
    }
    return const ChatListBody();
  }
}

enum _MenuAction {
  status,
  archive,
  appearance,
  notifications,
  tags,
  disconnect,
}

class _Menu extends ConsumerWidget {
  const _Menu({required this.account});

  final NextcloudAccount account;

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final AppLocalizations l10n = context.l10n;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(l10n.communityDisconnectTitle),
        content: Text(l10n.communityDisconnectBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.communityCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.communityDisconnectConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(talkAccountControllerProvider.notifier).disconnect();
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.communityDisconnectFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TalkCapabilities? caps = ref.watch(talkCapabilitiesProvider).value;
    final bool canTag = caps?.canTagConversations ?? false;
    final bool canArchive = caps?.canArchive ?? false;
    final bool hasStatus = caps?.hasUserStatus ?? false;
    final TalkUserStatus? status = hasStatus
        ? ref.watch(talkOwnStatusProvider).value
        : null;
    return PopupMenuButton<_MenuAction>(
      tooltip: l10n.communityMenu,
      icon: const Icon(AppIcons.more_horiz),
      onSelected: (_MenuAction action) => switch (action) {
        _MenuAction.status => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => const TalkStatusScreen(),
          ),
        ),
        _MenuAction.archive => context.push(AppRoutes.communityArchive),
        _MenuAction.appearance => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => const ChatAppearanceScreen(),
          ),
        ),
        _MenuAction.notifications => showCommunityNotificationSettings(context),
        _MenuAction.tags => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => const ChatTagsScreen(),
          ),
        ),
        _MenuAction.disconnect => _disconnect(context, ref),
      },
      itemBuilder: (BuildContext _) => <PopupMenuEntry<_MenuAction>>[
        PopupMenuItem<_MenuAction>(
          enabled: false,
          child: Text(l10n.communityConnectedAs(account.loginName)),
        ),
        if (hasStatus)
          PopupMenuItem<_MenuAction>(
            value: _MenuAction.status,
            child: ListTile(
              leading: Icon(
                presenceIcon(status?.presence ?? TalkPresence.offline),
                color: presenceColour(
                  context,
                  status?.presence ?? TalkPresence.offline,
                ),
              ),
              title: Text(l10n.chatStatus),
              subtitle: status == null
                  ? null
                  : Text(
                      statusSummary(l10n, status),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ),
        if (canArchive)
          PopupMenuItem<_MenuAction>(
            value: _MenuAction.archive,
            child: ListTile(
              leading: const Icon(AppIcons.archive_outlined),
              title: Text(l10n.chatsArchiveTitle),
            ),
          ),
        PopupMenuItem<_MenuAction>(
          value: _MenuAction.appearance,
          child: ListTile(
            leading: const Icon(AppIcons.tune),
            title: Text(l10n.chatAppearance),
          ),
        ),
        PopupMenuItem<_MenuAction>(
          value: _MenuAction.notifications,
          child: ListTile(
            leading: const Icon(AppIcons.notifications_outlined),
            title: Text(l10n.communityNotificationsSetting),
          ),
        ),
        if (canTag)
          PopupMenuItem<_MenuAction>(
            value: _MenuAction.tags,
            child: ListTile(
              leading: const Icon(AppIcons.label_outline),
              title: Text(l10n.chatsTagsManage),
            ),
          ),
        PopupMenuItem<_MenuAction>(
          value: _MenuAction.disconnect,
          child: ListTile(
            leading: const Icon(AppIcons.logout),
            title: Text(l10n.communityDisconnect),
          ),
        ),
      ],
    );
  }
}
