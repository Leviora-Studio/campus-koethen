// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/moodle/data/moodle_forum_codec.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_content.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_forum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('encrypted-cache payload preserves thread and attachment metadata', () {
    final snapshot = MoodleForumSnapshot(
      fetchedAt: DateTime.utc(2026),
      items: [
        const MoodleForumPost(
          id: 13,
          parentId: 12,
          subject: 'Demo',
          html: '<p>Demo</p>',
          author: null,
          created: null,
          attachments: [
            MoodleFile(
              fileName: 'Demo.pdf',
              fileSize: 42,
              fileUrl:
                  'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_forum/attachment/13/Demo.pdf',
            ),
          ],
        ),
      ],
    );
    final decoded = decodeForumPosts(encodeForumPosts(snapshot));
    expect(decoded.fetchedAt.isAtSameMomentAs(snapshot.fetchedAt), isTrue);
    expect(decoded.items.single.parentId, 12);
    expect(decoded.items.single.attachments.single.fileName, 'Demo.pdf');
  });

  test('rejects a cached attachment outside Moodle', () {
    const raw =
        '{"fetchedAt":1,"items":[{"id":13,"parentId":null,"subject":"Demo","html":"Demo","author":null,"created":null,"attachments":[{"name":"demo.pdf","size":1,"url":"https://example.org/webservice/pluginfile.php/1/mod_forum/attachment/13/demo.pdf"}]}]}';
    expect(() => decodeForumPosts(raw), throwsFormatException);
  });
}
