// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:timezone/timezone.dart' as tz;

import 'campus_day.dart';

/// The date marker of an all-day event post's start (VF-N01).
///
/// A post's `eventStart` is a Strapi `datetime`: an all-day event entered as
/// 00:00 Berlin time arrives as 22:00Z/23:00Z the evening before. Every reader
/// takes an all-day start as a UTC-midnight date marker (`calendarDayOf`), so
/// such a start showed a day early and never matched its public-calendar twin.
/// It is therefore re-read as the Berlin date it was entered for — not the
/// device's date, which on a phone set to London or New York is still the
/// day before. A value that already is UTC midnight is kept, so a server
/// sending date markers is never shifted.
///
/// Used for fresh API reads and for bookmarks stored before the fix alike.
DateTime allDayPostStart(DateTime start) {
  final DateTime utc = start.toUtc();
  if (utc == DateTime.utc(utc.year, utc.month, utc.day)) return utc;
  final tz.TZDateTime campus = tz.TZDateTime.from(utc, campusLocation());
  return DateTime.utc(campus.year, campus.month, campus.day);
}

/// The exclusive UTC-midnight date marker of an all-day event post's end.
///
/// Mirrors the backend's `civilBoundary(value, true)`: a UTC-midnight marker
/// stays unchanged, a Berlin midnight (already exclusive) maps to that Berlin
/// date at UTC midnight, and any time inside a Berlin day (e.g. 23:59) maps to
/// the following UTC midnight so multi-day posts match their calendar twins.
DateTime allDayPostEnd(DateTime end) {
  final DateTime utc = end.toUtc();
  if (utc == DateTime.utc(utc.year, utc.month, utc.day)) return utc;
  final tz.TZDateTime campus = tz.TZDateTime.from(utc, campusLocation());
  final DateTime civil = DateTime.utc(campus.year, campus.month, campus.day);
  final bool isCampusMidnight =
      campus.hour == 0 &&
      campus.minute == 0 &&
      campus.second == 0 &&
      campus.millisecond == 0 &&
      campus.microsecond == 0;
  return isCampusMidnight ? civil : civil.add(const Duration(days: 1));
}
