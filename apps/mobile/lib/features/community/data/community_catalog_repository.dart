// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cache/cache_keys.dart';
import '../../../core/cache/cache_providers.dart';
import '../../../core/cache/content_cache.dart';
import '../../../core/content/content_block.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/cached_endpoint.dart';
import '../../../core/network/campus_location.dart';
import '../../../core/network/json.dart';
import '../../../core/network/network_providers.dart';
import '../domain/community_flags.dart';
import '../domain/community_guidelines.dart';
import '../domain/community_tags.dart';

/// The public, editorial half of the community feature, read only through
/// the Campus API (`/v1/locations`, `/v1/community/*`). Nothing sent here
/// names a person, a membership or a Talk conversation: every request is a
/// plain GET without a body, the same for every user.
class CommunityCatalogRepository {
  CommunityCatalogRepository({
    required ApiClient client,
    required ContentCache cache,
  }) : _endpoint = CachedEndpoint(client: client, cache: cache);

  final CachedEndpoint _endpoint;

  /// Valid locations and categories. Categories are loaded in German (the
  /// names the app writes) and in English (further names it recognises).
  ///
  /// Throws when neither the network nor the cache can deliver them; the
  /// create and edit forms cannot validate tags without a vocabulary.
  Future<CommunityVocabulary> vocabulary() async {
    final (
      List<CampusLocation> locations,
      List<_Category> german,
      List<_Category> english,
    ) = await (
      _locations(),
      _categories('de'),
      _categories('en'),
    ).wait;
    return _combine(locations, german, english);
  }

  /// The vocabulary for a new group: the locations are required, the
  /// categories are not. A Campus API that does not serve the categories
  /// (yet) must not block creating a group — the form then simply offers no
  /// categories. Editing an existing group keeps using [vocabulary]: it must
  /// not drop category tags it cannot recognise.
  Future<CommunityVocabulary> creationVocabulary() async {
    Future<List<_Category>> orEmpty(Future<List<_Category>> load) async {
      try {
        return await load;
      } catch (_) {
        return <_Category>[];
      }
    }

    final (
      List<CampusLocation> locations,
      List<_Category> german,
      List<_Category> english,
    ) = await (
      _locations(),
      orEmpty(_categories('de')),
      orEmpty(_categories('en')),
    ).wait;
    return _combine(locations, german, english);
  }

  /// The vocabulary for reading the directory. The groups come from Talk;
  /// locations and categories only label and filter them, so each part that
  /// the Campus API cannot deliver is left empty instead of failing the whole
  /// directory — like [flags] without the editorial marks.
  ///
  /// The create and edit forms keep using [vocabulary]: they must not write
  /// tags they cannot validate.
  Future<CommunityVocabulary> directoryVocabulary() async {
    Future<List<T>> orEmpty<T>(Future<List<T>> load) async {
      try {
        return await load;
      } catch (_) {
        return <T>[];
      }
    }

    final (
      List<CampusLocation> locations,
      List<_Category> german,
      List<_Category> english,
    ) = await (
      orEmpty(_locations()),
      orEmpty(_categories('de')),
      orEmpty(_categories('en')),
    ).wait;
    return _combine(locations, german, english);
  }

  static CommunityVocabulary _combine(
    List<CampusLocation> locations,
    List<_Category> german,
    List<_Category> english,
  ) {
    final Map<String, String> englishBySlug = <String, String>{
      for (final _Category c in english) c.slug: c.name,
    };
    return CommunityVocabulary(
      locations: <CommunityTagOption>[
        for (final CampusLocation l in locations)
          CommunityTagOption(slug: l.slug, germanName: l.name),
      ],
      categories: <CommunityTagOption>[
        for (final _Category c in german)
          CommunityTagOption(
            slug: c.slug,
            germanName: c.name,
            otherNames: <String>[
              if (englishBySlug[c.slug] case final String en when en != c.name)
                en,
            ],
          ),
      ],
    );
  }

  Future<List<CampusLocation>> _locations() => _endpoint
      .load<List<CampusLocation>>(
        path: '/locations',
        cacheKey: CacheKeys.campusLocations,
        locale: 'de',
        parse: (Object? data) => <CampusLocation>[
          for (final Object? raw in asList(data)) ?CampusLocation.fromJson(raw),
        ],
      )
      .then((l) => l.value);

  Future<List<_Category>> _categories(String locale) => _endpoint
      .load<List<_Category>>(
        path: '/community/categories',
        cacheKey: CacheKeys.communityCategories(locale),
        locale: locale,
        parse: (Object? data) => <_Category>[
          for (final Object? raw in asList(data)) ?_Category.fromJson(raw),
        ],
      )
      .then((l) => l.value);

  /// Recommended and hidden groups. Without network and cache the directory
  /// still works, just without the editorial marks.
  Future<CommunityGroupFlags> flags() async {
    try {
      return (await _endpoint.load<CommunityGroupFlags>(
        path: '/community/group-flags',
        cacheKey: CacheKeys.communityGroupFlags,
        parse: _parseFlags,
      )).value;
    } catch (_) {
      return CommunityGroupFlags.none;
    }
  }

  static CommunityGroupFlags _parseFlags(Object? data) {
    final Map<String, dynamic>? map = asJsonMap(data);
    if (map == null) throw const FormatException('flags');
    return CommunityGroupFlags.fromJoinUrls(
      recommended: <(String, int)>[
        for (final Map<String, dynamic> r in asJsonMapList(map['recommended']))
          if (asString(r['joinUrl']) case final String url)
            (url, asInt(r['sortOrder']) ?? 0),
      ],
      hidden: <String>[
        for (final Map<String, dynamic> h in asJsonMapList(map['hidden']))
          ?asString(h['joinUrl']),
      ],
    );
  }

  /// The published guidelines, or null to show the built-in text — also
  /// when they cannot be loaded at all.
  Future<CommunityGuidelines?> guidelines(String locale) async {
    try {
      return (await _endpoint.load<CommunityGuidelines?>(
        path: '/community/guidelines',
        cacheKey: CacheKeys.communityGuidelines(locale),
        locale: locale,
        parse: (Object? data) {
          final Map<String, dynamic>? map = asJsonMap(data);
          final String? title = asString(map?['title']);
          if (map == null || title == null || title.trim().isEmpty) {
            return null;
          }
          final List<ContentBlock> body = ContentBlock.parse(map['body']);
          if (body.isEmpty) return null;
          return CommunityGuidelines(title: title, body: body);
        },
      )).value;
    } catch (_) {
      return null;
    }
  }
}

class _Category {
  const _Category(this.slug, this.name);

  final String slug;
  final String name;

  static _Category? fromJson(Object? json) {
    final Map<String, dynamic>? map = asJsonMap(json);
    final String? slug = asString(map?['slug']);
    final String? name = asString(map?['name']);
    if (slug == null || name == null) return null;
    return _Category(slug, name);
  }
}

final Provider<CommunityCatalogRepository> communityCatalogRepositoryProvider =
    Provider<CommunityCatalogRepository>(
      (Ref ref) => CommunityCatalogRepository(
        client: ref.watch(apiClientProvider),
        cache: ref.watch(contentCacheProvider),
      ),
    );
