// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/data/talk_parsers.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo names only.
const Map<String, Object?> _actor = <String, Object?>{
  'actor': <String, Object?>{
    'type': 'user',
    'id': 'demo-person',
    'name': 'Demo Person',
  },
};

void main() {
  _chatPages();
  test('a mention keeps its @', () {
    expect(
      renderRichText('Hallo {mention-user1}', const <String, Object?>{
        'mention-user1': <String, Object?>{
          'type': 'user',
          'id': 'demo-person',
          'name': 'Demo Person',
        },
      }),
      'Hallo @Demo Person',
    );
  });

  test('the actor of a sentence Talk writes is a name, not a mention', () {
    // A file deleted from Nextcloud turns the message into Talk's own
    // sentence in italics: "*{actor} shared a file which is no longer
    // available*". It showed up as "*@Demo Person hat eine Datei geteilt…*".
    expect(
      renderRichText(
        '*{actor} hat eine Datei geteilt, die nicht mehr vorhanden ist*',
        _actor,
      ),
      'Demo Person hat eine Datei geteilt, die nicht mehr vorhanden ist',
    );
  });

  test('asterisks a person typed stay as they are', () {
    expect(renderRichText('*wichtig*', null), '*wichtig*');
    expect(renderRichText('*nicht {actor}', _actor), '*nicht Demo Person');
  });
}

void _chatPages() {
  test('a chat answer counts every entry and notes a cleared history', () {
    final ParsedChat parsed = parseChat(<Object?>[
      <String, Object?>{
        'id': 7,
        'actorType': 'users',
        'actorId': 'demo-person',
        'actorDisplayName': 'Demo Person',
        'timestamp': 1764936000,
        'message': 'You cleared the history of the conversation',
        'messageType': 'system',
        'systemMessage': 'history_cleared',
      },
      <String, Object?>{
        'id': 8,
        'actorType': 'users',
        'actorId': 'demo-person',
        'actorDisplayName': 'Demo Person',
        'timestamp': 1764936060,
        'message': 'Demo',
        'messageType': 'comment',
        'systemMessage': '',
      },
      'kein Eintrag',
    ], selfUserId: 'demo-self');
    expect(parsed.received, 3);
    expect(parsed.clearedBefore, 7);
    expect(parsed.messages.map((m) => m.id), <int>[7, 8]);
  });
}
