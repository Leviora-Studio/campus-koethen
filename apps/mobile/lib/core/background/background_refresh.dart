// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The generic local background refresh (ADR-0001, addendum of 05.12.2026;
/// `docs/notifications.md` § 7).
///
/// One native runner per platform — Android JobScheduler, iOS
/// BGAppRefreshTask — starts a headless engine at
/// `backgroundRefreshEntryPoint`, which runs every registered task within
/// one shared time budget. There is no push service, no token and no server
/// side. Tasks are registered in `background_refresh_tasks.dart`; Talk is
/// the first, Mail and Moodle may join later.
const MethodChannel backgroundRefreshChannel = MethodChannel(
  'campus_koethen/background_refresh',
);

/// One unit of background work. [run] must decide for itself whether it is
/// enabled (opt-in, credentials) and must never throw details outward.
@immutable
class BackgroundRefreshTask {
  const BackgroundRefreshTask({required this.id, required this.run});

  final String id;
  final Future<void> Function() run;
}

/// The native runner keeps the platform limit (27 s); the tasks share a
/// slightly smaller budget so `finish` always reaches it.
const Duration backgroundRefreshBudget = Duration(seconds: 24);

/// Schedules (or cancels) the periodic native job.
Future<void> configureBackgroundRefresh(bool enabled) async {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return;
  }
  try {
    await backgroundRefreshChannel.invokeMethod<void>('configure', enabled);
  } on MissingPluginException {
    // The native runner is absent in widget tests.
  } on PlatformException {
    // A scheduling failure never affects the foreground app.
  }
}

/// Runs [tasks] one after another inside [budget]. A failing or slow task
/// never stops the others. Returns whether every task completed.
Future<bool> runBackgroundRefreshTasks(
  List<BackgroundRefreshTask> tasks, {
  Duration budget = backgroundRefreshBudget,
  DateTime Function() now = DateTime.now,
}) async {
  final DateTime deadline = now().add(budget);
  bool ok = true;
  for (final BackgroundRefreshTask task in tasks) {
    final Duration left = deadline.difference(now());
    if (left <= Duration.zero) return false;
    try {
      await task.run().timeout(left);
    } catch (_) {
      // Paths, credentials and server texts stay private: no logging.
      ok = false;
    }
  }
  return ok;
}

/// Entry of the headless engine: `begin`, the tasks, `finish`.
Future<void> runBackgroundRefresh(List<BackgroundRefreshTask> tasks) async {
  bool success = false;
  try {
    final bool? current = await backgroundRefreshChannel.invokeMethod<bool>(
      'begin',
    );
    if (current ?? false) success = await runBackgroundRefreshTasks(tasks);
  } catch (_) {
    // No details leave the device or reach a log.
  } finally {
    try {
      await backgroundRefreshChannel.invokeMethod<void>('finish', success);
    } catch (_) {}
  }
}
