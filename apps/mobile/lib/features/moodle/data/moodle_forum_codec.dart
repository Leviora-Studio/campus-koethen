// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import '../domain/moodle_content.dart';
import '../domain/moodle_forum.dart';
import '../domain/moodle_profile.dart';

String encodeForumDiscussions(
  MoodleForumSnapshot<MoodleForumDiscussion> value,
) => jsonEncode({
  'fetchedAt': value.fetchedAt.millisecondsSinceEpoch,
  'items': [
    for (final item in value.items)
      {'id': item.id, 'title': item.title, 'replies': item.replyCount},
  ],
});

MoodleForumSnapshot<MoodleForumDiscussion> decodeForumDiscussions(String raw) {
  final data = jsonDecode(raw) as Map<String, dynamic>;
  final entries = (data['items'] as List).map((raw) {
    final item = raw as Map<String, dynamic>;
    final id = item['id'] as int;
    final replies = item['replies'] as int;
    if (id <= 0 || replies < 0) throw const FormatException();
    return MoodleForumDiscussion(
      id: id,
      title: item['title'] as String,
      replyCount: replies,
    );
  }).toList();
  if (entries.length > 25 ||
      entries.map((e) => e.id).toSet().length != entries.length) {
    throw const FormatException();
  }
  return MoodleForumSnapshot(
    items: entries,
    fetchedAt: DateTime.fromMillisecondsSinceEpoch(data['fetchedAt'] as int),
  );
}

String encodeForumPosts(MoodleForumSnapshot<MoodleForumPost> value) =>
    jsonEncode({
      'fetchedAt': value.fetchedAt.millisecondsSinceEpoch,
      'items': [
        for (final post in value.items)
          {
            'id': post.id,
            'parentId': post.parentId,
            'canReply': post.canReply,
            'subject': post.subject,
            'html': post.html,
            'author': post.author,
            'created': post.created?.millisecondsSinceEpoch,
            'attachments': [
              for (final file in post.attachments)
                {
                  'name': file.fileName,
                  'url': file.fileUrl,
                  'size': file.fileSize,
                },
            ],
          },
      ],
    });

MoodleForumSnapshot<MoodleForumPost> decodeForumPosts(String raw) {
  final data = jsonDecode(raw) as Map<String, dynamic>;
  final entries = (data['items'] as List).map((raw) {
    final post = raw as Map<String, dynamic>;
    final id = post['id'] as int;
    final parent = post['parentId'] as int?;
    if (id <= 0 || (parent != null && (parent <= 0 || parent == id))) {
      throw const FormatException();
    }
    final files = (post['attachments'] as List).map((raw) {
      final file = raw as Map<String, dynamic>;
      final url = Uri.parse(file['url'] as String);
      final size = file['size'] as int;
      final name = file['name'] as String;
      final segments = url.pathSegments;
      if (!const MoodleProfile().allows(url) ||
          url.hasQuery ||
          url.hasFragment ||
          segments.length < 7 ||
          segments[0] != 'webservice' ||
          segments[1] != 'pluginfile.php' ||
          segments[3] != 'mod_forum' ||
          segments[4] != 'attachment' ||
          segments[5] != '$id' ||
          segments.last != name ||
          size < 0) {
        throw const FormatException();
      }
      return MoodleFile(
        fileName: name,
        fileUrl: url.toString(),
        fileSize: size,
      );
    }).toList();
    return MoodleForumPost(
      id: id,
      parentId: parent,
      canReply: post['canReply'] == true,
      subject: post['subject'] as String,
      html: post['html'] as String,
      author: post['author'] as String?,
      created: post['created'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(post['created'] as int),
      attachments: files,
    );
  }).toList();
  if (entries.length > kMaxMoodleForumPosts) throw const FormatException();
  buildForumThread(entries);
  return MoodleForumSnapshot(
    items: entries,
    fetchedAt: DateTime.fromMillisecondsSinceEpoch(data['fetchedAt'] as int),
  );
}
