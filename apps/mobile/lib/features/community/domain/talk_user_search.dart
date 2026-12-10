// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../contacts/domain/contact_search.dart';
import 'talk_message.dart';

/// The searches sent to Nextcloud for what someone typed: the whole text,
/// then each word of two or more letters, longest first, three at most.
///
/// Some address books match one word at a time, so "Lisa Meier" alone finds
/// nobody stored as "Meier, Lisa". The hits are merged and ranked by
/// [rankUserSuggestions].
final RegExp _edgePunctuation = RegExp(
  r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$',
  unicode: true,
);

List<String> userSearchTerms(String query) {
  final List<String> words = query
      .trim()
      .split(RegExp(r'\s+'))
      .where((String w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return const <String>[];
  final String whole = words.join(' ');
  final List<String> parts =
      words
          .map((String w) => w.replaceAll(_edgePunctuation, ''))
          .where((String w) => w.length >= 2)
          .toSet()
          .toList()
        ..sort((String a, String b) => b.length.compareTo(a.length));
  return <String>[
    whole,
    if (words.length > 1) ...parts.where((String w) => w != whole),
  ].take(3).toList();
}

List<String> _words(String text) => normaliseContactTerm(
  text,
  expandUmlauts: false,
).split(RegExp(r'[^a-z0-9]+')).where((String w) => w.isNotEmpty).toList();

/// Orders the people Nextcloud found for [query] by how well their names
/// match: names where every searched word starts a part of the name first
/// (in any order, so "Lisa Meier" finds "Meier, Lisa"), then names
/// containing every word, then names matching some word, then everyone
/// else in Nextcloud's order.
///
/// Nextcloud's address book also matches account names and e-mail
/// addresses and sorts its hits alphabetically, so "Tom" listed a dozen
/// people before anyone called Tom. Nobody is dropped: a match on the
/// account name is still a match the person may have looked for.
List<TalkUserSuggestion> rankUserSuggestions(
  String query,
  List<TalkUserSuggestion> found,
) {
  final List<String> needles = _words(query);
  if (needles.isEmpty) return found;
  int rank(TalkUserSuggestion s) {
    final List<String> words = _words(s.label);
    final String name = words.join(' ');
    bool starts(String n) => words.any((String w) => w.startsWith(n));
    if (needles.every(starts)) return 0;
    if (needles.every(name.contains)) return 1;
    if (needles.any(starts)) return 2;
    return 3;
  }

  final List<(int, int, TalkUserSuggestion)> scored =
      <(int, int, TalkUserSuggestion)>[
        for (int i = 0; i < found.length; i++) (rank(found[i]), i, found[i]),
      ]..sort(
        ((int, int, TalkUserSuggestion) a, (int, int, TalkUserSuggestion) b) =>
            a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
      );
  return List<TalkUserSuggestion>.unmodifiable(
    scored.map(((int, int, TalkUserSuggestion) e) => e.$3),
  );
}
