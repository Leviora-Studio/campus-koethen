// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hive_ce/hive.dart';

/// Runs [body] so that nothing it prints reaches a log, now or after an
/// await.
///
/// Release builds still pass `print` on to logcat and the unified log of
/// iOS, which bug reports and anything with log access can read. The app
/// prints nothing itself; packages do, and what they print may carry a path,
/// a key or a value (AGENTS.md § 3: no logs).
R runWithoutLogs<R>(R Function() body) => runZoned<R>(
  body,
  zoneSpecification: ZoneSpecification(
    print: (Zone self, ZoneDelegate parent, Zone zone, String line) {},
  ),
);

/// Turns down the packages that log on their own account. Per isolate.
void silencePackageLogs() {
  // hive_ce warns about isolates and large numbers. Its last-resort messages
  // still print; [runWithoutLogs] catches those.
  HiveLogger.level = HiveLoggerLevel.error;
  CacheManager.logLevel = CacheManagerLogLevel.none;
}
