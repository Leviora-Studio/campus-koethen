// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/application/talk_chat_controller.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo data only.

TalkSharedFile _file(String name) =>
    TalkSharedFile(name: name, path: 'Talk/$name', mediaType: 'image/jpeg');

void main() {
  test('keeps values until the budget is reached, least recent first', () {
    final TalkMediaMemory memory = TalkMediaMemory(budgetBytes: 10);
    memory
      ..put(_file('a.jpg'), 'A', 4)
      ..put(_file('b.jpg'), 'B', 4);
    // Using "a" makes "b" the oldest.
    expect(memory.get<String>(_file('a.jpg')), 'A');
    memory.put(_file('c.jpg'), 'C', 4);
    expect(memory.get<String>(_file('b.jpg')), isNull);
    expect(memory.get<String>(_file('a.jpg')), 'A');
    expect(memory.get<String>(_file('c.jpg')), 'C');
  });

  test('a value larger than the whole budget is not kept', () {
    final TalkMediaMemory memory = TalkMediaMemory(budgetBytes: 10);
    memory.put(_file('big.jpg'), 'X', 11);
    expect(memory.get<String>(_file('big.jpg')), isNull);
  });
}
