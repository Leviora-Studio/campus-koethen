// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/time/all_day_post_start.dart';
import 'package:campus_koethen/core/time/campus_day.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

/// The editors enter an all-day post as 00:00 Berlin time. Its date must not
/// depend on the zone the phone is set to: a student in Lisbon or on a
/// semester abroad sees the same day as one in Köthen. Run under any `TZ`.
void main() {
  for (final (String name, int month) in <(String, int)>[
    ('CEST', 7),
    ('CET', 12),
  ]) {
    test('00:00 Berlin ($name) is that Berlin day in every device zone', () {
      final DateTime entered = tz.TZDateTime(campusLocation(), 2026, month, 1);

      expect(allDayPostStart(entered.toUtc()), DateTime.utc(2026, month, 1));
      expect(allDayPostStart(entered.toLocal()), DateTime.utc(2026, month, 1));
    });
  }

  test('a UTC-midnight date marker is kept as it is', () {
    expect(allDayPostStart(DateTime.utc(2026, 7, 1)), DateTime.utc(2026, 7, 1));
  });
}
