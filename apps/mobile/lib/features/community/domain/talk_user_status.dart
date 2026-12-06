// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// Online states of Nextcloud's `user_status` app.
enum TalkPresence {
  online('online'),
  away('away'),

  /// "In a call" or "busy": Nextcloud 30 and later (`supports_busy`).
  busy('busy'),
  dnd('dnd'),
  invisible('invisible'),
  offline('offline');

  const TalkPresence(this.value);

  final String value;

  static TalkPresence? fromValue(Object? value) {
    for (final TalkPresence p in values) {
      if (p.value == value) return p;
    }
    return null;
  }

  /// What a person can choose for themselves; `offline` comes by itself.
  bool get isChoosable => this != offline;
}

/// Longest status message Nextcloud stores.
const int kMaxStatusMessageLength = 80;

/// Longest emoji the app sends: one grapheme, joined emoji included.
const int kMaxStatusIconLength = 16;

/// Whether [message] fits Nextcloud's status message limit.
bool isValidStatusMessage(String message) {
  final String text = message.trim();
  return text.runes.length <= kMaxStatusMessageLength &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(text);
}

/// Whether [icon] is empty or one short emoji-like grapheme without control
/// characters or plain letters.
bool isValidStatusIcon(String icon) {
  if (icon.isEmpty) return true;
  if (icon.length > kMaxStatusIconLength) return false;
  if (RegExp(r'[\x00-\x7f]').hasMatch(icon)) return false;
  return true;
}

/// The account's own status, or the status of the person in a direct chat.
///
/// It is personal data: it lives in memory only and is never written to the
/// Talk cache, a log or the Campus API.
@immutable
class TalkUserStatus {
  const TalkUserStatus({
    required this.presence,
    this.icon,
    this.message,
    this.clearAt,
    this.predefinedId,
  });

  /// No status set yet.
  static const TalkUserStatus none = TalkUserStatus(
    presence: TalkPresence.offline,
  );

  final TalkPresence presence;
  final String? icon;
  final String? message;

  /// When Nextcloud removes the message by itself; `null` keeps it.
  final DateTime? clearAt;

  /// The id of the predefined message, when one was chosen.
  final String? predefinedId;

  bool get hasMessage =>
      (message?.isNotEmpty ?? false) || (icon?.isNotEmpty ?? false);

  @override
  bool operator ==(Object other) =>
      other is TalkUserStatus &&
      other.presence == presence &&
      other.icon == icon &&
      other.message == message &&
      other.clearAt == clearAt &&
      other.predefinedId == predefinedId;

  @override
  int get hashCode =>
      Object.hash(presence, icon, message, clearAt, predefinedId);
}

/// When a status message goes away by itself.
enum TalkStatusClear {
  never,
  thirtyMinutes,
  oneHour,
  fourHours,
  today,
  thisWeek;

  /// The moment for a message set at [now] (local time), `null` for never.
  DateTime? at(DateTime now) => switch (this) {
    never => null,
    thirtyMinutes => now.add(const Duration(minutes: 30)),
    oneHour => now.add(const Duration(hours: 1)),
    fourHours => now.add(const Duration(hours: 4)),
    today => DateTime(now.year, now.month, now.day + 1),
    thisWeek => DateTime(
      now.year,
      now.month,
      now.day + (DateTime.daysPerWeek - now.weekday) + 1,
    ),
  };
}

/// One of Nextcloud's ready-made status messages ("In a meeting", …),
/// already in the account's language.
@immutable
class TalkPredefinedStatus {
  const TalkPredefinedStatus({
    required this.id,
    required this.icon,
    required this.message,
    this.clear = TalkStatusClear.never,
  });

  final String id;
  final String icon;
  final String message;
  final TalkStatusClear clear;

  @override
  bool operator ==(Object other) =>
      other is TalkPredefinedStatus &&
      other.id == id &&
      other.icon == icon &&
      other.message == message &&
      other.clear == clear;

  @override
  int get hashCode => Object.hash(id, icon, message, clear);
}
