// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/time/unix_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('converts seconds since the epoch', () {
    expect(
      dateTimeFromUnixSeconds(1704067200, isUtc: true),
      DateTime.utc(2024),
    );
    expect(dateTimeFromUnixSeconds(1704067200)!.isUtc, isFalse);
  });

  test('a number no DateTime can hold is no date, not a crash', () {
    // 8.64e15 ms is the largest distance from the epoch Dart can represent.
    expect(dateTimeFromUnixSeconds(8640000000000, isUtc: true), isNotNull);
    expect(dateTimeFromUnixSeconds(8640000000001, isUtc: true), isNull);
    expect(dateTimeFromUnixSeconds(-8640000000001), isNull);
    expect(dateTimeFromUnixSeconds(9223372036854775807), isNull);
    expect(dateTimeFromUnixSeconds(-9223372036854775808), isNull);
  });
}
