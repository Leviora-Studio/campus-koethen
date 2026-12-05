// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/contact_card/contact_chat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an explicit tap reuses the room returned by Talk', () async {
    final opened = await openContactChat(
      'demo',
      readSession: () async => (userId: 'other-demo', generation: 1),
      startDirectChat: (id) async {
        expect(id, 'demo');
        return 'existing-room';
      },
    );
    expect(
      opened,
      isA<ContactChatOpened>().having(
        (room) => room.token,
        'token',
        'existing-room',
      ),
    );
  });

  test('a missing account offers login and never calls Talk', () async {
    expect(
      await openContactChat(
        'demo',
        readSession: () async => null,
        startDirectChat: (_) async => fail('Unexpected Talk call'),
      ),
      isA<ContactChatNeedsLogin>(),
    );
  });

  test('invalid IDs and the current account never reach Talk', () async {
    for (final (id, result) in [
      ('../demo', ContactChatFailure.invalid),
      ('demo', ContactChatFailure.self),
      ('DEMO', ContactChatFailure.self),
    ]) {
      expect(
        await openContactChat(
          id,
          readSession: () async => (userId: 'demo', generation: 1),
          startDirectChat: (_) async => fail('Unexpected Talk call'),
        ),
        result,
      );
    }
  });

  test('a change during chat startup never opens a stale room', () async {
    TalkContactSession session = (userId: 'demo', generation: 1);
    expect(
      await openContactChat(
        'other-demo',
        readSession: () async => session,
        startDirectChat: (_) async {
          session = (userId: 'new-demo', generation: 2);
          return 'stale-room';
        },
      ),
      ContactChatFailure.unavailable,
    );
  });

  test('sharing only reads ID from the freshly matched Talk session', () {
    const first = (userId: 'demo', generation: 0);
    const second = (userId: 'other-demo', generation: 1);
    expect(talkIdForShare(first, first), 'demo');
    expect(talkIdForShare(first, second), isNull);
    expect(talkIdForShare(first, null), isNull);
    expect(talkIdForShare(null, first), isNull);
    expect(talkIdForShare(first, (userId: 'demo', generation: 2)), isNull);
  });
}
