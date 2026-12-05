// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'talk_capabilities.dart';
import 'talk_message.dart';
import 'talk_room.dart';

/// Talk refuses edits after this (`ChatController::editMessage`, 400 age).
const Duration kTalkEditWindow = Duration(hours: 24);

/// Talk refuses deletions after this unless `delete-messages-unlimited`
/// (older servers only; Talk 24 always offers it).
const Duration kTalkDeleteWindow = Duration(hours: 6);

/// The app stops offering edit and delete this long before Talk's limit:
/// room for a device clock that runs behind the server and for typing.
/// What still arrives too late is caught as `TalkFailureKind.messageTooOld`.
const Duration kTalkActionMargin = Duration(minutes: 5);

/// Whether Talk still accepts an edit of [m]: own text messages within
/// [kTalkEditWindow], in a note to self without limit when the instance
/// offers `edit-messages-note-to-self`. The app offers the action only then,
/// so the user never meets Talk's refusal.
bool canEditTalkMessage(
  TalkMessage m, {
  required TalkCapabilities caps,
  required TalkRoomType roomType,
  required DateTime now,
}) {
  if (!caps.canEditMessages || !m.isOwn || !m.isComment || m.file != null) {
    return false;
  }
  if (roomType == TalkRoomType.noteToSelf &&
      caps.has('edit-messages-note-to-self')) {
    return true;
  }
  return now.difference(m.timestamp) < kTalkEditWindow - kTalkActionMargin;
}

/// Whether Talk still accepts deleting [m]: own messages within
/// [kTalkDeleteWindow], or always with `delete-messages-unlimited`.
bool canDeleteTalkMessage(
  TalkMessage m, {
  required TalkCapabilities caps,
  required DateTime now,
}) {
  if (!caps.canDeleteMessages || !m.isOwn || !m.isComment) return false;
  if (caps.has('delete-messages-unlimited')) return true;
  return now.difference(m.timestamp) < kTalkDeleteWindow - kTalkActionMargin;
}
