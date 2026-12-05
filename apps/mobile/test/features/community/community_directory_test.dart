// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/community_directory.dart';
import 'package:campus_koethen/features/community/domain/community_flags.dart';
import 'package:campus_koethen/features/community/domain/community_tags.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:flutter_test/flutter_test.dart';

// Synthetic demo rooms modelled on the Talk documentation examples.
const CommunityVocabulary vocabulary = CommunityVocabulary(
  locations: <CommunityTagOption>[
    CommunityTagOption(slug: 'koethen', germanName: 'Köthen'),
    CommunityTagOption(slug: 'bernburg', germanName: 'Bernburg'),
  ],
  categories: <CommunityTagOption>[
    CommunityTagOption(slug: 'freizeit', germanName: 'Freizeit'),
    CommunityTagOption(slug: 'ag', germanName: 'AG'),
  ],
);

TalkRoom room(
  String token,
  String name, {
  String description = '',
  TalkRoomType type = TalkRoomType.group,
  int listable = 1,
}) => TalkRoom(
  token: token,
  type: type,
  displayName: name,
  description: description,
  listable: listable,
);

String url(String token) => 'https://cloud.hs-anhalt.de/call/$token';

List<String> names(List<CommunityDirectoryEntry> entries) =>
    entries.map((CommunityDirectoryEntry e) => e.room.displayName).toList();

