// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// Reading and writing the tag lines at the end of a Talk description
/// (`docs/community-groups.md` § 2.2).
///
/// ```text
/// Wir spielen jeden Dienstag Schach.
///
/// Standort: Köthen, Bernburg
/// Kategorie: Freizeit
/// ```
///
/// Pure Dart on purpose: no Flutter, no providers, no I/O. Talk is the only
/// source of the description; Strapi only says which values are valid.

/// One valid value of a tag line, as Strapi defines it.
@immutable
class CommunityTagOption {
  const CommunityTagOption({
    required this.slug,
    required this.germanName,
    this.otherNames = const <String>[],
  });

  /// Stable identifier, the same in every language.
  final String slug;

  /// The name the app writes into Talk. Locations are place names and have
  /// only this one; categories also carry their English name in [otherNames].
  final String germanName;

  /// Further names that are recognised but never written.
  final List<String> otherNames;

  Iterable<String> get _matchTerms =>
      <String>[slug, germanName, ...otherNames].map(normalizeCommunityTerm);

  @override
  bool operator ==(Object other) =>
      other is CommunityTagOption &&
      other.slug == slug &&
      other.germanName == germanName &&
      _listEquals(other.otherNames, otherNames);

  @override
  int get hashCode => Object.hash(slug, germanName, Object.hashAll(otherNames));
}

/// The locations and categories currently valid, in display order.
@immutable
class CommunityVocabulary {
  const CommunityVocabulary({
    this.locations = const <CommunityTagOption>[],
    this.categories = const <CommunityTagOption>[],
  });

  final List<CommunityTagOption> locations;
  final List<CommunityTagOption> categories;

  CommunityTagOption? locationBySlug(String slug) => _bySlug(locations, slug);
  CommunityTagOption? categoryBySlug(String slug) => _bySlug(categories, slug);

  static CommunityTagOption? _bySlug(
    List<CommunityTagOption> options,
    String slug,
  ) {
    for (final CommunityTagOption option in options) {
      if (option.slug == slug) return option;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is CommunityVocabulary &&
      _listEquals(other.locations, locations) &&
      _listEquals(other.categories, categories);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(locations), Object.hashAll(categories));
}

/// What the tag block of one description says.
@immutable
class CommunityTags {
  const CommunityTags({
    required this.displayDescription,
    this.hasTagBlock = false,
    this.allLocations = false,
    this.locationSlugs = const <String>{},
    this.categorySlugs = const <String>{},
  });

  static const CommunityTags empty = CommunityTags(displayDescription: '');

  /// The description without its tag block — what the app shows.
  final String displayDescription;

  /// Whether the description ends in at least one tag line, valid or not.
  final bool hasTagBlock;

  /// `Standort: Alle` — the group belongs to every location, also to those
  /// added to Strapi later.
  final bool allLocations;
  final Set<String> locationSlugs;
  final Set<String> categorySlugs;

  /// A group is only listed with a valid location (or as recommended).
  bool get hasValidLocation => allLocations || locationSlugs.isNotEmpty;

  /// The location slugs in the vocabulary's order, for stable display.
  List<String> orderedLocationSlugs(CommunityVocabulary vocabulary) => <String>[
    for (final CommunityTagOption option in vocabulary.locations)
      if (locationSlugs.contains(option.slug)) option.slug,
  ];

  /// The category slugs in the vocabulary's order.
  List<String> orderedCategorySlugs(CommunityVocabulary vocabulary) => <String>[
    for (final CommunityTagOption option in vocabulary.categories)
      if (categorySlugs.contains(option.slug)) option.slug,
  ];

  @override
  bool operator ==(Object other) =>
      other is CommunityTags &&
      other.displayDescription == displayDescription &&
      other.hasTagBlock == hasTagBlock &&
      other.allLocations == allLocations &&
      _setEquals(other.locationSlugs, locationSlugs) &&
      _setEquals(other.categorySlugs, categorySlugs);

  @override
  int get hashCode => Object.hash(
    displayDescription,
    hasTagBlock,
    allLocations,
    Object.hashAllUnordered(locationSlugs),
    Object.hashAllUnordered(categorySlugs),
  );
}

/// What a moderator chose in the form; written as German tag lines.
@immutable
class CommunityTagSelection {
  const CommunityTagSelection({
    this.allLocations = false,
    this.locationSlugs = const <String>{},
    this.categorySlugs = const <String>{},
  });

  factory CommunityTagSelection.fromTags(CommunityTags tags) =>
      CommunityTagSelection(
        allLocations: tags.allLocations,
        locationSlugs: tags.locationSlugs,
        categorySlugs: tags.categorySlugs,
      );

  final bool allLocations;
  final Set<String> locationSlugs;
  final Set<String> categorySlugs;

  bool get hasLocation => allLocations || locationSlugs.isNotEmpty;
}

enum CommunityDescriptionFailure { noLocation, tooLong }

class CommunityDescriptionException implements Exception {
  const CommunityDescriptionException(this.reason);

  final CommunityDescriptionFailure reason;

