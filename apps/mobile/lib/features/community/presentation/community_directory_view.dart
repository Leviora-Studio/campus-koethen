// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../domain/community_directory.dart';
import '../domain/community_tags.dart';
import 'community_messages.dart';
import 'community_widgets.dart';

/// § 7.1 "Gruppe hinzufügen": open groups with local filters and search.
class CommunityDirectoryView extends ConsumerWidget {
  const CommunityDirectoryView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<CommunityDirectoryData> data = ref.watch(
      communityDirectoryProvider,
    );
    return data.when(
      skipLoadingOnRefresh: true,
      loading: () => const LoadingView(),
      error: (Object error, StackTrace _) => EmptyView(
        icon: AppIcons.error_outline,
        message: communityFailureMessage(context.l10n, error),
        action: FilledButton.icon(
          onPressed: () => ref.invalidate(communityDirectoryProvider),
          icon: const Icon(AppIcons.refresh),
          label: Text(context.l10n.actionRetry),
        ),
      ),
      data: (CommunityDirectoryData value) => _DirectoryList(data: value),
    );
  }
}

class _DirectoryList extends ConsumerWidget {
  const _DirectoryList({required this.data});

  final CommunityDirectoryData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final CommunityDirectoryFilter raw = ref.watch(
      communityDirectoryFilterProvider,
    );
    // A preferred location Strapi does not (or no longer) list falls back
    // to "Alle Standorte" instead of an empty list.
    final CommunityDirectoryFilter filter = raw.copyWith(
      locationSlug: () =>
          raw.locationSlug != null &&
              data.vocabulary.locationBySlug(raw.locationSlug!) != null
          ? raw.locationSlug
          : null,
      categorySlug: () =>
          raw.categorySlug != null &&
              data.vocabulary.categoryBySlug(raw.categorySlug!) != null
          ? raw.categorySlug
          : null,
    );
    void update(CommunityDirectoryFilter next) =>
        ref.read(communityDirectoryFilterProvider.notifier).update(next);
    final List<CommunityDirectoryEntry> visible = filterCommunityDirectory(
      data.entries,
      filter,
    );
    final List<CommunityDirectoryEntry> recommended = <CommunityDirectoryEntry>[
      for (final CommunityDirectoryEntry e in visible)
        if (e.isRecommended) e,
    ];
    final List<CommunityDirectoryEntry> others = <CommunityDirectoryEntry>[
      for (final CommunityDirectoryEntry e in visible)
        if (!e.isRecommended) e,
    ];

    return RefreshIndicator(
      onRefresh: () => ref.refresh(communityDirectoryProvider.future),
      child: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.metrics.screenPadding,
              AppSpacing.lg,
              context.metrics.screenPadding,
              AppSpacing.sm,
            ),
            child: _SearchField(
              initial: filter.query,
              onChanged: (String q) => update(filter.copyWith(query: q)),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.metrics.screenPadding,
            ),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              children: <Widget>[
                _Dropdown(
                  label: l10n.campusLocationFilter,
                  value: filter.locationSlug,
                  allLabel: l10n.campusAllLocations,
                  options: <(String, String)>[
                    for (final CommunityTagOption o
                        in data.vocabulary.locations)
                      (o.slug, o.germanName),
                  ],
                  onChanged: (String? slug) =>
                      update(filter.copyWith(locationSlug: () => slug)),
                ),
                _Dropdown(
                  label: l10n.communityCategoryFilter,
                  value: filter.categorySlug,
                  allLabel: l10n.communityAllCategories,
                  options: <(String, String)>[
                    for (final CommunityTagOption o
                        in data.vocabulary.categories)
                      (o.slug, communityCategoryLabel(context, o)),
                  ],
                  onChanged: (String? slug) =>
                      update(filter.copyWith(categorySlug: () => slug)),
                ),
                FilterChip(
                  label: Text(l10n.communityRecommendedOnly),
                  selected: filter.recommendedOnly,
                  onSelected: (bool on) =>
                      update(filter.copyWith(recommendedOnly: on)),
                ),
              ],
            ),
          ),
          if (recommended.isNotEmpty) ...<Widget>[
            SectionHeader(label: l10n.communityRecommended),
            for (final CommunityDirectoryEntry e in recommended)
              _EntryTile(entry: e, vocabulary: data.vocabulary),
          ],
          if (others.isNotEmpty) ...<Widget>[
            SectionHeader(label: l10n.communitySectionGroups),
            for (final CommunityDirectoryEntry e in others)
              _EntryTile(entry: e, vocabulary: data.vocabulary),
          ],
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Text(
                l10n.communityDirectoryEmpty,
                textAlign: TextAlign.center,
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.metrics.screenPadding,
              vertical: AppSpacing.lg,
            ),
            child: OutlinedButton.icon(
              onPressed: () => context.push(AppRoutes.communityCreate),
              icon: const Icon(AppIcons.add),
              label: Text(l10n.communityCreateGroup),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatefulWidget {
  const _SearchField({required this.initial, required this.onChanged});

  final String initial;
  final ValueChanged<String> onChanged;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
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
    return TextField(
      controller: _controller,
      autocorrect: false,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        labelText: l10n.communitySearch,
        prefixIcon: const Icon(AppIcons.search),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: l10n.communityClearSearch,
                icon: const Icon(AppIcons.clear),
                onPressed: () {
                  _controller.clear();
                  widget.onChanged('');
                  setState(() {});
                },
              ),
      ),
      onChanged: (String value) {
        widget.onChanged(value);
        setState(() {});
      },
    );
  }
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.allLabel,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final String allLabel;
  final List<(String, String)> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 160, maxWidth: 320),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            isDense: true,
            value: value ?? '',
            items: <DropdownMenuItem<String>>[
              DropdownMenuItem<String>(value: '', child: Text(allLabel)),
              for (final (String slug, String name) in options)
                DropdownMenuItem<String>(value: slug, child: Text(name)),
            ],
            onChanged: (String? v) =>
                onChanged(v == null || v.isEmpty ? null : v),
          ),
        ),
      ),
    );
  }
}

