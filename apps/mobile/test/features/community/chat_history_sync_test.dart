// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/chat_history_sync.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo data only.
TalkMessage _m(int id, [String text = 'Demo']) => TalkMessage(
  id: id,
  actorId: 'demo',
  authorName: 'Demo',
  timestamp: DateTime.utc(2026, 12, 1).add(Duration(minutes: id)),
  text: text,
);

/// Talk with the messages [ids]: history pages newest first, as Talk sends
/// them. Records each request as `before/limit`.
class _Talk {
  _Talk(Iterable<int> ids)
    : chat = <TalkMessage>[for (final int i in ids) _m(i)];

  List<TalkMessage> chat;
  final List<String> requests = <String>[];

  Future<TalkChatPage> fetch({int? before, int limit = 100}) async {
    requests.add('${before ?? '-'}/$limit');
    final List<TalkMessage> older =
        chat.where((TalkMessage m) => before == null || m.id < before).toList()
          ..sort((TalkMessage a, TalkMessage b) => b.id.compareTo(a.id));
    return TalkChatPage(messages: older.take(limit).toList());
  }
}

List<int> _ids(ChatHistory h) =>
    h.messages.map((TalkMessage m) => m.id).toList();

void main() {
  group('syncChatHistory', () {
    test(
      'a first look takes the newest page; a short one is everything',
      () async {
        final _Talk talk = _Talk(<int>[for (int i = 1; i <= 30; i++) i]);
        final ChatHistory h = await syncChatHistory(
          talk.fetch,
          known: const <TalkMessage>[],
          knownComplete: false,
        );
        expect(_ids(h), <int>[for (int i = 1; i <= 30; i++) i]);
        expect(h.complete, isTrue);
        expect(talk.requests, <String>['-/100']);
      },
    );

    test(
      'news are joined to the kept history instead of replacing it',
      () async {
        // The cache used to be cut back to Talk's newest 100 on every visit.
        final _Talk talk = _Talk(<int>[for (int i = 1; i <= 500; i++) i]);
        final ChatHistory h = await syncChatHistory(
          talk.fetch,
          known: <TalkMessage>[for (int i = 1; i <= 450; i++) _m(i)],
          knownComplete: true,
        );
        expect(_ids(h), <int>[for (int i = 1; i <= 500; i++) i]);
        expect(h.complete, isTrue);
        expect(talk.requests, <String>['-/100']);
      },
    );

    test('a chat far behind is loaded back to the kept history', () async {
      final _Talk talk = _Talk(<int>[for (int i = 1; i <= 700; i++) i]);
      final ChatHistory h = await syncChatHistory(
        talk.fetch,
        known: <TalkMessage>[for (int i = 1; i <= 50; i++) _m(i)],
        knownComplete: true,
      );
      expect(_ids(h), <int>[for (int i = 1; i <= 700; i++) i]);
      expect(h.complete, isTrue);
      expect(talk.requests, <String>['-/100', '601/200', '401/200', '201/200']);
    });

    test(
      'a chat too far behind starts over from the newest messages',
      () async {
        final int newest =
            kChatFirstPageSize + kChatNewsMaxPages * kChatHistoryPageSize + 500;
        final _Talk talk = _Talk(<int>[for (int i = 1; i <= newest; i++) i]);
        final ChatHistory h = await syncChatHistory(
          talk.fetch,
          known: <TalkMessage>[for (int i = 1; i <= 10; i++) _m(i)],
          knownComplete: true,
        );
        expect(talk.requests, hasLength(kChatNewsMaxPages));
        expect(_ids(h).first, greaterThan(10));
        expect(_ids(h).last, newest);
        expect(h.complete, isFalse);
      },
    );

    test('kept messages Talk no longer has are dropped', () async {
      // The newest messages reach the chat's start without the kept ones.
      final _Talk talk = _Talk(<int>[for (int i = 401; i <= 450; i++) i]);
      final ChatHistory h = await syncChatHistory(
        talk.fetch,
        known: <TalkMessage>[for (int i = 201; i <= 300; i++) _m(i)],
        knownComplete: false,
      );
      expect(_ids(h), <int>[for (int i = 401; i <= 450; i++) i]);
      expect(h.complete, isTrue);
    });

    test('an empty answer keeps the history as it is', () async {
      final _Talk talk = _Talk(const <int>[]);
      final List<TalkMessage> known = <TalkMessage>[_m(1), _m(2)];
      final ChatHistory h = await syncChatHistory(
        talk.fetch,
        known: known,
        knownComplete: false,
        knownCommonRead: 2,
      );
      expect(_ids(h), <int>[1, 2]);
      expect(h.complete, isFalse);
      expect(h.lastCommonRead, 2);
    });

    test('an edit of a kept message arrives with the news', () async {
      Future<TalkChatPage> fetch({int? before, int limit = 100}) async =>
          TalkChatPage(
            messages: <TalkMessage>[for (int i = 22; i <= 121; i++) _m(i)],
            updates: <TalkMessage>[_m(1, 'bearbeitet')],
          );
      final ChatHistory h = await syncChatHistory(
        fetch,
        known: <TalkMessage>[for (int i = 1; i <= 120; i++) _m(i)],
        knownComplete: true,
      );
      expect(_ids(h), <int>[for (int i = 1; i <= 121; i++) i]);
      expect(h.messages.first.text, 'bearbeitet');
      expect(h.complete, isTrue);
    });

    test('keeps known history and stops looping when pages carry no advancing cursor', () async {
      int calls = 0;
      Future<TalkChatPage> fetch({int? before, int limit = 100}) async {
        calls++;
        // Full page of only system updates with no lastGiven/messages.
        return TalkChatPage(
          messages: const <TalkMessage>[],
          updates: <TalkMessage>[_m(1, 'bearbeitet')],
          entryCount: limit,
        );
      }

      final ChatHistory h = await syncChatHistory(
        fetch,
        known: <TalkMessage>[_m(1), _m(2)],
        knownComplete: true,
      );
      expect(calls, 1);
      expect(_ids(h), <int>[1, 2]);
      expect(h.messages.first.text, 'bearbeitet');
      expect(h.complete, isTrue);
    });

    test(
      'stops looping when a server repeats a non-decreasing cursor',
      () async {
        int calls = 0;
        Future<TalkChatPage> fetch({int? before, int limit = 100}) async {
          calls++;
          return TalkChatPage(
            messages: <TalkMessage>[_m(500)],
            entryCount: limit,
            lastGiven: 500,
          );
        }

        final ChatHistory h = await syncChatHistory(
          fetch,
          known: <TalkMessage>[_m(1)],
          knownComplete: true,
        );
        expect(calls, 2);
        expect(_ids(h), <int>[500]);
      },
    );
  });

  group('loadOlderChatHistory', () {
    test('loads older pages until the chat begins', () async {
      final _Talk talk = _Talk(<int>[for (int i = 1; i <= 450; i++) i]);
      final ChatHistory h = await loadOlderChatHistory(
        talk.fetch,
        known: <TalkMessage>[for (int i = 351; i <= 450; i++) _m(i)],
        maxPages: 5,
      );
      expect(_ids(h), <int>[for (int i = 1; i <= 450; i++) i]);
      expect(h.complete, isTrue);
      expect(talk.requests, <String>['351/200', '151/200']);
    });

    test('stops after the pages it may load', () async {
      final _Talk talk = _Talk(<int>[for (int i = 1; i <= 1000; i++) i]);
      final ChatHistory h = await loadOlderChatHistory(
        talk.fetch,
        known: <TalkMessage>[_m(1000)],
        maxPages: 2,
      );
      expect(h.messages, hasLength(401));
      expect(h.complete, isFalse);
    });
  });
}
