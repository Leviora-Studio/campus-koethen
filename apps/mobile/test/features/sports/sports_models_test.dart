// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/site/campus_site.dart';
import 'package:campus_koethen/features/sports/data/sports_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sports_fixture.dart';

void main() {
  group('SportsCatalog.fromJson', () {
    test('reads cards and offers', () {
      final SportsCatalog catalog = SportsCatalog.fromJson(sportsPayload());

      expect(catalog.cards, hasLength(3));
      expect(catalog.offers, hasLength(10));

      final SportsCardProduct gym = catalog.cards.first;
      expect(gym.type, SportsCardProductType.gym);
      expect(gym.priceStudents, '35.00');
      expect(gym.priceStaff, '70.00');
      expect(gym.bookingUrl, 'https://anny.co/b/book/hs-gym-card');

      final SportsOffer archery = catalog.offers.firstWhere(
        (SportsOffer offer) => offer.id == 'o2',
      );
      expect(archery.name, 'Bogenschießen Köthen');
      expect(archery.kind, SportsOfferKind.course);
      expect(archery.site, CampusSite.koethen);
      expect(archery.card, SportsCardKind.special);
      expect(archery.audience, SportsAudience.all);
      expect(archery.priceStudents, '10.00');
      expect(archery.priceStaff, '20.00');
    });

    test('keeps a missing site, card and price as absent', () {
      final SportsCatalog catalog = SportsCatalog.fromJson(sportsPayload());
      final SportsOffer care = catalog.offers.firstWhere(
        (SportsOffer offer) => offer.id == 'o3',
      );

      expect(care.kind, SportsOfferKind.info);
      expect(care.site, isNull);
      expect(care.card, isNull);
      expect(care.priceStudents, isNull);
    });

    test('reads the staff audience', () {
      final SportsCatalog catalog = SportsCatalog.fromJson(sportsPayload());
      expect(
        catalog.offers
            .firstWhere((SportsOffer offer) => offer.id == 'o9')
            .audience,
        SportsAudience.staff,
      );
    });

    test('refuses a payload that is not a catalogue', () {
      expect(() => SportsCatalog.fromJson(null), throwsFormatException);
      expect(() => SportsCatalog.fromJson(<Object>[]), throwsFormatException);
      expect(
        () => SportsCatalog.fromJson(<String, dynamic>{'cards': <Object>[]}),
        throwsFormatException,
      );
      expect(
        () => SportsCatalog.fromJson(<String, dynamic>{
          'cards': <Object>[],
          'offers': <String, dynamic>{},
        }),
        throwsFormatException,
      );
    });

    test('drops entries it cannot trust instead of guessing', () {
      final Map<String, dynamic> payload = sportsPayload();
      (payload['offers'] as List<Object>).addAll(<Object>[
        <String, dynamic>{'id': 'x1', 'name': 'Ohne Art', 'kind': 'party'},
        <String, dynamic>{'id': 'x2', 'kind': 'course'},
        <String, dynamic>{'name': 'Ohne Id', 'kind': 'course'},
        'kein Objekt',
      ]);
      (payload['cards'] as List<Object>).add(<String, dynamic>{
        'type': 'gold',
        'name': 'GOLD-CARD',
      });

      final SportsCatalog catalog = SportsCatalog.fromJson(payload);

      expect(catalog.offers, hasLength(10));
      expect(catalog.cards, hasLength(3));
    });

    test('only keeps HTTPS booking links', () {
      final Map<String, dynamic> payload = sportsPayload();
      final List<Object> offers = payload['offers'] as List<Object>;
      (offers[0] as Map<String, dynamic>)['bookingUrl'] =
          'http://anny.co/b/book/x';
      (offers[1] as Map<String, dynamic>)['bookingUrl'] = 'javascript:alert(1)';

      final SportsCatalog catalog = SportsCatalog.fromJson(payload);

      expect(catalog.offers[0].bookingUrl, isNull);
      expect(catalog.offers[1].bookingUrl, isNull);
      expect(catalog.offers[2].bookingUrl, isNotNull);
    });

    test('only keeps plain decimal prices', () {
      final Map<String, dynamic> payload = sportsPayload();
      final Map<String, dynamic> archery =
          (payload['offers'] as List<Object>)[1] as Map<String, dynamic>;
      archery['priceStudents'] = 10.5;
      archery['priceStaff'] = '1e3';

      final SportsOffer offer = SportsCatalog.fromJson(payload).offers[1];

      expect(offer.priceStudents, isNull);
      expect(offer.priceStaff, isNull);
    });

    test('ignores an unknown site rather than inventing one', () {
      final Map<String, dynamic> payload = sportsPayload();
      ((payload['offers'] as List<Object>)[0] as Map<String, dynamic>)['site'] =
          'berlin';

      expect(SportsCatalog.fromJson(payload).offers[0].site, isNull);
    });
  });
}
