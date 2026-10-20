// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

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
    required this.hasAttachments,
  });
  final int id;
  final String subject;
  final String html;
  final String? author;
  final DateTime? created;
  final bool hasAttachments;
}
