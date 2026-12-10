// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_user_search.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo names only.
TalkUserSuggestion _s(String id, String label) =>
    TalkUserSuggestion(id: id, label: label);

void main() {
  test('names that start with the search come first', () {
    // Nextcloud also matches account names and e-mail addresses ("tom" in
    // "automation") and sorts alphabetically, so the person searched for
    // could be below people whose names have nothing to do with it.
    final List<TalkUserSuggestion> ranked = rankUserSuggestions(
      'Tom',
      <TalkUserSuggestion>[
        _s('demo1', 'Demo-Bauer, Anna'),
        _s('demo2', 'Demo_automation, Tim'),
        _s('demo3', 'Demo-Luft, Tommy'),
        _s('demo4', 'Tomsen, Demo'),
        _s('demo5', 'Demo-Atomik, Lea'),
      ],
    );
    expect(ranked.map((TalkUserSuggestion s) => s.id), <String>[
      'demo3', // a word of the name starts with "Tom"
      'demo4',
      'demo2', // the name contains it, in Nextcloud's order
      'demo5',
      'demo1', // matched elsewhere (account name, e-mail)
    ]);
  });

  test('ignores case and accents of the search', () {
    final List<TalkUserSuggestion> ranked = rankUserSuggestions(
      'jorg',
      <TalkUserSuggestion>[
        _s('demo1', 'Demo, Anna'),
        _s('demo2', 'Demo-Neubauer, Jörg'),
      ],
    );
    expect(ranked.first.id, 'demo2');
  });

  test('keeps everything Nextcloud found', () {
    final List<TalkUserSuggestion> found = <TalkUserSuggestion>[
      _s('demo1', 'Demo, Anna'),
      _s('demo2', 'Demo, Ben'),
    ];
    expect(rankUserSuggestions('xyz', found), found);
  });

  test('first and last name find a person in either order', () {
    // Names are kept as "Last, First"; people type "First Last".
    final List<TalkUserSuggestion> found = <TalkUserSuggestion>[
      _s('demo1', 'Demo-Lisa, Ben'),
      _s('demo2', 'Demofinn, Lisa Emily'),
      _s('demo3', 'Demo-Finnern, Anna'),
    ];
    for (final String query in <String>['lisa demofinn', 'Demofinn Lisa']) {
      expect(
        rankUserSuggestions(query, found).first.id,
        'demo2',
        reason: query,
      );
    }
  });

  test('a first name alone ranks the people with that first name first', () {
    final List<TalkUserSuggestion> ranked = rankUserSuggestions(
      'finn',
      <TalkUserSuggestion>[
        _s('demo1', 'Demo-Steffinna, Ben'),
        _s('demo2', 'Demo-Meier, Finn'),
      ],
    );
    expect(ranked.first.id, 'demo2');
  });

  test('asks Nextcloud for the whole search and each of its words', () {
    // Some address books only match one word at a time, so "Lisa Demofinn"
    // alone would find nobody.
    expect(userSearchTerms('  Lisa   Demofinn '), <String>[
      'Lisa Demofinn',
      'Demofinn',
      'Lisa',
    ]);
    expect(userSearchTerms('Tom'), <String>['Tom']);
    // Single letters are not worth a request; at most three requests.
    expect(userSearchTerms('a Demo b Lisa Ben'), <String>[
      'a Demo b Lisa Ben',
      'Demo',
      'Lisa',
    ]);
    // Punctuation like "Meier, Lisa" is stripped from split words so the
    // server lookup matches "Meier" instead of literal "Meier,".
    expect(userSearchTerms('Meier, Lisa'), <String>[
      'Meier, Lisa',
      'Meier',
      'Lisa',
    ]);
  });
}
