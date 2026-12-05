// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/presentation/chat_time_label.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await initializeDateFormatting('en');
  });

  final DateTime now = DateTime(2026, 12, 5, 18, 30);
  String label(DateTime at, [String locale = 'de']) =>
      chatTimeLabel(at, now: now, locale: locale, yesterday: 'Gestern');

  test('today shows the time', () {
    expect(label(DateTime(2026, 12, 5, 9, 7)), '09:07');
  });

  test('yesterday says so', () {
    expect(label(DateTime(2026, 12, 4, 23, 59)), 'Gestern');
  });

  test('this week shows the weekday', () {
    expect(label(DateTime(2026, 12, 1, 8)), 'Di');
    expect(label(DateTime(2026, 12, 1, 8), 'en'), 'Tue');
  });

  test('older shows the date', () {
    expect(label(DateTime(2026, 11, 28, 8)), '28.11.26');
    expect(label(DateTime(2025, 12, 5, 8), 'en'), '12/5/25');
  });

  test('a clock running ahead of the server still reads as today', () {
    expect(label(DateTime(2026, 12, 5, 18, 31)), '18:31');
  });
}
