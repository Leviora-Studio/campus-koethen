// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/links/safe_link_launcher.dart';
import '../../../core/network/json.dart';
import '../../../core/site/campus_site.dart';

/// The course list of the university sports programme, as delivered by
/// `GET /v1/sports` (docs/sports.md §6).
///
/// The app never talks to anny itself. It only opens the finished booking
/// links the Campus API delivers, and only in the external browser.

/// What kind of entry an offer is.
enum SportsOfferKind {
  course('course'),
  action('action'),
  info('info');

  const SportsOfferKind(this.key);

  final String key;

  static SportsOfferKind? fromKey(Object? value) {
    for (final SportsOfferKind kind in values) {
      if (kind.key == value) return kind;
    }
    return null;
  }
}

/// The card a course needs.
enum SportsCardKind {
  flex('flex'),
  gym('gym'),
  special('special'),
  none('none');

  const SportsCardKind(this.key);

  final String key;

  static SportsCardKind? fromKey(Object? value) {
    for (final SportsCardKind card in values) {
      if (card.key == value) return card;
    }
    return null;
  }
}

/// Who may take part.
enum SportsAudience { all, staff }

/// The card products, in the order the screen lists them.
enum SportsCardProductType {
  gym('gym'),
  flex('flex'),
  special('special');

  const SportsCardProductType(this.key);

  final String key;

  static SportsCardProductType? fromKey(Object? value) {
    for (final SportsCardProductType type in values) {
      if (type.key == value) return type;
    }
    return null;
  }
}

final RegExp _decimal = RegExp(r'^\d{1,6}(\.\d{1,2})?$');

/// A plain decimal string, or `null`. Never a float: prices arrive as text.
String? _price(Object? value) {
  final String? text = asString(value);
  return text != null && _decimal.hasMatch(text) ? text : null;
}

/// An HTTPS link, or `null`. The launcher refuses everything else anyway.
String? _httpsLink(Object? value) {
  final String? url = asString(value);
  if (url == null || !url.startsWith('https://')) return null;
  return SafeLinkLauncher.isAllowed(url) ? url : null;
}

class SportsCardProduct {
  const SportsCardProduct({
    required this.type,
    required this.name,
    this.priceStudents,
    this.priceStaff,
    this.bookingUrl,
  });

  final SportsCardProductType type;

  /// German source text, e.g. "GYM-CARD - WiSe26/27".
  final String name;
  final String? priceStudents;
  final String? priceStaff;
  final String? bookingUrl;

  static SportsCardProduct? fromJson(Object? json) {
    final Map<String, dynamic>? map = asJsonMap(json);
    if (map == null) return null;
    final SportsCardProductType? type = SportsCardProductType.fromKey(
      map['type'],
    );
    final String? name = asString(map['name']);
    if (type == null || name == null) return null;
    return SportsCardProduct(
      type: type,
      name: name,
      priceStudents: _price(map['priceStudents']),
      priceStaff: _price(map['priceStaff']),
      bookingUrl: _httpsLink(map['bookingUrl']),
    );
  }
}

class SportsOffer {
  const SportsOffer({
    required this.id,
    required this.name,
    required this.kind,
    this.site,
    this.card,
    this.audience = SportsAudience.all,
    this.priceStudents,
    this.priceStaff,
    this.bookingUrl,
  });

  final String id;

  /// German source text; never machine-translated.
  final String name;
  final SportsOfferKind kind;

  /// `null` means: across sites.
  final CampusSite? site;

  /// `null` for actions and info entries.
  final SportsCardKind? card;
  final SportsAudience audience;

  /// SPECIAL fees, decimal strings.
  final String? priceStudents;
  final String? priceStaff;
  final String? bookingUrl;

  bool get staffOnly => audience == SportsAudience.staff;

  static SportsOffer? fromJson(Object? json) {
    final Map<String, dynamic>? map = asJsonMap(json);
    if (map == null) return null;
    final String? id = asString(map['id']);
    final String? name = asString(map['name']);
    final SportsOfferKind? kind = SportsOfferKind.fromKey(map['kind']);
    if (id == null || name == null || kind == null) return null;
    return SportsOffer(
      id: id,
      name: name,
      kind: kind,
      site: CampusSite.fromStorage(asString(map['site'])),
      card: kind == SportsOfferKind.course
          ? SportsCardKind.fromKey(map['card'])
          : null,
      audience: map['audience'] == 'staff'
          ? SportsAudience.staff
          : SportsAudience.all,
      priceStudents: _price(map['priceStudents']),
      priceStaff: _price(map['priceStaff']),
      bookingUrl: _httpsLink(map['bookingUrl']),
    );
  }
}

class SportsCatalog {
  const SportsCatalog({required this.cards, required this.offers});

  final List<SportsCardProduct> cards;
  final List<SportsOffer> offers;

  /// Parses the `data` object. Throws [FormatException] when it is not a
  /// catalogue at all, so a broken response can never be cached over the
  /// last good list as "nothing there".
  static SportsCatalog fromJson(Object? json) {
    final Map<String, dynamic>? map = asJsonMap(json);
    final Object? cards = map?['cards'];
    final Object? offers = map?['offers'];
    if (cards is! List || offers is! List) {
      throw const FormatException('Malformed sports payload');
    }
    return SportsCatalog(
      cards: cards
          .map(SportsCardProduct.fromJson)
          .whereType<SportsCardProduct>()
          .toList(growable: false),
      offers: offers
          .map(SportsOffer.fromJson)
          .whereType<SportsOffer>()
          .toList(growable: false),
    );
  }
}
