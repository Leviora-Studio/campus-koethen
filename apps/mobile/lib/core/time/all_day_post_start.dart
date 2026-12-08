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