  @override
  String toString() => 'CommunityDescriptionException(${reason.name})';
}

/// Lowercase, `ä→ae`, `ö→oe`, `ü→ue`, `ß→ss`, whitespace collapsed.
String normalizeCommunityTerm(String value) {
  final StringBuffer buffer = StringBuffer();
  for (final int rune in value.toLowerCase().runes) {
    switch (rune) {
      case 0x00E4: // ä
        buffer.write('ae');
      case 0x00F6: // ö
        buffer.write('oe');
      case 0x00FC: // ü
        buffer.write('ue');
      case 0x00DF: // ß
        buffer.write('ss');
      default:
        buffer.writeCharCode(rune);
    }
  }
  return buffer.toString().trim().replaceAll(_whitespace, ' ');
}

const Set<String> _allLocationTerms = <String>{
  'alle',
  'alle standorte',
  'all',
  'all locations',
};

enum _TagKey { location, category }

final RegExp _whitespace = RegExp(r'\s+');
final RegExp _tagLine = RegExp(
  r'^\s*(standort|location|kategorie|category)\s*:(.*)$',
  caseSensitive: false,
);

_TagKey? _keyOf(String line) {
  final RegExpMatch? match = _tagLine.firstMatch(line);
  if (match == null) return null;
  return switch (match.group(1)!.toLowerCase()) {
    'standort' || 'location' => _TagKey.location,
    _ => _TagKey.category,
  };
}

/// Splits a description into its free text and its trailing tag lines.
({List<String> text, List<String> tagLines}) _split(String? description) {
  final List<String> lines = (description ?? '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  var end = lines.length;
  while (end > 0 && lines[end - 1].trim().isEmpty) {
    end--;
  }
  var start = end;
  while (start > 0 && _keyOf(lines[start - 1]) != null) {
    start--;
  }
  return (text: lines.sublist(0, start), tagLines: lines.sublist(start, end));
}

String _joinText(List<String> lines) {
  final String joined = lines.join('\n');
  return joined.replaceFirst(RegExp(r'\s+$'), '');
}

/// Reads the tag block of [description] against [vocabulary] (§ 2.2).
CommunityTags parseCommunityDescription(
  String? description,
  CommunityVocabulary vocabulary,
) {
  final (:List<String> text, :List<String> tagLines) = _split(description);
  final String display = _joinText(text).trimLeft().isEmpty
      ? ''
      : _joinText(text);
  if (tagLines.isEmpty) {
    return CommunityTags(displayDescription: display);
  }
  var allLocations = false;
  final Set<String> locations = <String>{};
  final Set<String> categories = <String>{};
  for (final String line in tagLines) {
    final _TagKey key = _keyOf(line)!;
    final String values = _tagLine.firstMatch(line)!.group(2)!;
    for (final String raw in values.split(',')) {
      final String term = normalizeCommunityTerm(raw);
      if (term.isEmpty) continue;
      if (key == _TagKey.location) {
        if (_allLocationTerms.contains(term)) {
          allLocations = true;
          continue;
        }
        final String? slug = _match(vocabulary.locations, term);
        if (slug != null) locations.add(slug);
      } else {
        final String? slug = _match(vocabulary.categories, term);
        if (slug != null) categories.add(slug);
      }
    }
  }
  return CommunityTags(
    displayDescription: display,
    hasTagBlock: true,
    allLocations: allLocations,
    locationSlugs: Set<String>.unmodifiable(locations),
    categorySlugs: Set<String>.unmodifiable(categories),
  );
}

String? _match(List<CommunityTagOption> options, String term) {
  for (final CommunityTagOption option in options) {
    if (option._matchTerms.contains(term)) return option.slug;
  }
  return null;
}

/// The description without its tag block, for a private group.
String stripCommunityTagBlock(String? description) =>
    _joinText(_split(description).text).trim();

/// Replaces the free text of [description] with [text] and keeps its tag
/// block exactly as it is, so editing the description never moves a group
/// in or out of the directory.
String replaceCommunityDescriptionText(String? description, String text) {
  final String block = _split(description).tagLines.join('\n');
  final String trimmed = text.trim();
  if (block.isEmpty) return trimmed;
  return trimmed.isEmpty ? block : '$trimmed\n\n$block';
}

/// Replaces (or appends) the tag block with German keys and names.
///
/// Throws [CommunityDescriptionException] when the selection names no
/// location or the result would exceed [maxLength] (the server's
/// `spreed.config.conversations.description-length`).
String writeCommunityDescription(
  String? description, {
  required CommunityTagSelection selection,
  required CommunityVocabulary vocabulary,
  required int maxLength,
}) {
  final List<String> locationNames = selection.allLocations
      ? const <String>['Alle']
      : <String>[
          for (final CommunityTagOption option in vocabulary.locations)
            if (selection.locationSlugs.contains(option.slug))
              option.germanName,
        ];
  if (locationNames.isEmpty) {
    throw const CommunityDescriptionException(
      CommunityDescriptionFailure.noLocation,
    );
  }
  final List<String> categoryNames = <String>[
    for (final CommunityTagOption option in vocabulary.categories)
      if (selection.categorySlugs.contains(option.slug)) option.germanName,
  ];
  final String block = <String>[
    'Standort: ${locationNames.join(', ')}',
    if (categoryNames.isNotEmpty) 'Kategorie: ${categoryNames.join(', ')}',
  ].join('\n');
  final String text = stripCommunityTagBlock(description);
  final String result = text.isEmpty ? block : '$text\n\n$block';
  if (result.length > maxLength) {
    throw const CommunityDescriptionException(
      CommunityDescriptionFailure.tooLong,
    );
  }
  return result;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _setEquals<T>(Set<T> a, Set<T> b) =>
    a.length == b.length && a.containsAll(b);
