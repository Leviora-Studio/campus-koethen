// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:intl/intl.dart';

/// The short time at the end of a chat row: the clock time today,
/// [yesterday] for yesterday, the weekday within the last week and the date
/// before that. [at] and [now] are local times.
String chatTimeLabel(
  DateTime at, {
  required DateTime now,
  required String locale,
  required String yesterday,
}) {
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(at.year, at.month, at.day);
  final int daysAgo = today.difference(day).inDays;
  if (daysAgo <= 0) return DateFormat.Hm(locale).format(at);
  if (daysAgo == 1) return yesterday;
  if (daysAgo < 7) return DateFormat.E(locale).format(at);
  return DateFormat.yMd(locale)
      .format(at)
      .replaceAllMapped(RegExp(r'(\d{2})(\d{2})$'), (Match m) => m[2]!);
}
