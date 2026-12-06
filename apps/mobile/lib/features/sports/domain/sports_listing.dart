// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';

import '../../../core/site/campus_site.dart';
import '../data/sports_models.dart';

/// How the sports screen arranges the catalogue (docs/sports.md §8).
///
/// The reader's own site comes first, the others follow, and entries without a
/// recognisable site close the list under "across sites". Nothing is hidden by
/// the site preference; only the filter chips narrow the list, and even then
/// the entries across sites stay, because they concern every site.

/// The sites in display order: the own site first. Without a choice the
/// app's default site, Köthen, leads.
List<CampusSite> sportsSiteOrder(CampusSite? preferred) {
  final CampusSite first = preferred ?? CampusSite.koethen;
  return <CampusSite>[
    first,
    ...CampusSite.values.where((CampusSite site) => site != first),
  ];
}

/// One heading of the course list. [site] is `null` for "across sites".
@immutable
class SportsSiteGroup {
  const SportsSiteGroup({required this.site, required this.offers});

  final CampusSite? site;
  final List<SportsOffer> offers;
}

@immutable
class SportsListing {
  const SportsListing({
    required this.cards,
    required this.actions,
    required this.courseGroups,
  });

  final List<SportsCardProduct> cards;
  final List<SportsOffer> actions;
  final List<SportsSiteGroup> courseGroups;

  bool get isEmpty =>
      cards.isEmpty &&
      actions.isEmpty &&
      courseGroups.every((SportsSiteGroup group) => group.offers.isEmpty);
}

int _byName(SportsOffer a, SportsOffer b) =>
    a.name.toLowerCase().compareTo(b.name.toLowerCase());

SportsListing buildSportsListing(
  SportsCatalog catalog, {
  CampusSite? preferredSite,
  CampusSite? filter,
}) {
  final List<CampusSite> order = sportsSiteOrder(preferredSite);
  bool shown(SportsOffer offer) =>
      filter == null || offer.site == null || offer.site == filter;

  int siteRank(CampusSite? site) =>
      site == null ? order.length : order.indexOf(site);

  final List<SportsOffer> actions =
      catalog.offers
          .where(
            (SportsOffer offer) =>
                offer.kind == SportsOfferKind.action && shown(offer),
          )
          .toList()
        ..sort((SportsOffer a, SportsOffer b) {
          final int bySite = siteRank(a.site).compareTo(siteRank(b.site));
          return bySite != 0 ? bySite : _byName(a, b);
        });

  final List<SportsOffer> listed = catalog.offers
      .where(
        (SportsOffer offer) =>
            offer.kind != SportsOfferKind.action && shown(offer),
      )
      .toList();

  final List<SportsSiteGroup> groups = <SportsSiteGroup>[
    for (final CampusSite? site in <CampusSite?>[...order, null])
      SportsSiteGroup(
        site: site,
        offers: listed.where((SportsOffer offer) => offer.site == site).toList()
          ..sort(_byName),
      ),
  ].where((SportsSiteGroup group) => group.offers.isNotEmpty).toList();

  final List<SportsCardProduct> cards =
      List<SportsCardProduct>.of(catalog.cards)..sort(
        (SportsCardProduct a, SportsCardProduct b) =>
            a.type.index.compareTo(b.type.index),
      );

  return SportsListing(
    cards: List<SportsCardProduct>.unmodifiable(cards),
    actions: List<SportsOffer>.unmodifiable(actions),
    courseGroups: List<SportsSiteGroup>.unmodifiable(groups),
  );
}
