// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/chat_message_search.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo data only.
TalkMessage _m(
  int id,
  String text, {
  TalkMessageKind kind = TalkMessageKind.comment,
}) => TalkMessage(
  id: id,
  actorId: 'demo',
  authorName: 'Demo',
  timestamp: DateTime.utc(2026, 12, 1).add(Duration(hours: id)),
  text: text,
  kind: kind,
);

void main() {
  final Map<String, List<ChatSearchEntry>> chats =
      <String, List<ChatSearchEntry>>{
        'demoaaa1': chatSearchEntries(<TalkMessage>[
          _m(1, 'Treffen in der Mensa'),
          _m(2, 'Demo hat die Gruppe erstellt', kind: TalkMessageKind.system),
          _m(3, 'Gelöschte Nachricht', kind: TalkMessageKind.deleted),
        ]),
        'demobbb1': chatSearchEntries(<TalkMessage>[
          _m(4, 'Mensa morgen? Ich bin um 12 Uhr da'),
          _m(5, 'Prüfung in Raum 101'),
        ]),
      };

  test('finds messages in every chat, newest first', () {
    final List<ChatMessageHit> hits = searchChatMessages(chats, 'mensa');
    expect(hits.map((ChatMessageHit h) => h.entry.id), <int>[4, 1]);
    expect(hits.first.token, 'demobbb1');
  });

  test('every word must match, in any order', () {
    expect(searchChatMessages(chats, 'uhr mensa').map((h) => h.entry.id), <int>[
      4,
    ]);
  });

  test('ignores case, accents and umlaut dots', () {
    expect(searchChatMessages(chats, 'PRUFUNG').map((h) => h.entry.id), <int>[
      5,
    ]);
  });

  test("leaves out Talk's own notes and deleted messages", () {
    expect(searchChatMessages(chats, 'erstellt'), isEmpty);
    expect(searchChatMessages(chats, 'gelöscht'), isEmpty);
  });

  test('needs at least two characters', () {
    expect(searchChatMessages(chats, 'm'), isEmpty);
  });

  test('a snippet starts shortly before the match', () {
    const String long =
        'Das ist eine lange Demo-Nachricht mit vielen Wörtern vorweg, und '
        'erst hier kommt der Brunnen.';
    final String snippet = chatSearchSnippet(long, 'brunnen');
    expect(snippet, startsWith('…'));
    expect(snippet, contains('Brunnen'));
    expect(snippet.length, lessThan(long.length));
    expect(chatSearchSnippet('Kurz: Brunnen', 'brunnen'), 'Kurz: Brunnen');
  });
}
