// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/presentation/talk_chat_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _typed(String text, {int? cursor}) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: cursor ?? text.length),
);

void main() {
  test('replaces the query the cursor stands in', () {
    final TextEditingValue? next = insertTalkMention(
      _typed('Hallo @de'),
      'demo',
    );

    expect(next!.text, 'Hallo @"demo" ');
    expect(next.selection.baseOffset, next.text.length);
  });

  test('keeps what follows the cursor', () {
    final TextEditingValue? next = insertTalkMention(
      _typed('@de danke', cursor: 3),
      'demo',
    );

    expect(next!.text, '@"demo"  danke');
    expect(next.selection.baseOffset, '@"demo" '.length);
  });

  test('a suggestion that outlived its query changes nothing', () {
    // The text was cleared, or the field lost its cursor, before the tap on
    // the suggestion arrived. `substring(0, -1)` threw a RangeError here.
    expect(insertTalkMention(_typed('ohne Zeichen'), 'demo'), isNull);
    expect(insertTalkMention(_typed(''), 'demo'), isNull);
    expect(
      insertTalkMention(const TextEditingValue(text: 'Hallo @de'), 'demo'),
      isNull,
      reason: 'no cursor',
    );
  });
}
