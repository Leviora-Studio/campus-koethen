// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../domain/talk_message.dart';
import 'community_messages.dart';

/// § 7.4 step 4: suggest a second moderator right after creating a group.
///
/// [created] confirms the new group at the top of the sheet. It is not a
/// snack bar, which would lie over the sheet's buttons.
Future<void> showCommunityModeratorSheet(
  BuildContext context,
  String token, {
  String? created,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  // Keeps a sheet grown tall by search hits below the status bar.
  useSafeArea: true,
  showDragHandle: true,
  builder: (BuildContext _) => _ModeratorSheet(token: token, created: created),
);

class _ModeratorSheet extends ConsumerStatefulWidget {
  const _ModeratorSheet({required this.token, this.created});

  final String token;
  final String? created;

  @override
  ConsumerState<_ModeratorSheet> createState() => _ModeratorSheetState();
}

class _ModeratorSheetState extends ConsumerState<_ModeratorSheet> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  int _searchSeq = 0;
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
    final int seq = ++_searchSeq;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final List<TalkUserSuggestion> found = await ref
            .read(communityGroupServiceProvider)
            .searchUsers(value);
        if (!mounted || seq != _searchSeq) return;
        setState(() {
          _results = found;
          _searched = value.trim().length >= 2;
          _error = null;
        });
      } catch (error) {
        if (!mounted || seq != _searchSeq) return;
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
    // The whole sheet scrolls. A fixed column with its own capped list of
    // hits asked for more height than the keyboard leaves (with the
    // confirmation banner above it, on a small phone or with large text)
    // and overflowed. The keyboard's padding stays outside the scroll view
    // so the content shrinks to the room above it instead of scrolling
    // behind it.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(
          left: AppSpacing.lg,
          right: AppSpacing.lg,
          bottom: AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.created != null) ...<Widget>[
              StatusBanner(
                title: widget.created!,
                tone: StatusTone.positive,
                icon: AppIcons.check_circle_outline,
                liveRegion: true,
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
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
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: Text(l10n.communityModeratorSkip),
            ),
          ],
        ),
      ),
    );
  }
}
