// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_motion.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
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

class _ContactCollectionScreenState
    extends ConsumerState<ContactCollectionScreen> {
  final _pages = PageController(viewportFraction: .9);
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _turnTo(int index) {
    final motion = context.motion;
    if (motion.reduced || MediaQuery.accessibleNavigationOf(context)) {
      _pages.jumpToPage(index);
      return;
    }
    _pages.animateToPage(index, duration: motion.medium, curve: motion.curve);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final contacts = ref.watch(savedContactsProvider);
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
                  : _deck(context, cards),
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

  List<Widget> _deck(BuildContext context, List<SavedContact> cards) {
    final l10n = context.l10n;
    final current = _index.clamp(0, cards.length - 1);
    return [
      SizedBox(
        height: ContactCardFace.compactHeight(context),
        child: PageView.builder(
          controller: _pages,
          itemCount: cards.length,
          onPageChanged: (index) => setState(() => _index = index),
          itemBuilder: (context, index) => _SavedCardPage(
            key: ValueKey(cards[index].id),
            saved: cards[index],
            selected: index == current,
          ),
        ),
      ),
      if (cards.length > 1)
        Row(
          children: [
            IconButton.outlined(
              onPressed: current > 0 ? () => _turnTo(current - 1) : null,
              tooltip: l10n.contactPreviousCard,
              icon: const Icon(AppIcons.arrow_back),
              constraints: const BoxConstraints.tightFor(
                width: AppSizes.minTouchTarget,
                height: AppSizes.minTouchTarget,
              ),
            ),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  l10n.contactCollectionPosition(current + 1, cards.length),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
            IconButton.outlined(
              onPressed: current < cards.length - 1
                  ? () => _turnTo(current + 1)
                  : null,
              tooltip: l10n.contactNextCard,
              icon: const Icon(AppIcons.arrow_forward),
              constraints: const BoxConstraints.tightFor(
                width: AppSizes.minTouchTarget,
                height: AppSizes.minTouchTarget,
              ),
            ),
          ],
        ),
    ];
  }
}

class _SavedCardPage extends ConsumerWidget {
  const _SavedCardPage({
    super.key,
    required this.saved,
    required this.selected,
  });

  final SavedContact saved;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final picture = ref
        .watch(savedContactPictureProvider(saved.id))
        .asData
        ?.value;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: ExcludeSemantics(
        excluding: !selected,
        child: Card(
          color: colors.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            onTapHint: context.l10n.contactOpenSaved,
            child: InkWell(
              onTap: () => pushContactPage<void>(
                context,
                ContactPreviewScreen(card: saved.card, savedId: saved.id),
              ),
              child: ContactCardFace(
                card: saved.card,
                picture: picture,
                compact: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
