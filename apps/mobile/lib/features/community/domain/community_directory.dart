// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'community_flags.dart';
import 'community_tags.dart';
import 'talk_room.dart';

/// One group in the directory (`docs/community-groups.md` § 7.1).
@immutable
class CommunityDirectoryEntry {
  const CommunityDirectoryEntry({
    required this.room,
    required this.tags,
    required this.isMember,
    this.recommendedOrder,
  });

  final TalkRoom room;
  final CommunityTags tags;
  final bool isMember;

  /// Non-null for a recommended group.
  final int? recommendedOrder;

  bool get isRecommended => recommendedOrder != null;

  @override
  bool operator ==(Object other) =>
      other is CommunityDirectoryEntry &&
      other.room == room &&
      other.tags == tags &&
      other.isMember == isMember &&
      other.recommendedOrder == recommendedOrder;

  @override
  int get hashCode => Object.hash(room, tags, isMember, recommendedOrder);
}

/// Local filters of the directory. `null` means "all".
@immutable
class CommunityDirectoryFilter {
  const CommunityDirectoryFilter({
    this.locationSlug,
    this.categorySlug,
    this.recommendedOnly = false,
    this.query = '',
  });

  final String? locationSlug;
  final String? categorySlug;
  final bool recommendedOnly;
  final String query;

  CommunityDirectoryFilter copyWith({
    String? Function()? locationSlug,
    String? Function()? categorySlug,
    bool? recommendedOnly,
    String? query,
  }) => CommunityDirectoryFilter(
    locationSlug: locationSlug == null ? this.locationSlug : locationSlug(),
    categorySlug: categorySlug == null ? this.categorySlug : categorySlug(),
    recommendedOnly: recommendedOnly ?? this.recommendedOnly,
    query: query ?? this.query,
  );

  @override
  bool operator ==(Object other) =>
      other is CommunityDirectoryFilter &&
      other.locationSlug == locationSlug &&
      other.categorySlug == categorySlug &&
      other.recommendedOnly == recommendedOnly &&
      other.query == query;

  @override
  int get hashCode =>
      Object.hash(locationSlug, categorySlug, recommendedOnly, query);
}

/// Assembles the directory from Talk and the Campus API (§ 7.1, steps 2–5).
///
/// 2. Candidates are the open rooms plus the own group/public rooms with
///    `listable ≥ 1`, merged by token; own ones are "already a member".
/// 3. A candidate is listed with a valid location or as recommended.
/// 4. Hidden ones are removed.
/// 5. Recommended first by `sortOrder`, then name; the rest by name.
List<CommunityDirectoryEntry> buildCommunityDirectory({
  required List<TalkRoom> listed,
  required List<TalkRoom> own,
  required CommunityGroupFlags flags,
  required CommunityVocabulary vocabulary,
}) {
  final Map<String, (TalkRoom, bool)> candidates = <String, (TalkRoom, bool)>{};
  for (final TalkRoom room in listed) {
    if (room.type.isGroupLike) candidates[room.token] = (room, false);
  }
  for (final TalkRoom room in own) {
    if (room.type.isGroupLike && room.isListed) {
      candidates[room.token] = (room, true);
    }
  }
  final List<CommunityDirectoryEntry> entries = <CommunityDirectoryEntry>[];
  for (final (TalkRoom room, bool isMember) in candidates.values) {
    if (flags.isHidden(room.token)) continue;
    final CommunityTags tags = parseCommunityDescription(
      room.description,
      vocabulary,
    );
    final int? order = flags.isRecommended(room.token)
        ? flags.recommendedOrder[room.token]
        : null;
    if (order == null && !tags.hasValidLocation) continue;
    entries.add(
      CommunityDirectoryEntry(
        room: room,
        tags: tags,
        isMember: isMember,
        recommendedOrder: order,
      ),
    );
  }
  entries.sort(_compare);
  return List<CommunityDirectoryEntry>.unmodifiable(entries);
}

int _compare(CommunityDirectoryEntry a, CommunityDirectoryEntry b) {
  if (a.isRecommended != b.isRecommended) return a.isRecommended ? -1 : 1;
  if (a.isRecommended) {
    final int byOrder = a.recommendedOrder!.compareTo(b.recommendedOrder!);
    if (byOrder != 0) return byOrder;
  }
  final int byName = normalizeCommunityTerm(a.room.displayName)
      .compareTo(normalizeCommunityTerm(b.room.displayName));
  return byName != 0 ? byName : a.room.token.compareTo(b.room.token);
}

/// Applies the local filters (§ 7.1, "Filter").
///
/// A recommended group without any location restriction (no tag block, or no
/// valid location in it) matches every location; one without a tag block also
/// matches every category.
List<CommunityDirectoryEntry> filterCommunityDirectory(
  List<CommunityDirectoryEntry> entries,
  CommunityDirectoryFilter filter,
) {
  final List<String> terms = normalizeCommunityTerm(filter.query)
      .split(' ')
      .where((String t) => t.isNotEmpty)
      .toList();
  return <CommunityDirectoryEntry>[
    for (final CommunityDirectoryEntry entry in entries)
      if (_matches(entry, filter, terms)) entry,
  ];
}

bool _matches(
  CommunityDirectoryEntry entry,
  CommunityDirectoryFilter filter,
  List<String> terms,
) {
  if (filter.recommendedOnly && !entry.isRecommended) return false;
  final CommunityTags tags = entry.tags;
  final String? location = filter.locationSlug;
  if (location != null &&
      !tags.allLocations &&
      !tags.locationSlugs.contains(location) &&
      !(entry.isRecommended && !tags.hasValidLocation)) {
    return false;
  }
  final String? category = filter.categorySlug;
  if (category != null &&
      !tags.categorySlugs.contains(category) &&
      !(entry.isRecommended && !tags.hasTagBlock)) {
    return false;
  }
  if (terms.isEmpty) return true;
  final String haystack = normalizeCommunityTerm(
    '${entry.room.displayName}\n${tags.displayDescription}',
  );
  final String compact = haystack.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
  return terms.every(
    (String term) => haystack.contains(term) || compact.contains(term),
  );
}
