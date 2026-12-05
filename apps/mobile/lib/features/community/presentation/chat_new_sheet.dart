// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../application/talk_account_controller.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
import 'chat_sections.dart';
import 'community_directory_view.dart';
import 'community_messages.dart';

/// The "+" in the Chats header: a chat with a person, the group directory,
/// a new group and a new section.
class NewChatButton extends StatelessWidget {
  const NewChatButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.l10n.chatsNew,
    icon: const Icon(AppIcons.add),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) => _NewSheet(outer: context),
    ),
  );
}

class _NewSheet extends ConsumerWidget {
  const _NewSheet({required this.outer});

  final BuildContext outer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TalkCapabilities caps =
        ref.watch(talkCapabilitiesProvider).value ?? TalkCapabilities.none;
    void then(void Function() next) {
      Navigator.of(context).pop();
      next();
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _Choice(
              icon: AppIcons.message_2,
              title: l10n.chatsStartDirect,
              hint: l10n.chatsStartDirectHint,
              onTap: () => then(() => showPersonSearch(outer)),
            ),
            _Choice(
              icon: AppIcons.search,
              title: l10n.chatsFindGroup,
              hint: l10n.chatsFindGroupHint,
              onTap: () => then(() => outer.push(AppRoutes.communityDirectory)),
            ),
            if (caps.canCreateGroups)
              _Choice(
                icon: AppIcons.groups_outlined,
                title: l10n.chatsCreateGroup,
                hint: l10n.chatsCreateGroupHint,
                onTap: () => then(() => outer.push(AppRoutes.communityCreate)),
              ),
            if (caps.canTagConversations)
              _Choice(
                icon: AppIcons.playlist_add,
                title: l10n.chatsNewSection,
                hint: l10n.chatsNewSectionHint,
                onTap: () => then(() => createSection(outer, ref)),
              ),
          ],
        ),
      ),
    );
  }
}

/// A large entry: the icon in a soft round plate, a title and one line.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxs,
      ),
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(
          dimension: AppSizes.listAvatar,
          child: Icon(
            icon,
            size: AppSizes.iconSmall,
            color: colors.onPrimaryContainer,
          ),
        ),
      ),
      title: Text(title),
      subtitle: Text(hint),
      onTap: onTap,
    );
  }
}

/// "Chat mit Person starten": searches the university Nextcloud's address
/// book and opens (or creates) the one-to-one chat.
Future<void> showPersonSearch(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) => _PersonSearch(outer: context),
    );

class _PersonSearch extends ConsumerStatefulWidget {
  const _PersonSearch({required this.outer});

  final BuildContext outer;

  @override
  ConsumerState<_PersonSearch> createState() => _PersonSearchState();
}

class _PersonSearchState extends ConsumerState<_PersonSearch> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  List<TalkUserSuggestion> _results = const <TalkUserSuggestion>[];
  bool _searched = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final List<TalkUserSuggestion> found = await ref
            .read(communityGroupServiceProvider)
            .searchUsers(value);
        if (!mounted) return;
        final String? self = ref
            .read(talkAccountControllerProvider)
            .value
            ?.userId;
        setState(() {
          _results = <TalkUserSuggestion>[
            for (final TalkUserSuggestion u in found)
              if (u.id != self) u,
          ];
          _searched = value.trim().length >= 2;
          _error = null;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() => _error = communityFailureMessage(context.l10n, error));
      }
    });
  }

  Future<void> _start(TalkUserSuggestion user) async {
    setState(() => _busy = true);
    try {
      final TalkRoom room = await ref
          .read(talkRoomsControllerProvider.notifier)
          .startDirectChat(user.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (widget.outer.mounted) {
        unawaited(widget.outer.push(AppRoutes.communityChat(room.token)));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = communityFailureMessage(context.l10n, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final String? error = _error;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(l10n.chatsStartDirect, style: text.titleLarge),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _search,
            enabled: !_busy,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: l10n.chatsPersonSearch,
              prefixIcon: const Icon(AppIcons.person_search_outlined),
            ),
            onChanged: _onChanged,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            l10n.chatsPersonHint,
            style: text.bodySmall?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(error),
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.md),
              child: LinearProgressIndicator(),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.4,
            ),
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                if (_searched && _results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.md,
                    ),
                    child: Text(l10n.chatsPersonNoResults),
                  ),
                for (final TalkUserSuggestion user in _results)
                  Semantics(
                    button: true,
                    label: l10n.chatsPersonStart(user.label),
                    excludeSemantics: true,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(AppIcons.person_outline),
                      title: Text(user.label),
                      trailing: const Icon(AppIcons.chevron_right),
                      onTap: _busy ? null : () => _start(user),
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

/// The group directory as its own page behind "+".
class CommunityDirectoryScreen extends StatelessWidget {
  const CommunityDirectoryScreen({super.key});

  @override
  Widget build(BuildContext context) => ScreenScaffold(
    title: context.l10n.chatsDirectoryTitle,
    body: const CommunityDirectoryView(),
  );
}
