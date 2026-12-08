// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io';

import 'package:campus_koethen/core/isolates/run_isolated.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _squares(int count) => <int>[for (int i = 1; i <= count; i++) i * i];

int _refuse(String reason) => throw FormatException(reason);

int _forever(int start) {
  int n = start;
  while (n >= 0) {
    n = (n + 1) % 1000;
  }
  return n;
}

void main() {
  test('returns what the work makes of its argument', () async {
    expect(
      await runIsolated(_squares, 4, timeLimit: const Duration(seconds: 10)),
      <int>[1, 4, 9, 16],
    );
  });

  test('throws what the work throws', () async {
    await expectLater(
      runIsolated(_refuse, 'Demo', timeLimit: const Duration(seconds: 10)),
      throwsA(
        isA<FormatException>().having(
          (FormatException e) => e.message,
          'message',
          'Demo',
        ),
      ),
    );
  });

  test('ends work that does not finish in time, and the app goes on '
      'meanwhile', () async {
    int ticks = 0;
    final Timer ticker = Timer.periodic(
      const Duration(milliseconds: 20),
      (Timer _) => ticks++,
    );
    final Stopwatch watch = Stopwatch()..start();

    await expectLater(
      runIsolated(_forever, 0, timeLimit: const Duration(milliseconds: 300)),
      throwsA(isA<IsolatedWorkFailed>()),
    );
    ticker.cancel();

    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(ticks, greaterThan(5));
  });

  test('runs worker isolates inside runWithoutLogs', () {
    final String source = File('lib/core/isolates/run_isolated.dart')
        .readAsStringSync();
    expect(source, contains('runWithoutLogs('));
  });
}
