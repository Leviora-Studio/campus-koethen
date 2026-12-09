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
  });

  final int id;
  final DateTime timestamp;
  final String authorName;
  final String text;

  /// [text] in lower case, without accents: what a search is matched with.
  final String folded;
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
/// files they shared, not Talk's own notes or deleted messages.
List<ChatSearchEntry> chatSearchEntries(List<TalkMessage> messages) =>
    <ChatSearchEntry>[
      for (final TalkMessage m in messages)
        if (m.kind == TalkMessageKind.comment && m.text.trim().isNotEmpty)
          ChatSearchEntry(
            id: m.id,
            timestamp: m.timestamp,
            authorName: m.authorName,
            text: m.text,
            folded: foldChatSearch(m.text),
          ),
    ];

/// The messages containing every word of [query], newest first, at most
/// [limit]. Nothing for a query shorter than two characters.
List<ChatMessageHit> searchChatMessages(
  Map<String, List<ChatSearchEntry>> byToken,
  String query, {
  int limit = 50,
}) {
  final List<String> words = foldChatSearch(query)
      .split(RegExp(r'\s+'))
      .where((String w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty || words.join().length < 2) return const <ChatMessageHit>[];
  final List<ChatMessageHit> hits =
      <ChatMessageHit>[
        for (final MapEntry<String, List<ChatSearchEntry>> chat
            in byToken.entries)
          for (final ChatSearchEntry e in chat.value)
            if (words.every(e.folded.contains))
              ChatMessageHit(token: chat.key, entry: e),
      ]..sort(
        (ChatMessageHit a, ChatMessageHit b) =>
            b.entry.timestamp.compareTo(a.entry.timestamp),
      );
  return List<ChatMessageHit>.unmodifiable(hits.take(limit));
}

/// The part of [text] to show for a hit: from a little before the first
/// word of [query] on, so the match is visible in two lines.
String chatSearchSnippet(String text, String query, {int lead = 24}) {
  final String flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final String first = query.trim().split(RegExp(r'\s+')).first.toLowerCase();
  final int at = first.isEmpty ? -1 : flat.toLowerCase().indexOf(first);
  if (at <= lead) return flat;
  int start = flat.lastIndexOf(' ', at - lead);
  start = start < 0 ? at - lead : start + 1;
  return '…${flat.substring(start)}';
}
