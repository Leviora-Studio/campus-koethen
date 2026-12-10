// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import '../../contacts/domain/contact_search.dart';
import 'talk_message.dart';

/// One searchable message of a chat, with its text prepared for matching.
@immutable
class ChatSearchEntry {
  const ChatSearchEntry({
    required this.id,
    required this.timestamp,
    required this.authorName,
    required this.text,
    required this.folded,
    this.expiresAt,
  });

  final int id;
  final DateTime timestamp;
  final String authorName;
  final String text;

  /// [text] in lower case, without accents: what a search is matched with.
  final String folded;

  /// When a disappearing message expires; never surfaced once reached.
  final DateTime? expiresAt;
}

/// A message found by a search, in the chat [token].
@immutable
class ChatMessageHit {
  const ChatMessageHit({required this.token, required this.entry});

  final String token;
  final ChatSearchEntry entry;
}

/// Lower case, without accents and umlaut dots: "Jörg" and "jorg" match.
String foldChatSearch(String value) =>
    normaliseContactTerm(value, expandUmlauts: false);

/// The messages of a chat that a search can find: what people wrote and the
/// files they shared, not Talk's own notes, deleted messages, or expired ones.
List<ChatSearchEntry> chatSearchEntries(
  List<TalkMessage> messages, {
  DateTime? now,
}) => <ChatSearchEntry>[
  for (final TalkMessage m in messages)
    if (m.kind == TalkMessageKind.comment &&
        m.text.trim().isNotEmpty &&
        (now == null || m.expiresAt == null || m.expiresAt!.isAfter(now)))
      ChatSearchEntry(
        id: m.id,
        timestamp: m.timestamp,
        authorName: m.authorName,
        text: m.text,
        folded: foldChatSearch(m.text),
        expiresAt: m.expiresAt,
      ),
];

/// The messages containing every word of [query], newest first, at most
/// [limit]. Nothing for a query shorter than two characters or past expiry.
List<ChatMessageHit> searchChatMessages(
  Map<String, List<ChatSearchEntry>> byToken,
  String query, {
  int limit = 50,
  DateTime? now,
}) {
  final List<String> words = foldChatSearch(query)
      .split(RegExp(r'\s+'))
      .where((String w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty || words.join().length < 2) return const <ChatMessageHit>[];
  final DateTime cutoff = now ?? DateTime.now();
  final List<ChatMessageHit> hits =
      <ChatMessageHit>[
        for (final MapEntry<String, List<ChatSearchEntry>> chat
            in byToken.entries)
          for (final ChatSearchEntry e in chat.value)
            if ((e.expiresAt == null || e.expiresAt!.isAfter(cutoff)) &&
                words.every(e.folded.contains))
              ChatMessageHit(token: chat.key, entry: e),
      ]..sort(
        (ChatMessageHit a, ChatMessageHit b) =>
            b.entry.timestamp.compareTo(a.entry.timestamp),
      );
  return List<ChatMessageHit>.unmodifiable(hits.take(limit));
}

/// Accent- and case-folded UTF-16 `[start, end)` match ranges in [text] for
/// every word of [query].
List<(int, int)> chatSearchMatchRanges(String text, String query) {
  final List<String> words = foldChatSearch(query)
      .split(RegExp(r'\s+'))
      .where((String w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty || text.isEmpty) return const <(int, int)>[];
  final RegExp whitespace = RegExp(r'\s');
  final StringBuffer folded = StringBuffer();
  final List<int> starts = <int>[];
  final List<int> ends = <int>[];
  int offset = 0;
  for (final int rune in text.runes) {
    final String original = String.fromCharCode(rune);
    final int nextOffset = offset + original.length;
    // `foldChatSearch` trims whitespace; keep spaces explicitly so query words
    // never match across word boundaries (e.g. "ab" matching "a b").
    final String piece = whitespace.hasMatch(original)
        ? ' '
        : foldChatSearch(original);
    for (int i = 0; i < piece.length; i++) {
      folded.writeCharCode(piece.codeUnitAt(i));
      starts.add(offset);
      ends.add(nextOffset);
    }
    offset = nextOffset;
  }
  final String hay = folded.toString();
  final List<(int, int)> ranges = <(int, int)>[];
  for (final String w in words) {
    for (int at = hay.indexOf(w); at >= 0; at = hay.indexOf(w, at + 1)) {
      ranges.add((starts[at], ends[at + w.length - 1]));
    }
  }
  return ranges;
}

/// The part of [text] to show for a hit: from a little before the first
/// matching word of [query] on, so the match is visible in two lines.
String chatSearchSnippet(String text, String query, {int lead = 24}) {
  final String flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final List<(int, int)> ranges = chatSearchMatchRanges(flat, query);
  final int at = ranges.isEmpty
      ? -1
      : ranges
            .map(((int, int) r) => r.$1)
            .reduce((int a, int b) => a < b ? a : b);
  if (at <= lead) return flat;
  int start = flat.lastIndexOf(' ', at - lead);
  start = start < 0 ? at - lead : start + 1;
  // Never slice in the middle of a UTF-16 surrogate pair (e.g. an emoji).
  if (start < flat.length) {
    final int unit = flat.codeUnitAt(start);
    if (unit >= 0xDC00 && unit <= 0xDFFF) start++;
  }
  if (start <= 0) return flat;
  return '…${flat.substring(start)}';
}
