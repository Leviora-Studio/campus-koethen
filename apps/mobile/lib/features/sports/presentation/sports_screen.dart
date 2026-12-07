// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_modules.dart';
import '../../../core/links/safe_link_launcher.dart';
import '../../../core/locale/formatters.dart';
import '../../../core/network/loaded.dart';
import '../../../core/prefs/settings_controller.dart';
import '../../../core/site/campus_site.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/offline_notice.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../core/widgets/translation_fallback_notice.dart';
import '../../../l10n/l10n.dart';
import '../application/sports_providers.dart';
import '../data/sports_models.dart';
import '../domain/sports_listing.dart';

/// The public overview page of university sports on anny.
///
/// Fixed in docs/sports.md §8. The only way out of the app is a deliberate tap
/// that opens anny in the external browser; nothing here talks to anny itself.
const String sportsOverviewUrl = 'https://anny.co/b/hochschulsport';

/// The university sports course list, read from the Campus API.
class SportsScreen extends ConsumerWidget {
  const SportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<Loaded<SportsCatalog>> catalog = ref.watch(
      sportsCatalogProvider,
    );

    return ScreenScaffold(
      eyebrow: ModuleCategory.campus.label(l10n),
      title: l10n.sportsTitle,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(sportsCatalogProvider);
          await ref.read(sportsCatalogProvider.future);
        },
        child: switch (catalog) {
          AsyncLoading<Loaded<SportsCatalog>>() when !catalog.hasValue =>
            const LoadingView(),
          AsyncError<Loaded<SportsCatalog>>(:final Object error) => EmptyView(
            icon: AppIcons.error_outline,
            message: ErrorView.messageFor(l10n, error),
            action: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: () => ref.invalidate(sportsCatalogProvider),
                  icon: const Icon(AppIcons.refresh),
                  label: Text(l10n.actionRetry),
                ),
                const SizedBox(height: AppSpacing.sm),
                const _AnnyOverviewButton(),
              ],
            ),
          ),
          _ => _SportsList(loaded: catalog.requireValue),
        },
      ),
    );
  }
}

class _SportsList extends ConsumerWidget {
  const _SportsList({required this.loaded});

  final Loaded<SportsCatalog> loaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final CampusSite? preferred = ref.watch(
      settingsProvider.select((AppSettings s) => s.campusSite),
    );
    final CampusSite? filter = ref.watch(sportsSiteFilterProvider);

    // Emptiness is a property of the catalogue, not of the chosen chip: a site
    // without courses is an ordinary answer, not the "nothing at all" state.
    if (buildSportsListing(loaded.value).isEmpty) {
      return EmptyView(
        icon: AppIcons.directions_run,
        title: l10n.sportsEmptyTitle,
        message: l10n.sportsEmptyMessage,
        action: const _AnnyOverviewButton(),
      );
    }

    final SportsListing listing = buildSportsListing(
      loaded.value,
      preferredSite: preferred,
      filter: filter,
    );
    final TextTheme text = Theme.of(context).textTheme;
    final bool noCourses = listing.courseGroups.isEmpty;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.all(context.metrics.screenPadding),
      children: <Widget>[
        if (loaded.fromCache) ...<Widget>[
          OfflineNotice(cachedAt: loaded.cachedAt),
          const SizedBox(height: AppSpacing.md),
        ],
        if (loaded.meta.translationFallback) ...<Widget>[
          const TranslationFallbackNotice(),
          const SizedBox(height: AppSpacing.md),
        ],
        if (loaded.meta.dataStale) ...<Widget>[
          StatusBanner(
            tone: StatusTone.warning,
            icon: AppIcons.update_disabled_outlined,
            title: l10n.sportsStaleTitle,
            message: l10n.sportsStaleMessage,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Text(l10n.sportsIntro, style: text.bodyMedium),
        if (listing.cards.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          _Section(label: l10n.sportsCardsSection),
          for (final SportsCardProduct card in listing.cards)
            _CardProductTile(card: card),
        ],
        const SizedBox(height: AppSpacing.lg),
        _SiteChips(selected: filter),
        if (listing.actions.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          _Section(label: l10n.sportsActionsSection),
          for (final SportsOffer action in listing.actions)
            _OfferTile(offer: action, showSite: true),
        ],
        const SizedBox(height: AppSpacing.lg),
        _Section(label: l10n.sportsCoursesSection),
        if (noCourses)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Text(l10n.sportsNoCoursesForSite, style: text.bodyMedium),
          ),
        for (final SportsSiteGroup group in listing.courseGroups) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.md,
              bottom: AppSpacing.xs,
            ),
            child: Semantics(
              header: true,
              child: Text(
                group.site?.label(l10n) ?? l10n.sportsAcrossSites,
                style: text.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
          for (final SportsOffer offer in group.offers)
            _OfferTile(offer: offer, showSite: false),
        ],
      ],
    );
  }
}

/// A [SectionHeader] flush with the cards below it.
///
/// The list already insets everything by the screen padding; the header's own
/// horizontal inset would indent the heading a second time.
class _Section extends StatelessWidget {
  const _Section({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => SectionHeader(
    label: label,
    padding: EdgeInsets.only(
      top: context.metrics.sectionGap,
      bottom: AppSpacing.sm,
    ),
  );
}

/// "All / Köthen / Bernburg / Dessau", preselected on "All".
class _SiteChips extends ConsumerWidget {
  const _SiteChips({required this.selected});

  final CampusSite? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final SportsSiteFilterController filter = ref.read(
      sportsSiteFilterProvider.notifier,
    );

    Widget chip(CampusSite? site, String label) => ChoiceChip(
      label: Text(label),
      selected: selected == site,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onSelected: (_) => filter.select(site),
    );

    return Semantics(
      container: true,
      label: l10n.sportsFilterLabel,
      child: Wrap(
        spacing: AppSpacing.sm,
        children: <Widget>[
          chip(null, l10n.sportsFilterAll),
          for (final CampusSite site in CampusSite.values)
            chip(site, site.label(l10n)),
        ],
      ),
    );
  }
}

/// GYM-CARD and FLEX-CARD with both prices; SPECIAL-CARD as an info link.
class _CardProductTile extends StatelessWidget {
  const _CardProductTile({required this.card});

