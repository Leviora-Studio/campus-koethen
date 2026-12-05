// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

typedef MailNotificationCursor = ({int uidValidity, int lastUid});

class MailNotificationChanges {
  const MailNotificationChanges({required this.cursor, required this.newUids});

  final MailNotificationCursor cursor;
  final List<int> newUids;
}

/// Processes one read-only mailbox snapshot. The first check establishes a
/// baseline, as does a mailbox reset. Each successful alert advances the
/// cursor before the next one, so a retry does not replay the entire batch.
Future<void> checkMailNotifications({
  required Future<MailNotificationCursor?> Function() readCursor,
  required Future<MailNotificationChanges> Function(MailNotificationCursor?)
  readInbox,
  required Future<bool> Function() isCurrent,
  required Future<void> Function(MailNotificationCursor) saveCursor,
  required Future<void> Function(MailNotificationCursor) notify,
}) async {
  if (!await isCurrent()) return;
  final MailNotificationCursor? previous = await readCursor();
  final MailNotificationChanges changes = await readInbox(previous);
  final MailNotificationCursor current = changes.cursor;

  if (previous == null || previous.uidValidity != current.uidValidity) {
    if (await isCurrent()) await saveCursor(current);
    return;
  }

  int lastUid = previous.lastUid;
  final List<int> newUids = changes.newUids.toSet().toList()..sort();
  for (final int uid in newUids) {
    if (uid <= lastUid || uid > current.lastUid) continue;
    if (!await isCurrent()) return;
    final MailNotificationCursor delivered = (
      uidValidity: current.uidValidity,
      lastUid: uid,
    );
    await notify(delivered);
    if (!await isCurrent()) return;
    await saveCursor(delivered);
    lastUid = uid;
  }
  if (current.lastUid > lastUid && await isCurrent()) {
    await saveCursor(current);
  }
}
