// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'moodle_content.dart';
import 'moodle_failure.dart';

/// The endpoint returns a whole discussion without server-side pagination.
const int kMaxMoodleForumPosts = 50000;

class MoodleForumSnapshot<T> {
  const MoodleForumSnapshot({
    required this.items,
    required this.fetchedAt,
    this.isOffline = false,
  });
  final List<T> items;
  final DateTime fetchedAt;
  final bool isOffline;
}

class MoodleForumDiscussion {
  const MoodleForumDiscussion({
    required this.id,
    required this.title,
    required this.replyCount,
  });
  final int id;
  final String title;
  final int replyCount;
}

class MoodleForumPost {
  const MoodleForumPost({
    required this.id,
    required this.subject,
    required this.html,
    required this.author,
    required this.created,
    this.attachments = const [],
    this.parentId,
    this.canReply = false,
  });
  final int id;
  final String subject;
  final String html;
  final String? author;
  final DateTime? created;
  final List<MoodleFile> attachments;
  final int? parentId;
  final bool canReply;
  bool get hasAttachments => attachments.isNotEmpty;
}

class MoodleForumThreadEntry {
  const MoodleForumThreadEntry(this.post, this.depth);
  final MoodleForumPost post;
  final int depth;
}

List<MoodleForumThreadEntry> buildForumThread(List<MoodleForumPost> posts) {
  final ids = posts.map((post) => post.id).toSet();
  if (ids.length != posts.length) {
    throw const MoodleFailure(MoodleFailureKind.invalidResponse);
  }
  final children = <int, List<MoodleForumPost>>{};
  final roots = <MoodleForumPost>[];
  for (final post in posts) {
    final parent = post.parentId;
    if (parent == null || !ids.contains(parent)) {
      roots.add(post);
    } else {
      (children[parent] ??= []).add(post);
    }
  }
  final result = <MoodleForumThreadEntry>[];
  final stack = <MoodleForumThreadEntry>[
    for (final root in roots.reversed) MoodleForumThreadEntry(root, 0),
  ];
  final seen = <int>{};
  while (stack.isNotEmpty) {
    final entry = stack.removeLast();
    if (!seen.add(entry.post.id)) {
      throw const MoodleFailure(MoodleFailureKind.invalidResponse);
    }
    result.add(entry);
    for (final child
        in (children[entry.post.id] ?? <MoodleForumPost>[]).reversed) {
      stack.add(MoodleForumThreadEntry(child, entry.depth + 1));
    }
  }
  if (result.length != posts.length) {
    throw const MoodleFailure(MoodleFailureKind.invalidResponse);
  }
  return result;
}
