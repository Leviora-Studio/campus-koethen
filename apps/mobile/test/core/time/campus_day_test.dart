// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/time/campus_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a campus day begins at midnight in Berlin, whatever the device zone',
    () {
      // Winter (CET, UTC+1) and summer (CEST, UTC+2).
      expect(campusDayStart('2026-01-15'), DateTime.utc(2026, 1, 14, 23));
      expect(campusDayStart('2026-08-01'), DateTime.utc(2026, 7, 31, 22));
    },
  );

  test('the exclusive end of a day is the next Berlin midnight', () {
    expect(campusDayEndExclusive('2026-08-31'), DateTime.utc(2026, 8, 31, 22));
    // The clocks change: March 29 has 23 hours, October 25 has 25.
    expect(
      campusDayEndExclusive('2026-03-29')!
          .difference(campusDayStart('2026-03-29')!),
      const Duration(hours: 23),
    );
    expect(
      campusDayEndExclusive('2026-10-25')!
          .difference(campusDayStart('2026-10-25')!),
      const Duration(hours: 25),
    );
    // Across a month and a year.
    expect(campusDayEndExclusive('2026-12-31'), DateTime.utc(2026, 12, 31, 23));
  });

  test('anything but a real YYYY-MM-DD day is no day', () {
    for (final String? value in <String?>[
      null,
      '',
      '2026-02-30',
      '2026-13-01',
      '2026-8-1',
      '2026-08-01T00:00:00Z',
      ' 2026-08-01',
    ]) {
      expect(campusDayStart(value), isNull, reason: '$value');
      expect(campusDayEndExclusive(value), isNull, reason: '$value');
    }
  });
}
