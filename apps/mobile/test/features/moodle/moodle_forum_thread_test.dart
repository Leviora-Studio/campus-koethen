// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/moodle/domain/moodle_forum.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_failure.dart';
import 'package:flutter_test/flutter_test.dart';

MoodleForumPost post(int id, [int? parent]) => MoodleForumPost(
  id: id,
  parentId: parent,
  subject: 'Demo $id',
  html: '',
  author: null,
  created: null,
);

void main() {
  test(
    'groups replies under their parents and preserves inaccessible-parent posts',
    () {
      final result = buildForumThread([
        post(1),
        post(2, 1),
        post(3, 2),
        post(4, 1),
        post(5, 999),
      ]);
      expect(result.map((e) => e.post.id), [1, 2, 3, 4, 5]);
      expect(result.map((e) => e.depth), [0, 1, 2, 1, 0]);
    },
  );

  test('rejects cyclic parent references', () {
    expect(
      () => buildForumThread([post(1, 2), post(2, 1)]),
      throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
    );
  });
}
