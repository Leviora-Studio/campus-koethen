// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// A `GET /v1/sports` payload in the shape the Campus API delivers.
///
/// Course names follow the real list; prices are the published ones. Ids and
/// links are made up for the tests.
Map<String, dynamic> sportsPayload() => <String, dynamic>{
  'cards': <Object>[
    <String, dynamic>{
      'type': 'gym',
      'name': 'GYM-CARD - WiSe26/27',
      'priceStudents': '35.00',
      'priceStaff': '70.00',
      'bookingUrl': 'https://anny.co/b/book/hs-gym-card',
    },
    <String, dynamic>{
      'type': 'flex',
      'name': 'FLEX-CARD - WiSe 26/27',
      'priceStudents': '20.00',
      'priceStaff': '40.00',
      'bookingUrl': 'https://anny.co/b/book/flex-card',
    },
    <String, dynamic>{
      'type': 'special',
      'name': 'SPECIAL-CARD - WiSe 26/27 - INFO',
      'priceStudents': null,
      'priceStaff': null,
      'bookingUrl': 'https://anny.co/b/book/special-card',
    },
  ],
  'offers': <Object>[
    _offer('o1', 'Badminton Bernburg', site: 'bernburg', card: 'flex'),
    _offer(
      'o2',
      'Bogenschießen Köthen',
      site: 'koethen',
      card: 'special',
      priceStudents: '10.00',
      priceStaff: '20.00',
    ),
    _offer(
      'o3',
      'Campus Care - Projekt „Bewegt Studieren“',
      kind: 'info',
      site: null,
      card: null,
    ),
    _offer(
      'o4',
      'Darm-Vital-Check in Köthen 14.12.2026',
      kind: 'action',
      site: 'koethen',
      card: null,
    ),
    _offer(
      'o5',
      'Darm-Vital-Check in Dessau 16.12.2026',
      kind: 'action',
      site: 'dessau',
      card: null,
    ),
    _offer('o6', 'GYM Dessau', site: 'dessau', card: 'gym'),
    _offer(
      'o7',
      'Kegelbahn Bernburg',
      kind: 'info',
      site: 'bernburg',
      card: null,
    ),
    _offer(
      'o8',
      'Learn to swim (for adults in English) Köthen',
      site: 'koethen',
      card: 'special',
      priceStudents: '50.00',
    ),
    _offer(
      'o9',
      'Pausenexpress Köthen',
      site: 'koethen',
      card: 'none',
      audience: 'staff',
    ),
    _offer('o10', 'Volleyball Köthen', site: 'koethen', card: 'flex'),
  ],
};

Map<String, dynamic> _offer(
  String id,
  String name, {
  String kind = 'course',
  required String? site,
  required String? card,
  String audience = 'all',
  String? priceStudents,
  String? priceStaff,
}) => <String, dynamic>{
  'id': id,
  'name': name,
  'kind': kind,
  'site': site,
  'card': card,
  'audience': audience,
  'priceStudents': priceStudents,
  'priceStaff': priceStaff,
  'bookingUrl': 'https://anny.co/b/book/$id',
};
