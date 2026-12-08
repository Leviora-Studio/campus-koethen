// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:isolate';

import '../logging/no_logs.dart';

/// Why [runIsolated] has no result: the work took longer than its time
/// limit, or its isolate ended without an answer.
class IsolatedWorkFailed implements Exception {
  const IsolatedWorkFailed();

  @override
  String toString() => 'IsolatedWorkFailed';
}

/// [work] applied to [argument] in a background isolate, which is stopped
/// when it takes longer than [timeLimit].
///
/// Meanwhile the app's own isolate goes on drawing, however long [work]
/// takes; work that takes too long is not left running but ended, and
/// [IsolatedWorkFailed] thrown. So it is when the isolate ends without an
/// answer: out of stack, or with a result or error it cannot send. An
/// exception [work] throws is thrown here.
///
/// Only [work] and [argument] are sent to the isolate, so [work] should be
/// a top-level or static function; its result comes back without being
/// copied.
Future<R> runIsolated<A, R>(
  R Function(A argument) work,
  A argument, {
  required Duration timeLimit,
}) async {
  final ReceivePort answers = ReceivePort();
  // Listening, and the clock, start before the isolate does.
  final Future<Object?> answer = answers.first.timeout(
    timeLimit,
    onTimeout: () => null,
  );
  final Isolate isolate;
  try {
    isolate = await Isolate.spawn<_Request<A, R>>(
      _run<A, R>,
      (reply: answers.sendPort, work: work, argument: argument),
      // An isolate that dies without an answer sends this `null` instead.
      onExit: answers.sendPort,
    );
  } catch (_) {
    answers.close();
    answer.ignore();
    throw const IsolatedWorkFailed();
  }
  try {
    final Object? result = await answer;
    if (result is _Done<R>) return result.value;
    if (result is _Failed) {
      Error.throwWithStackTrace(
        result.error,
        StackTrace.fromString(result.stack),
      );
    }
    throw const IsolatedWorkFailed();
  } finally {
    answers.close();
    isolate.kill(priority: Isolate.immediate);
  }
}

typedef _Request<A, R> = ({
  SendPort reply,
  R Function(A argument) work,
  A argument,
});

final class _Done<R> {
  const _Done(this.value);

  final R value;
}

final class _Failed {
  const _Failed(this.error, this.stack);

  final Object error;
  final String stack;
}

void _run<A, R>(_Request<A, R> request) {
  final Object answer = runWithoutLogs(() {
    try {
      return _Done<R>(request.work(request.argument));
    } catch (error, stack) {
      return _Failed(error, stack.toString());
    }
  });
  // Hands the answer over without copying it, and ends the isolate.
  Isolate.exit(request.reply, answer);
}