  final SportsCardProduct card;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String detail = card.type == SportsCardProductType.special
        ? l10n.sportsFeePerCourse
        : _prices(context, card.priceStudents, card.priceStaff);

    return _LinkTile(
      url: card.bookingUrl,
      title: card.name,
      lines: <_Line>[
        if (detail.isNotEmpty) _Line(AppIcons.credit_card_outlined, detail),
      ],
    );
  }
}

/// One course, info entry or one-off event.
class _OfferTile extends StatelessWidget {
  const _OfferTile({required this.offer, required this.showSite});

  final SportsOffer offer;
  final bool showSite;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final _Line? card = _cardLine(context, offer);

    return _LinkTile(
      url: offer.bookingUrl,
      title: offer.name,
      lines: <_Line>[
        if (showSite && offer.site != null)
          _Line(AppIcons.place_outlined, offer.site!.label(l10n)),
        ?card,
        if (offer.staffOnly) _Line(AppIcons.work_outline, l10n.sportsStaffOnly),
      ],
    );
  }

  static _Line? _cardLine(BuildContext context, SportsOffer offer) {
    final AppLocalizations l10n = context.l10n;
    if (offer.kind == SportsOfferKind.action) return null;
    if (offer.kind == SportsOfferKind.info) {
      return _Line(AppIcons.info_outline, l10n.sportsInfoOnAnny);
    }
    return switch (offer.card) {
      SportsCardKind.flex => _Line(
        AppIcons.credit_card_outlined,
        l10n.sportsCardFlex,
      ),
      SportsCardKind.gym => _Line(AppIcons.fitness_center, l10n.sportsCardGym),
      SportsCardKind.special => _Line(
        AppIcons.credit_card_outlined,
        _special(context, offer),
      ),
      SportsCardKind.none => _Line(
        AppIcons.directions_run,
        l10n.sportsCardNone,
      ),
      null => _Line(AppIcons.info_outline, l10n.sportsInfoOnAnny),
    };
  }

  static String _special(BuildContext context, SportsOffer offer) {
    final AppLocalizations l10n = context.l10n;
    final String prices = _prices(
      context,
      offer.priceStudents,
      offer.priceStaff,
    );
    return prices.isEmpty
        ? l10n.sportsCardSpecial
        : '${l10n.sportsCardSpecialShort} · $prices';
  }
}

/// "Studierende 10 € · Mitarbeitende 20 €"; a missing price is left out.
String _prices(BuildContext context, String? students, String? staff) {
  final AppLocalizations l10n = context.l10n;
  final String locale = Localizations.localeOf(context).languageCode;
  String? money(String? amount) => amount == null
      ? null
      : MoneyFormatter.format(
          // Whole euros read as "10 €", not "10,00 €".
          amount: amount.endsWith('.00')
              ? amount.substring(0, amount.length - 3)
              : amount,
          currencyCode: 'EUR',
          locale: locale,
        );
  final String? forStudents = money(students);
  final String? forStaff = money(staff);
  return <String>[
    if (forStudents != null) l10n.sportsPriceStudents(forStudents),
    if (forStaff != null) l10n.sportsPriceStaff(forStaff),
  ].join(' · ');
}

class _Line {
  const _Line(this.icon, this.text);

  final IconData icon;
  final String text;
}

/// A tappable row that opens [url] in the external browser.
///
/// Read to a screen reader as one button: the name, every line of detail,
/// and a hint that anny opens outside the app.
class _LinkTile extends ConsumerWidget {
  const _LinkTile({
    required this.url,
    required this.title,
    required this.lines,
  });

  final String? url;
  final String title;
  final List<_Line> lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final VoidCallback? onTap = url == null
        ? null
        : () => _open(context, ref, url!);

    return Semantics(
      button: onTap != null,
      label: <String>[
        title,
        for (final _Line line in lines) line.text,
      ].join(', '),
      hint: onTap == null ? null : l10n.sportsOpensOnAnny,
      onTap: onTap,
      excludeSemantics: true,
      child: Card(
        margin: const EdgeInsets.only(top: AppSpacing.sm),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.all(context.metrics.cardPadding),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: text.titleSmall),
                        for (final _Line line in lines) ...<Widget>[
                          const SizedBox(height: AppSpacing.xs),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Icon(line.icon, size: AppSizes.iconSmall),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Text(line.text, style: text.bodySmall),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onTap != null) ...<Widget>[
                    const SizedBox(width: AppSpacing.sm),
                    const Icon(AppIcons.open_in_new, size: AppSizes.iconSmall),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens [sportsOverviewUrl]; the way out of the empty and error states.
class _AnnyOverviewButton extends ConsumerWidget {
  const _AnnyOverviewButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton.icon(
    onPressed: () => _open(context, ref, sportsOverviewUrl),
    icon: const Icon(AppIcons.open_in_new),
    label: Text(context.l10n.sportsOpenAnny),
  );
}

Future<void> _open(BuildContext context, WidgetRef ref, String url) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String failed = context.l10n.sportsOpenFailed;
  final LinkLaunchResult result = await ref
      .read(linkLauncherProvider)
      .open(url);
  if (result != LinkLaunchResult.opened) {
    messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}
