// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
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
/// * Ids already shown are remembered in the encrypted cache. The very first
///   run only records a baseline, so switching the feature on never floods
///   the lock screen with old hints.
/// * A conversation marked sensitive in Talk — or one the device does not
///   know, and therefore cannot judge — gets only the generic texts.
/// * At most [maxPerRun] hints per run (the newest); every new id is still
///   remembered.
///
/// A failing fetch throws before anything is written.
Future<int> checkTalkNotifications({
  required Future<List<TalkNotification>> Function() fetch,
  required TalkLocalStore store,
  required Future<void> Function(TalkNotificationContent content) notify,
  required String genericTitle,
  required String genericBody,
  int maxPerRun = 5,
}) async {
  final List<int>? known = await store.readNotifiedIds();
  final List<TalkNotification> pending = await fetch();
  final Set<int> seen = <int>{...?known};
  final List<TalkNotification> fresh =
      pending.where((TalkNotification n) => !seen.contains(n.id)).toList()
        ..sort(
          (TalkNotification a, TalkNotification b) => a.id.compareTo(b.id),
        );
  if (known == null) {
    await store.writeNotifiedIds(<int>[
      for (final TalkNotification n in fresh) n.id,
    ]);
    return 0;
  }
  if (fresh.isEmpty) return 0;

  final Map<String, TalkRoom> rooms = <String, TalkRoom>{
    for (final TalkRoom r in await store.readRooms() ?? const <TalkRoom>[])
      r.token: r,
  };
  final List<TalkNotification> shown = fresh.length > maxPerRun
      ? fresh.sublist(fresh.length - maxPerRun)
      : fresh;
  // Remember first: a crash halfway must not show the same hint again.
  await store.writeNotifiedIds(<int>[
    ...known,
    for (final TalkNotification n in fresh) n.id,
  ]);
  int count = 0;
  for (final TalkNotification n in shown) {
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