class _EntryTile extends ConsumerWidget {
  const _EntryTile({required this.entry, required this.vocabulary});

  final CommunityDirectoryEntry entry;
  final CommunityVocabulary vocabulary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final String summary = communityTagSummary(context, entry.tags, vocabulary);
    return ListTile(
      minTileHeight: AppSizes.minTouchTarget,
      leading: Icon(AppIcons.groups_outlined, color: colors.textSecondary),
      title: Text(entry.room.displayName),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (summary.isNotEmpty) Text(summary),
          if (entry.isRecommended || entry.isMember)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (entry.isRecommended) const CommunityRecommendedBadge(),
                  if (entry.isMember) const CommunityMemberLabel(),
                ],
              ),
            ),
        ],
      ),
      onTap: () => showCommunityGroupSheet(context, entry, vocabulary),
    );
  }
}

/// Details of one directory entry with join / open chat / report.
Future<void> showCommunityGroupSheet(
  BuildContext context,
  CommunityDirectoryEntry entry,
  CommunityVocabulary vocabulary,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (BuildContext sheetContext) =>
      _GroupSheet(entry: entry, vocabulary: vocabulary, outer: context),
);

class _GroupSheet extends ConsumerStatefulWidget {
  const _GroupSheet({
    required this.entry,
    required this.vocabulary,
    required this.outer,
  });

  final CommunityDirectoryEntry entry;
  final CommunityVocabulary vocabulary;
  final BuildContext outer;

  @override
  ConsumerState<_GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends ConsumerState<_GroupSheet> {
  bool _busy = false;

  Future<void> _join() async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(widget.outer);
    final GoRouter router = GoRouter.of(widget.outer);
    setState(() => _busy = true);
    try {
      await ref
          .read(communityGroupServiceProvider)
          .join(widget.entry.room.token);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.communityJoined(widget.entry.room.displayName)),
        ),
      );
      router.push(AppRoutes.communityChat(widget.entry.room.token));
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final CommunityDirectoryEntry entry = widget.entry;
    final String summary = communityTagSummary(
      context,
      entry.tags,
      widget.vocabulary,
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          context.metrics.screenPadding,
          0,
          context.metrics.screenPadding,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(entry.room.displayName, style: text.titleLarge),
            ),
            if (summary.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(summary, style: text.bodyMedium),
            ],
            if (entry.isRecommended || entry.isMember) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  if (entry.isRecommended) const CommunityRecommendedBadge(),
                  if (entry.isMember) const CommunityMemberLabel(),
                ],
              ),
            ],
            if (entry.tags.displayDescription.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(entry.tags.displayDescription, style: text.bodyLarge),
            ],
            const SizedBox(height: AppSpacing.lg),
            if (entry.isMember)
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  GoRouter.of(widget.outer)
                      .push(AppRoutes.communityChat(entry.room.token));
                },
                icon: const Icon(AppIcons.forum_outlined),
                label: Text(l10n.communityOpenChat),
              )
            else
              FilledButton.icon(
                onPressed: _busy ? null : _join,
                icon: _busy
                    ? const SizedBox.square(
                        dimension: AppSizes.iconSmall,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(AppIcons.add),
                label: Text(l10n.communityJoin),
              ),
            const SizedBox(height: AppSpacing.sm),
            TextButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                showCommunityReportDialog(widget.outer, entry.room);
              },
              icon: const Icon(AppIcons.report_outlined),
              label: Text(l10n.communityReport),
            ),
          ],
        ),
      ),
    );
  }
}
