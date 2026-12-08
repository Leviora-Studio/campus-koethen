// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Timing checks for the HTML parser that hold on a busy machine.
///
/// A fixed budget in milliseconds failed whenever the machine was busy, as
/// when the whole suite runs files in parallel. The blowups these tests
/// guard against are quadratic or worse: seconds where a linear pass takes
/// milliseconds. So the work is measured against a parse of benign HTML run
/// right beside it, on the same machine at the same moment, and a run that
/// lost its core for a moment gets two more tries.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

/// About 42 kB of well-formed HTML, which the parser reads in linear time.
final String _referenceHtml =
    '<p>Hallo <b>Welt</b> und <i>mehr</i>.</p>' * 1000;

const int _runs = 3;

Duration _once(void Function() work) {
  final Stopwatch watch = Stopwatch()..start();
  work();
  return watch.elapsed;
}

/// The fastest of a few parses of the reference HTML, now, on this machine.
Duration referenceParse() {
  Duration fastest = _once(() => html_parser.parseFragment(_referenceHtml));
  for (int i = 1; i < _runs; i++) {
    final Duration took = _once(
      () => html_parser.parseFragment(_referenceHtml),
    );
    if (took < fastest) fastest = took;
  }
  return fastest;
}

/// Expects [work] to take less than [parses] parses of the reference HTML.
///
/// [work] runs up to three times and passes with its first run within the
/// budget, so it costs one run when it is fast.
void expectWithinReferenceParses(void Function() work, {required int parses}) {
  final Duration budget = referenceParse() * parses;
  Duration fastest = _once(work);
  for (int i = 1; i < _runs && fastest >= budget; i++) {
    final Duration took = _once(work);
    if (took < fastest) fastest = took;
  }
  expect(
    fastest,
    lessThan(budget),
    reason: 'longer than $parses parses of 42 kB of ordinary HTML',
  );
}
