// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
import 'contact_card.dart';
import 'contact_card_providers.dart';
import 'contact_card_store.dart';
import 'contact_card_widgets.dart';
import 'contact_preview_screen.dart';

class ContactCollectionScreen extends ConsumerStatefulWidget {
  const ContactCollectionScreen({super.key, required this.onScan});

  final VoidCallback onScan;

  @override
  ConsumerState<ContactCollectionScreen> createState() =>
      _ContactCollectionScreenState();
}

enum _CategoryFilter { all, uncategorized }

class _ContactCollectionScreenState
    extends ConsumerState<ContactCollectionScreen> {
  final _search = TextEditingController();
  String _query = '';
  Object _filter = _CategoryFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final contacts = ref.watch(savedContactsProvider);
    ref.listen(savedContactsProvider, (_, next) {
      final current = _filter;
      if (next.asData?.value case final cards?
          when current is String &&
              !contactCategories(cards)
                  .any((category) => category.toLowerCase() == current)) {
        setState(() => _filter = _CategoryFilter.all);
      }
    });
    return ScreenScaffold(
      title: l10n.contactSaved,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contactContentWidth),
          child: ContactBody(
            children: contacts.when(
              data: (cards) => cards.isEmpty
                  ? _emptyCollection(context)
                  : _collection(context, cards),
              error: (_, _) => [
                ContactStatus(l10n.contactStorageFailed),
                OutlinedButton(
                  onPressed: () => ref.invalidate(savedContactsProvider),
                  child: Text(l10n.actionRetry),
                ),
              ],
              loading: () => [const LinearProgressIndicator()],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _collection(BuildContext context, List<SavedContact> cards) {
    final l10n = context.l10n;
    final categories = contactCategories(cards);
    final sort = ref.watch(contactSortProvider);
    final matches = sortContacts(
      cards.where((card) => card.matches(_query) && _inCategory(card)),
      sort,
      label: (card) => contactCardLabel(l10n, card.card),
    );
    final selectedCategory = switch (_filter) {
      _CategoryFilter.uncategorized => l10n.contactUncategorized,
      final String key =>
        categories
            .where((category) => category.toLowerCase() == key)
            .firstOrNull,
      _ => null,
    };
    return [
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _search,
              maxLines: 1,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                labelText: l10n.contactSearchCards,
                prefixIcon: const Icon(AppIcons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                        tooltip: l10n.contactClearSearch,
                        icon: const Icon(AppIcons.close),
                      ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          _SortMenu(
            selection: sort,
            onSelected: (choice) =>
                ref.read(contactSortProvider.notifier).choose(choice),
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.sm),
            _CategoryMenu(
              categories: categories,
              selection: _filter,
              onSelected: (filter) => setState(() => _filter = filter),
            ),
          ],
        ],
      ),
      if (matches.isEmpty)
        ContactStatus(l10n.contactNoMatchingCards)
      else
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              ContactStatus(l10n.contactSavedCount(matches.length)),
              if (selectedCategory != null) _CategoryLabel(selectedCategory),
            ],
          ),
        ),
      for (final saved in matches)
        _SavedContactTile(key: ValueKey(saved.id), saved: saved),
    ];
  }

  bool _inCategory(SavedContact card) => switch (_filter) {
    _CategoryFilter.uncategorized => card.category == null,
    final String category => card.category?.toLowerCase() == category,
    _ => true,
  };

  List<Widget> _emptyCollection(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return [
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                AppIcons.style_outlined,
                color: theme.colorScheme.primary,
                size: AppSizes.illustrationIcon,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.contactCollectionEmpty,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(l10n.contactCollectionEmptyBody),
            ],
          ),
        ),
      ),
      FilledButton.icon(
        onPressed: widget.onScan,
        icon: const Icon(AppIcons.qr_code_scanner),
        label: Text(l10n.contactScan),
      ),
    ];
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.selection, required this.onSelected});

  final ContactSort selection;
  final ValueChanged<ContactSort> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<ContactSort>(
      initialValue: selection,
      tooltip: l10n.contactSortCards,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final sort in ContactSort.values)
          CheckedPopupMenuItem(
            value: sort,
            checked: selection == sort,
            child: Text(switch (sort) {
              ContactSort.newest => l10n.contactSortNewest,
              ContactSort.oldest => l10n.contactSortOldest,
              ContactSort.nameAscending => l10n.contactSortNameAscending,
              ContactSort.nameDescending => l10n.contactSortNameDescending,
            }),
          ),
      ],
      icon: const Icon(AppIcons.sort_ascending),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSizes.minTouchTarget),
        foregroundColor: colors.onSurface,
        backgroundColor: colors.surface,
        side: BorderSide(color: colors.outlineVariant),
      ),
    );
  }
}

class _CategoryMenu extends StatelessWidget {
  const _CategoryMenu({
    required this.categories,
    required this.selection,
    required this.onSelected,
  });

  final List<String> categories;
  final Object selection;
  final ValueChanged<Object> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final choices = <Object, String>{
      _CategoryFilter.all: l10n.contactAllCategories,
      _CategoryFilter.uncategorized: l10n.contactUncategorized,
      for (final category in categories) category.toLowerCase(): category,
    };
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<Object>(
      initialValue: selection,
      tooltip: l10n.contactFilterCategories,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final entry in choices.entries)
          CheckedPopupMenuItem(
            value: entry.key,
            checked: selection == entry.key,
            child: Text(entry.value),
          ),
      ],
      icon: const Icon(AppIcons.filter_list),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSizes.minTouchTarget),
        foregroundColor: colors.onSurface,
        backgroundColor: selection == _CategoryFilter.all
            ? colors.surface
            : colors.primaryContainer,
        side: BorderSide(color: colors.outlineVariant),
      ),
    );
  }
}

class _CategoryLabel extends StatelessWidget {
  const _CategoryLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: Theme.of(context).colorScheme.primary),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  );
}

class _SavedContactTile extends ConsumerWidget {
  const _SavedContactTile({super.key, required this.saved});

  final SavedContact saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final name = contactCardLabel(l10n, saved.card);
    final study = saved.card.fields[ContactField.study];
    final details = <Widget>[
      if (study != null && study != name)
        Text(study, maxLines: 2, overflow: TextOverflow.ellipsis),
      if (saved.category case final category?) _CategoryLabel(category),
    ];
    final picture = ref
        .watch(savedContactPictureProvider(saved.id))
        .asData
        ?.value;
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          PositionedDirectional(
            top: 0,
            bottom: 0,
            start: 0,
            width: AppSizes.beam,
            child: ColoredBox(color: colors.primary),
          ),
          ListTile(
            contentPadding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.lg,
              0,
              AppSpacing.md,
              0,
            ),
            minTileHeight: AppSizes.minTouchTarget + AppSpacing.md,
            minVerticalPadding: AppSpacing.sm,
            leading: ContactPortrait(picture: picture, name: name),
            title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: details.isEmpty
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: details,
                  ),
            trailing: const Icon(AppIcons.chevron_right),
            onTap: () => _openSavedContact(context, saved),
          ),
        ],
      ),
    );
  }
}

Future<void> _openSavedContact(BuildContext context, SavedContact saved) =>
    pushContactPage<void>(
      context,
      ContactPreviewScreen(
        card: saved.card,
        savedId: saved.id,
        category: saved.category,
      ),
    );
