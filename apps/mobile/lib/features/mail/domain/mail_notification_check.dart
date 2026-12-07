// Campi Anhalt App · AGPL-3.0-only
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
///
/// At most [maxPerRun] alerts per run, for the newest messages: the
/// background refresh may not run for days, and a backlog must not become
/// a row of identical banners. The older ones count as announced.
Future<void> checkMailNotifications({
  required Future<MailNotificationCursor?> Function() readCursor,
  required Future<MailNotificationChanges> Function(MailNotificationCursor?)
  readInbox,
  required Future<bool> Function() isCurrent,
  required Future<void> Function(MailNotificationCursor) saveCursor,
  required Future<void> Function(MailNotificationCursor) notify,
  int maxPerRun = 5,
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
  final List<int> fresh =
      changes.newUids
          .toSet()
          .where((int uid) => uid > lastUid && uid <= current.lastUid)
          .toList()
        ..sort();
  final List<int> announced = fresh.length > maxPerRun
      ? fresh.sublist(fresh.length - maxPerRun)
      : fresh;
  for (final int uid in announced) {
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
