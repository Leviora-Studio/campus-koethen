// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:crypto/crypto.dart';

import '../locale/locale_mode.dart';

/// Keys of the persistent content cache.
///
/// Keys carry the locale where the cached document is locale dependent, so a
/// language switch never shows the previous language's content.
abstract final class CacheKeys {
  /// The longest selection kept readable in a key.
  ///
  /// Hive stores a key's UTF-8 length in one byte, so a key must stay within
  /// 255 bytes (see `HiveContentCache.maxKeyBytes`). A selection of slugs
  /// grows with the catalogue; past this length it is replaced by its hash.
  static const int _maxReadableSelection = 64;

  /// [slugs], sorted and joined, or `~` and their SHA-256 once that is too
  /// long. `~` never occurs in a slug, so a hash cannot pass for a selection,
  /// and it contains no `.`, so [namespaceOf] and [rangeScopeOf] still work.
  static String _selection(List<String> slugs) {
    final String joined = (List<String>.of(slugs)..sort()).join('+');
    if (utf8.encode(joined).length <= _maxReadableSelection) return joined;
    return '~${sha256.convert(utf8.encode(joined))}';
  }

  /// A filter the API reads three ways: `null` omits it (everything), an
  /// empty list sends it empty (deliberately nothing), otherwise the slugs.
  /// An omitted filter keeps the key it always had; an empty one gets `-`,
  /// which no slug selection can produce.
  static String _filter(List<String>? slugs) => switch (slugs) {
    null => '',
    [] => '-',
    final List<String> selected => _selection(selected),
  };

  /// The key [key] gives one resource in each supported locale. A resource
  /// the API says is gone is gone in every language, and so is each copy.
  static List<String> inEveryLocale(
    String Function(String locale) key,
  ) => <String>[
    for (final Locale locale in AppLocales.supported) key(locale.languageCode),
  ];

  static const String timetableRangeNamespace = 'timetable.entries';
  static const String publicCalendarRangeNamespace = 'calendars.public.events';
  static const String postEventRangeNamespace = 'posts.events';

  static String namespaceOf(String key) {
    for (final String namespace in <String>[
      timetableRangeNamespace,
      publicCalendarRangeNamespace,
      postEventRangeNamespace,
    ]) {
      if (key == namespace || key.startsWith('$namespace.')) return namespace;
    }
    final List<String> parts = key.split('.');
    return parts.take(parts.length < 2 ? parts.length : 2).join('.');
  }

  static bool isRangeNamespace(String namespace) =>
      namespace == timetableRangeNamespace ||
      namespace == publicCalendarRangeNamespace ||
      namespace == postEventRangeNamespace;

  /// Range keys always end in `from.to`; removing those bounds yields the
  /// stable locale/group/selection scope whose newest successful window must
  /// survive retention cleanup.
  static String rangeScopeOf(String key) {
    final String namespace = namespaceOf(key);
    final int bounds = namespace == postEventRangeNamespace ? 3 : 2;
    String scope = key;
    for (int index = 0; index < bounds; index++) {
      final int dot = scope.lastIndexOf('.');
      if (dot < 0) return key;
      scope = scope.substring(0, dot);
    }
    return scope;
  }

  /// Public deployment flags, including the mandatory user-test disclosure.
  static const String appEnvironment = 'environment.public.v1';

  /// Full channel list. `news.*` migrated to `posts.*` when the backend
  /// merged the News/Events domains into Posts; see [isLegacyNewsKey].
  static String postsChannels(String locale) => 'posts.channels.$locale';

  /// Full tag list.
  static String postsTags(String locale) => 'posts.tags.$locale';

  /// The most recently loaded first page of the post list, keyed by the
  /// selected channel set AND the selected tag filter, so changing either
  /// one never shows a stale list cached under the other combination. Both
  /// are filters in the sense of [_filter]: `null` is "all", empty is "none".
  static String postsFirstPage(
    String locale,
    List<String>? channels, [
    List<String>? tags,
  ]) {
    return 'posts.page1.$locale.${_filter(channels)}.tags-${_filter(tags)}';
  }