void main() {
  group('join links', () {
    test('only exact Talk links of the university yield a token', () {
      expect(talkTokenFromJoinUrl(url('abcd2345')), 'abcd2345');
      expect(joinUrlForToken('abcd2345'), url('abcd2345'));
      for (final String bad in <String>[
        'http://cloud.hs-anhalt.de/call/abcd2345',
        'https://evil.example/call/abcd2345',
        'https://cloud.hs-anhalt.de/call/abcd2345/',
        'https://cloud.hs-anhalt.de/call/abcd2345?x',
        'https://cloud.hs-anhalt.de/index.php/call/abcd2345',
      ]) {
        expect(talkTokenFromJoinUrl(bad), isNull, reason: bad);
      }
    });

    test('flags map join links to tokens; hidden wins', () {
      final CommunityGroupFlags flags = CommunityGroupFlags.fromJoinUrls(
        recommended: <(String, int)>[
          (url('aaaa1111'), 2),
          (url('bbbb2222'), 1),
          ('https://evil.example/call/x', 0),
        ],
        hidden: <String>[url('bbbb2222')],
      );
      expect(flags.recommendedOrder, <String, int>{'aaaa1111': 2});
      expect(flags.hidden, <String>{'bbbb2222'});
    });
  });

  group('buildCommunityDirectory', () {
    test('merges open and own rooms by token and marks membership', () {
      final List<CommunityDirectoryEntry> entries = buildCommunityDirectory(
        listed: <TalkRoom>[
          room('aaaa1111', 'Schachclub', description: 'Standort: Köthen'),
        ],
        own: <TalkRoom>[
          room('aaaa1111', 'Schachclub', description: 'Standort: Köthen'),
          room('bbbb2222', 'Linux-AG', description: 'Standort: Bernburg'),
        ],
        flags: CommunityGroupFlags.none,
        vocabulary: vocabulary,
      );
      expect(names(entries), <String>['Linux-AG', 'Schachclub']);
      expect(entries.every((CommunityDirectoryEntry e) => e.isMember), isTrue);
    });

    test('own rooms only count if they are open group or public rooms', () {
      final List<CommunityDirectoryEntry> entries = buildCommunityDirectory(
        listed: const <TalkRoom>[],
        own: <TalkRoom>[
          room(
            'a1111111',
            'Privat',
            description: 'Standort: Köthen',
            listable: 0,
          ),
          room(
            'b2222222',
            'Einzelchat',
            description: 'Standort: Köthen',
            type: TalkRoomType.oneToOne,
          ),
          room(
            'c3333333',
            'Öffentlich',
            description: 'Standort: Köthen',
            type: TalkRoomType.public,
            listable: 2,
          ),
        ],
        flags: CommunityGroupFlags.none,
        vocabulary: vocabulary,
      );
      expect(names(entries), <String>['Öffentlich']);
    });

    test('is opt-in: only rooms with a valid location are listed', () {
      final List<CommunityDirectoryEntry> entries = buildCommunityDirectory(
        listed: <TalkRoom>[
          room(
            'a1111111',
            'Mit Standort',
            description: 'Text\n\nStandort: Alle',
          ),
          room('b2222222', 'Ohne Tags', description: 'Nur Text'),
          room('c3333333', 'Unbekannt', description: 'Standort: Atlantis'),
        ],
        own: const <TalkRoom>[],
        flags: CommunityGroupFlags.none,
        vocabulary: vocabulary,
      );
      expect(names(entries), <String>['Mit Standort']);
      expect(entries.single.tags.displayDescription, 'Text');
    });

    test('lists recommended rooms first by sortOrder, even without tags', () {
      final List<CommunityDirectoryEntry> entries = buildCommunityDirectory(
        listed: <TalkRoom>[
          room('a1111111', 'Zebra', description: 'Standort: Köthen'),
          room('b2222222', 'Student Lounge'),
          room('c3333333', 'FB6-Chat', description: 'Standort: Köthen'),
          room('d4444444', 'Alpha', description: 'Standort: Köthen'),
        ],
        own: const <TalkRoom>[],
        flags: CommunityGroupFlags(
          recommendedOrder: const <String, int>{'b2222222': 2, 'c3333333': 1},
        ),
        vocabulary: vocabulary,
      );
      expect(names(entries), <String>[
        'FB6-Chat',
        'Student Lounge',
        'Alpha',
        'Zebra',
      ]);
      expect(entries[0].isRecommended, isTrue);
      expect(entries[2].isRecommended, isFalse);
    });

    test('equal sortOrder falls back to the name', () {
      final List<CommunityDirectoryEntry> entries = buildCommunityDirectory(
        listed: <TalkRoom>[room('b2222222', 'Beta'), room('a1111111', 'alpha')],
        own: const <TalkRoom>[],
        flags: CommunityGroupFlags(
          recommendedOrder: const <String, int>{'a1111111': 0, 'b2222222': 0},
        ),
        vocabulary: vocabulary,
      );
      expect(names(entries), <String>['alpha', 'Beta']);
    });

    test('hidden rooms disappear, also when recommended or joined', () {
      final List<CommunityDirectoryEntry> entries = buildCommunityDirectory(
        listed: <TalkRoom>[
          room('a1111111', 'Spam', description: 'Standort: Köthen'),
        ],
        own: <TalkRoom>[
          room('b2222222', 'Auch weg', description: 'Standort: Köthen'),
        ],
        flags: CommunityGroupFlags(
          recommendedOrder: const <String, int>{'a1111111': 0},
          hidden: const <String>{'a1111111', 'b2222222'},
        ),
        vocabulary: vocabulary,
      );
      expect(entries, isEmpty);
    });

    test('a recommended room that is no longer open is skipped silently', () {
      final List<CommunityDirectoryEntry> entries = buildCommunityDirectory(
        listed: const <TalkRoom>[],
        own: <TalkRoom>[room('a1111111', 'Jetzt privat', listable: 0)],
        flags: CommunityGroupFlags(
          recommendedOrder: const <String, int>{'a1111111': 0, 'zzzz9999': 1},
        ),
        vocabulary: vocabulary,
      );
      expect(entries, isEmpty);
    });
  });

  group('filterCommunityDirectory', () {
    final List<CommunityDirectoryEntry> directory = buildCommunityDirectory(
      listed: <TalkRoom>[
        room(
          'a1111111',
          'Schachclub',
          description:
              'Wir spielen Schach.\n\nStandort: Köthen\nKategorie: Freizeit',
        ),
        room(
          'b2222222',
          'Linux-AG',
          description: 'Standort: Köthen, Bernburg\nKategorie: AG',
        ),
        room('c3333333', 'Überall', description: 'Für alle.\n\nStandort: Alle'),
        room(
          'd4444444',
          'Bernburger Runde',
          description: 'Standort: Bernburg\nKategorie: Freizeit',
        ),
        room(
          'e5555555',
          'Empfohlen ohne Tags',
          description: 'Offizielle Infos der Fachschaft',
        ),
        room(
          'f6666666',
          'Empfohlen Bernburg',
          description: 'Standort: Bernburg',
        ),
      ],
      own: const <TalkRoom>[],
      flags: CommunityGroupFlags(
        recommendedOrder: const <String, int>{'e5555555': 0, 'f6666666': 1},
      ),
      vocabulary: vocabulary,
    );

    List<String> filter(CommunityDirectoryFilter f) =>
        names(filterCommunityDirectory(directory, f));

    test('no filter shows everything', () {
      expect(filter(const CommunityDirectoryFilter()), hasLength(6));
    });

    test(
      'location matches the location, "Alle" and recommended without tags',
      () {
        expect(
          filter(const CommunityDirectoryFilter(locationSlug: 'koethen')),
          <String>['Empfohlen ohne Tags', 'Linux-AG', 'Schachclub', 'Überall'],
        );
      },
    );

    test(
      'category drops groups without category except recommended without tags',
      () {
        expect(
          filter(const CommunityDirectoryFilter(categorySlug: 'freizeit')),
          <String>['Empfohlen ohne Tags', 'Bernburger Runde', 'Schachclub'],
        );
      },
    );

    test('filters combine', () {
      expect(
        filter(
          const CommunityDirectoryFilter(
            locationSlug: 'bernburg',
            categorySlug: 'freizeit',
          ),
        ),
        <String>['Empfohlen ohne Tags', 'Bernburger Runde'],
      );
    });

    test('recommended only', () {
      expect(
        filter(const CommunityDirectoryFilter(recommendedOnly: true)),
        <String>['Empfohlen ohne Tags', 'Empfohlen Bernburg'],
      );
    });

    test('search covers name and displayed description, normalised', () {
      expect(filter(const CommunityDirectoryFilter(query: 'SCHACH')), <String>[
        'Schachclub',
      ]);
      expect(
        filter(const CommunityDirectoryFilter(query: 'ueberall')),
        <String>['Überall'],
      );
      expect(
        filter(const CommunityDirectoryFilter(query: 'fachschaft')),
        <String>['Empfohlen ohne Tags'],
      );
      expect(
        filter(const CommunityDirectoryFilter(query: 'linux   ag')),
        <String>['Linux-AG'],
      );
    });

    test('search never matches the hidden tag block', () {
      expect(
        filter(const CommunityDirectoryFilter(query: 'Kategorie')),
        isEmpty,
      );
    });
  });
}
