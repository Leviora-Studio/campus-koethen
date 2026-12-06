// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'talk_message.dart';

/// What Talk tells about an own message being read. Talk keeps one marker
/// per chat, the newest message everyone has read ("chat-read-status"),
/// and no time or person per message.
enum ChatReadState {
  /// Talk shares no read marker here, for instance because someone keeps
  /// their read status private.
  unknown,

  /// Not everyone has read it yet.
  notYet,

  /// Everyone in the chat has read it.
  read,
}

/// The facts the message info shows, as far as Talk knows them.
@immutable
class ChatMessageInfo {
  const ChatMessageInfo({
    required this.sent,
    this.editedAt,
    this.editedBy,
    this.expiresAt,
    this.read,
  });

  final DateTime sent;
  final DateTime? editedAt;

  /// Who edited, named only when it was not the author.
  final String? editedBy;
  final DateTime? expiresAt;

  /// `null` where a read state means nothing: others' messages and notes
  /// to oneself.
  final ChatReadState? read;
}

ChatMessageInfo chatMessageInfo(
  TalkMessage m, {
  required int? lastCommonRead,
  required bool readStatus,
  bool noteToSelf = false,
}) {
  final String? by = m.editedBy;
  return ChatMessageInfo(
    sent: m.timestamp,
    editedAt: m.editedAt,
    editedBy: by != null && by.isNotEmpty && by != m.authorName ? by : null,
    expiresAt: m.expiresAt,
    read: !m.isOwn || noteToSelf
        ? null
        : switch (lastCommonRead) {
            final int last when readStatus =>
              m.id <= last ? ChatReadState.read : ChatReadState.notYet,
            _ => ChatReadState.unknown,
          },
  );
}