  /// One requested page of `/v1/posts/events`, keyed by the locale, the
  /// selected channel set, the page number and the server-resolved window
  /// bounds (`meta.from`/`meta.to`) — never the requested bounds, because the
  /// client sends none by default and the server may change its default
  /// window between releases. [channels] is a filter in the sense of
  /// [_filter]: `null` is "all", empty is "none".
  static String postEvents({
    required String locale,
    required List<String>? channels,
    required int page,
    required String from,
    required String to,
  }) {
    return 'posts.events.$locale.${_filter(channels)}.$from.$to.p$page';
  }

  /// Prefix every legacy `news.*` cache entry carried, from before the
  /// News → Posts rename. Used only to delete them once on cache open,
  /// never to read them back.
  static bool isLegacyNewsKey(String key) => key.startsWith('news.');

  /// Full contact area list.
  static String contactAreas(String locale) => 'contacts.areas.$locale';

  /// The contact search index: every area with its persons and rooms.
  static String contactSearchIndex(String locale) =>
      'contacts.searchIndex.$locale';

  /// A single contact area including its persons.
  static String contactArea(String locale, String slug) =>
      'contacts.area.$locale.$slug';

  /// Active campus locations from `/v1/locations` (place names, one list).
  static const String campusLocations = 'locations.list.v1';

  /// Community categories in one locale (`/v1/community/categories`).
  static String communityCategories(String locale) =>
      'community.categories.$locale';

  /// Recommended and hidden community groups (`/v1/community/group-flags`).
  static const String communityGroupFlags = 'community.flags.v1';

  /// Published community guidelines (`/v1/community/guidelines`).
  static String communityGuidelines(String locale) =>
      'community.guidelines.$locale';

  /// Canteen list.
  static String canteens(String locale) => 'canteen.list.$locale';

  /// Menu of one canteen for the cached two-week window
  /// (current + upcoming week).
  static String canteenMenu(String locale, String slug) =>
      'canteen.menu.$locale.$slug';

  /// Course list of the university sports programme (`/v1/sports`).
  static String sports(String locale) => 'sports.catalog.$locale';

  /// Cached first page of the timetable group picker.
  static String timetableGroups(String locale) => 'timetable.groups.$locale';

  /// One selected timetable group, independently available offline.
  static String timetableGroup(String locale, String groupId) =>
      'timetable.group.$locale.$groupId';

  /// Small public timetable availability response.
  static String timetableStatus(String locale) => 'timetable.status.$locale';

  /// Semester catalogues and their Campus group ids.
  static String timetablePeriods(String locale) => 'timetable.periods.$locale';

  /// Modules observed for one Campus study group.
  static String timetableModules(String locale, String groupId) =>
      'timetable.modules.$locale.$groupId';

  /// Exact lesson information choices of one Campus study group.
  static String timetableLessonInfo(String locale, String groupId) =>
      'timetable.lessonInfo.$locale.$groupId';

  /// One requested timetable range.
  ///
  /// The key carries the locale, the **Campus** group id and both range bounds,
  /// so neither a language switch, another group nor another week can ever be
  /// served from a foreign cache entry.
  static String timetableEntries({
    required String locale,
    required String groupId,
    required String from,
    required String to,
  }) => 'timetable.entries.$locale.$groupId.$from.$to';

  /// Full room catalogue of the campus map.
  ///
  /// The catalogue is small and the client searches locally, so one entry per
  /// locale is enough and the map keeps working offline after a single fetch.
  static String rooms(String locale) => 'campusmap.rooms.$locale';

  /// Full public-calendar catalogue.
  static String publicCalendars(String locale) => 'calendars.public.$locale';

  /// Aggregated events of the SELECTED public calendars for one window.
  /// The key carries the locale, the sorted selection and both bounds, so
  /// another selection, week or language is never served from a foreign entry.
  static String publicCalendarEvents({
    required String locale,
    required List<String> slugs,
    required String from,
    required String to,
  }) {
    return 'calendars.public.events.$locale.${_selection(slugs)}.$from.$to';
  }
}
