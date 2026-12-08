// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

/// Owns the foreground-only refresh and rate-limit timers of a submission.
class SubmissionPollingController {
  SubmissionPollingController({required this.interval, required this.onPoll});

  final Duration interval;
  final Future<void> Function() onPoll;

  Timer? _periodic;
  Timer? _resume;
  bool _disposed = false;

  /// Polling was started and not stopped since: the screen is in the
  /// foreground. A rate-limit pause keeps it set.
  bool _wanted = false;

  bool get isRunning => _periodic?.isActive ?? false;

  void start() {
    if (_disposed) return;
    _wanted = true;
    _cancelTimers();
    _periodic = Timer.periodic(interval, (_) => unawaited(onPoll()));
  }

  void stop() {
    _wanted = false;
    _cancelTimers();
  }

  /// Pauses polling that is running for [duration]. Does nothing once it was
  /// stopped: a rate limit answered after the app left the foreground must
  /// not start polling again in the background.
  void pauseFor(Duration duration) {
    if (_disposed || !_wanted) return;
    _cancelTimers();
    _resume = Timer(duration, start);
  }

  void _cancelTimers() {
    _periodic?.cancel();
    _periodic = null;
    _resume?.cancel();
    _resume = null;
  }

  void dispose() {
    _disposed = true;
    stop();
  }
}
