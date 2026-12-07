// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// The Campus API names calendar days — the `from`/`to` parameters and
/// `meta.from`/`meta.to` — as Europe/Berlin days, whatever zone the device
/// is in.
tz.Location campusLocation() {
  if (!tz.timeZoneDatabase.isInitialized) tz_data.initializeTimeZones();
  return tz.getLocation('Europe/Berlin');
}

final RegExp _isoDay = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// The instant the campus day [isoDate] (`YYYY-MM-DD`) begins, or null for
/// anything that is not such a day.
DateTime? campusDayStart(String? isoDate) => _campusDay(isoDate, 0);

/// The instant the campus day after [isoDate] begins: the exclusive end of a
/// window whose last included day is [isoDate]. A day is 23 or 25 hours long
/// when the clocks change, so this is not `campusDayStart` plus 24 hours.
DateTime? campusDayEndExclusive(String? isoDate) => _campusDay(isoDate, 1);

DateTime? _campusDay(String? isoDate, int offsetDays) {
  final RegExpMatch? match = isoDate == null
      ? null
      : _isoDay.firstMatch(isoDate);
  if (match == null) return null;
  final int year = int.parse(match.group(1)!);
  final int month = int.parse(match.group(2)!);
  final int day = int.parse(match.group(3)!);
  final DateTime named = DateTime.utc(year, month, day);
  // 2026-02-30 is not a day, not March 2.
  if (named.year != year || named.month != month || named.day != day) {
    return null;
  }
  return tz.TZDateTime(campusLocation(), year, month, day + offsetDays).toUtc();
}
