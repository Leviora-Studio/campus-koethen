// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../domain/talk_message.dart';
import '../domain/talk_notification_cursor.dart';
import '../domain/talk_room.dart';

/// What one local Talk hint shows.
class TalkNotificationContent {
  const TalkNotificationContent({
    required this.notificationId,
    required this.token,
    required this.title,
    required this.body,
  });

  final int notificationId;
  final String token;
  final String title;
  final String body;
}

/// The system notification id of a Talk hint: the hash of `n7:<id>` like the
/// planned categories, so it never collides with mail's negative range.
int talkNotificationSystemId(int talkNotificationId) {
  const int offsetBasis = 0x811c9dc5;
  const int prime = 0x01000193;
  final String key = 'n7:$talkNotificationId';
  int hash = offsetBasis;
  for (int i = 0; i < key.length; i++) {
    hash = (hash ^ key.codeUnitAt(i)) & 0xffffffff;
    hash = (hash * prime) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// One background check (`docs/community-groups.md` § 8).
///
/// * The Nextcloud notifications API already applies the person's settings
///   per conversation, so whatever Talk reports is shown.
/// * Ids already shown are remembered by [seen] (keychain/keystore). The very
///   first run only records a baseline, so switching the feature on never
///   floods the lock screen with old hints.
/// * The check opens no Talk cache: the background engine is a second isolate
///   and a Hive box must not be open in two isolates at once. Whether a
///   conversation is sensitive comes from [fetchRooms], asked only when there
///   is something to show and kept in memory only.
/// * A conversation marked sensitive in Talk — or one that cannot be judged
///   because it is not in the room list or the list failed — gets only the
///   generic texts.
/// * At most [maxPerRun] hints per run (the newest); every new id is still
///   remembered.
/// * The person may sign out in the app while this runs; the logout deletes
///   the remembered ids with the app password. [isCurrent] says whether the
///   account this run started with is still signed in. Without it nothing is
///   written or shown, and ids written just before a sign-out are removed
///   again, so a logout never leaves the list behind. A sign-out between two
///   hints stops the rest of them.
///
/// A failing fetch throws before anything is written.
Future<int> checkTalkNotifications({
  required Future<List<TalkNotification>> Function() fetch,
  required Future<List<TalkRoom>> Function() fetchRooms,
  required TalkNotificationCursor seen,
  required Future<bool> Function() isCurrent,
  required Future<void> Function(TalkNotificationContent content) notify,
  required String genericTitle,
  required String genericBody,
  int maxPerRun = 5,
}) async {
  final List<int>? known = await seen.read();
  final List<TalkNotification> pending = await fetch();
  final Set<int> shownBefore = <int>{...?known};
  final List<TalkNotification> fresh =
      pending
          .where((TalkNotification n) => !shownBefore.contains(n.id))
          .toList()
        ..sort(
          (TalkNotification a, TalkNotification b) => a.id.compareTo(b.id),
        );
  if (known == null) {
    await _writeWhileSignedIn(seen, isCurrent, <int>[
      for (final TalkNotification n in fresh) n.id,
    ]);
    return 0;
  }
  if (fresh.isEmpty) return 0;

  final Map<String, TalkRoom> rooms = <String, TalkRoom>{
    for (final TalkRoom r in await _roomsOrNone(fetchRooms)) r.token: r,
  };
  final List<TalkNotification> shown = fresh.length > maxPerRun
      ? fresh.sublist(fresh.length - maxPerRun)
      : fresh;
  // Remember first: a crash halfway must not show the same hint again.
  if (!await _writeWhileSignedIn(seen, isCurrent, <int>[
    ...known,
    for (final TalkNotification n in fresh) n.id,
  ])) {
    return 0;
  }
  int count = 0;
  for (final TalkNotification n in shown) {
    // A sign-out while the hints go out stops the ones not yet shown.
    if (count > 0 && !await isCurrent()) break;
    final TalkRoom? room = rooms[n.roomToken];
    final bool generic =
        room == null || room.isSensitive || n.subject.trim().isEmpty;
    await notify(
      TalkNotificationContent(
        notificationId: talkNotificationSystemId(n.id),
        token: n.roomToken,
        title: generic ? genericTitle : n.subject,
        body: generic ? genericBody : n.message,
      ),
    );
    count++;
  }
  return count;
}

/// Writes [ids] only while the account is signed in, and takes them back when
/// a sign-out happened while they were written. `false` when nothing may be
/// shown.
Future<bool> _writeWhileSignedIn(
  TalkNotificationCursor seen,
  Future<bool> Function() isCurrent,
  List<int> ids,
) async {
  if (!await isCurrent()) return false;
  await seen.write(ids);
  if (await isCurrent()) return true;
  await seen.clear();
  return false;
}

/// The room list, or none when it cannot be fetched: every hint then counts
/// as unknown and shows only the generic text.
Future<List<TalkRoom>> _roomsOrNone(
  Future<List<TalkRoom>> Function() fetchRooms,
) async {
  try {
    return await fetchRooms();
  } catch (_) {
    return const <TalkRoom>[];
  }
}
