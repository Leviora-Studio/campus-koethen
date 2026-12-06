// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/site/campus_site.dart';
import 'package:campus_koethen/features/sports/data/sports_models.dart';
import 'package:campus_koethen/features/sports/domain/sports_listing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sports_fixture.dart';

void main() {
  final SportsCatalog catalog = SportsCatalog.fromJson(sportsPayload());

  List<String> names(Iterable<SportsOffer> offers) =>
      offers.map((SportsOffer offer) => offer.name).toList();

  List<CampusSite?> groupSites(SportsListing listing) =>
      listing.courseGroups.map((SportsSiteGroup group) => group.site).toList();

  group('the site order', () {
    test('puts the own site first', () {
      expect(sportsSiteOrder(CampusSite.dessau), <CampusSite>[
        CampusSite.dessau,
        CampusSite.koethen,
        CampusSite.bernburg,
      ]);
    });

    test('starts with Köthen when no site was chosen', () {
      expect(sportsSiteOrder(null), <CampusSite>[
        CampusSite.koethen,
        CampusSite.bernburg,
        CampusSite.dessau,
      ]);
    });
  });

  group('the course list', () {
    test('groups courses by site, own site first, across sites last', () {
      final SportsListing listing = buildSportsListing(
        catalog,
        preferredSite: CampusSite.bernburg,
      );

      expect(groupSites(listing), <CampusSite?>[
        CampusSite.bernburg,
        CampusSite.koethen,
        CampusSite.dessau,
        null,
      ]);
    });

    test('uses Köthen first without a chosen site', () {
      final SportsListing listing = buildSportsListing(catalog);

      expect(groupSites(listing).first, CampusSite.koethen);
    });

    test('hides nothing: every course and info entry is listed once', () {
      final SportsListing listing = buildSportsListing(
        catalog,
        preferredSite: CampusSite.dessau,
      );
      final List<SportsOffer> listed = listing.courseGroups
          .expand((SportsSiteGroup group) => group.offers)
          .toList();

      expect(listed, hasLength(8));
      expect(listed.toSet(), hasLength(8));
    });

    test('lists info entries among the courses of their site', () {
      final SportsListing listing = buildSportsListing(catalog);
      final SportsSiteGroup bernburg = listing.courseGroups.firstWhere(
        (SportsSiteGroup group) => group.site == CampusSite.bernburg,
      );

      expect(names(bernburg.offers), <String>[
        'Badminton Bernburg',
        'Kegelbahn Bernburg',
      ]);
    });

    test('keeps entries without a site in their own group', () {
      final SportsListing listing = buildSportsListing(catalog);

      expect(names(listing.courseGroups.last.offers), <String>[
        'Campus Care - Projekt „Bewegt Studieren“',
      ]);
    });

    test('sorts by name inside a group', () {
      final SportsListing listing = buildSportsListing(catalog);

      expect(names(listing.courseGroups.first.offers), <String>[
        'Bogenschießen Köthen',
        'Learn to swim (for adults in English) Köthen',
        'Pausenexpress Köthen',
        'Volleyball Köthen',
      ]);
    });

    test('drops empty groups', () {
      final SportsListing listing = buildSportsListing(
        SportsCatalog.fromJson(<String, dynamic>{
          'cards': <Object>[],
          'offers': <Object>[(sportsPayload()['offers'] as List<Object>)[0]],
        }),
      );

      expect(groupSites(listing), <CampusSite?>[CampusSite.bernburg]);
    });
  });

  group('the site filter', () {
    test('shows one site and keeps the entries across sites', () {
      final SportsListing listing = buildSportsListing(
        catalog,
        filter: CampusSite.dessau,
      );

      expect(groupSites(listing), <CampusSite?>[CampusSite.dessau, null]);
      expect(names(listing.actions), <String>[
        'Darm-Vital-Check in Dessau 16.12.2026',
      ]);
    });

    test('shows everything without a filter', () {
      final SportsListing listing = buildSportsListing(catalog);

      expect(listing.courseGroups, hasLength(4));
      expect(listing.actions, hasLength(2));
    });
  });

  group('the actions', () {
    test('form their own section, own site first', () {
      final SportsListing listing = buildSportsListing(
        catalog,
        preferredSite: CampusSite.dessau,
      );

      expect(names(listing.actions), <String>[
        'Darm-Vital-Check in Dessau 16.12.2026',
        'Darm-Vital-Check in Köthen 14.12.2026',
      ]);
      expect(
        listing.courseGroups
            .expand((SportsSiteGroup group) => group.offers)
            .where((SportsOffer offer) => offer.kind == SportsOfferKind.action),
        isEmpty,
      );
    });
  });

  group('the cards', () {
    test('are listed GYM, FLEX, SPECIAL', () {
      final SportsListing listing = buildSportsListing(catalog);

      expect(
        listing.cards.map((SportsCardProduct card) => card.type),
        <SportsCardProductType>[
          SportsCardProductType.gym,
          SportsCardProductType.flex,
          SportsCardProductType.special,
        ],
      );
    });
  });

  test('is empty when nothing came back', () {
    expect(
      buildSportsListing(
        SportsCatalog.fromJson(<String, dynamic>{
          'cards': <Object>[],
          'offers': <Object>[],
        }),
      ).isEmpty,
      isTrue,
    );
    expect(buildSportsListing(catalog).isEmpty, isFalse);
  });
}
