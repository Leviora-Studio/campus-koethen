// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../domain/talk_message.dart';
import 'community_messages.dart';

/// § 7.4 step 4: suggest a second moderator right after creating a group.
Future<void> showCommunityModeratorSheet(BuildContext context, String token) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext _) => _ModeratorSheet(token: token),
    );

class _ModeratorSheet extends ConsumerStatefulWidget {
  const _ModeratorSheet({required this.token});

  final String token;

  @override
  ConsumerState<_ModeratorSheet> createState() => _ModeratorSheetState();
}

class _ModeratorSheetState extends ConsumerState<_ModeratorSheet> {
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
        setState(() {
          _results = found;
          _searched = value.trim().length >= 2;
          _error = null;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() => _error = communityFailureMessage(context.l10n, error));
      }
    });
  }

  Future<void> _add(TalkUserSuggestion user) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(communityGroupServiceProvider)
          .addModerator(widget.token, user.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.communityModeratorAdded(user.label))),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = communityFailureMessage(l10n, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(l10n.communityModeratorTitle, style: text.titleLarge),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(l10n.communityModeratorBody),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _search,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: l10n.communityModeratorSearch,
              prefixIcon: const Icon(AppIcons.person_search_outlined),
            ),
            onChanged: _onChanged,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(_error!),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                if (_searched && _results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(l10n.communityModeratorNoResults),
                  ),
                for (final TalkUserSuggestion user in _results)
                  ListTile(
                    leading: const Icon(AppIcons.person_outline),
                    title: Text(user.label),
                    trailing: const Icon(AppIcons.add),
                    onTap: _busy ? null : () => _add(user),
                    subtitle: Text(l10n.communityModeratorAdd(user.label)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.communityModeratorSkip),
          ),
        ],
      ),
    );
  }
}
