// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Release builds pass `print` on to logcat and the unified log of iOS. The
/// app prints nothing itself, but packages do, and what they print may carry
/// a path, a key or a value (AGENTS.md § 3: no logs).
library;

import 'dart:async';
import 'dart:io';

import 'package:campus_koethen/core/logging/no_logs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// `Zone.current.print` is what `print` does, without the lint against it.
void main() {
  List<String> printedWhile(void Function() body) {
    final List<String> lines = <String>[];
    runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        print: (Zone self, ZoneDelegate parent, Zone zone, String line) =>
            lines.add(line),
      ),
    );
    return lines;
  }

  test('nothing printed inside reaches the log', () {
    expect(
      printedWhile(() {
        runWithoutLogs(() => Zone.current.print('demo: ein Pfad'));
        Zone.current.print('outside');
      }),
      <String>['outside'],
    );
  });

  test('neither does what is printed later, after an await', () async {
    final Completer<void> done = Completer<void>();
    final List<String> lines = printedWhile(() {
      runWithoutLogs(() async {
        await Future<void>.delayed(Duration.zero);
        Zone.current.print('demo: später');
        done.complete();
      });
    });
    await done.future;
    expect(lines, isEmpty);
  });

  test('Hive keeps its warnings to itself', () {
    silencePackageLogs();
    expect(HiveLogger.level, HiveLoggerLevel.error);
  });

  test('every entry point runs without logs', () {
    final String main = File('lib/main.dart').readAsStringSync();
    final int entryPoints =
        "@pragma('vm:entry-point')".allMatches(main).length + 1;

    expect(entryPoints, 3);
    expect('runWithoutLogs('.allMatches(main), hasLength(entryPoints));
  });
}
