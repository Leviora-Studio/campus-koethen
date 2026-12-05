// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/background/background_refresh.dart';
import 'package:campus_koethen/core/background/background_refresh_tasks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('runBackgroundRefreshTasks', () {
    test('a failing task does not stop the next one', () async {
      final List<String> ran = <String>[];
      final bool ok = await runBackgroundRefreshTasks(<BackgroundRefreshTask>[
        BackgroundRefreshTask(
          id: 'a',
          run: () async {
            ran.add('a');
            throw StateError('demo failure');
          },
        ),
        BackgroundRefreshTask(id: 'b', run: () async => ran.add('b')),
      ]);
      expect(ran, <String>['a', 'b']);
      expect(ok, isFalse);
    });

    test('reports success when every task completes', () async {
      final bool ok = await runBackgroundRefreshTasks(<BackgroundRefreshTask>[
        BackgroundRefreshTask(id: 'a', run: () async {}),
      ]);
      expect(ok, isTrue);
    });

    test('skips the remaining tasks once the budget is spent', () async {
      DateTime clock = DateTime(2026, 12, 5, 10);
      final List<String> ran = <String>[];
      final bool ok = await runBackgroundRefreshTasks(
        <BackgroundRefreshTask>[
          BackgroundRefreshTask(
            id: 'slow',
            run: () async {
              ran.add('slow');
              clock = clock.add(const Duration(seconds: 30));
            },
          ),
          BackgroundRefreshTask(id: 'late', run: () async => ran.add('late')),
        ],
        budget: const Duration(seconds: 24),
        now: () => clock,
      );
      expect(ran, <String>['slow']);
      expect(ok, isFalse);
    });
  });

  group('runBackgroundRefresh', () {
    final List<MethodCall> calls = <MethodCall>[];
    bool begin = true;

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(backgroundRefreshChannel, (
            MethodCall call,
          ) async {
            calls.add(call);
            return call.method == 'begin' ? begin : null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(backgroundRefreshChannel, null);
    });

    test('runs the tasks between begin and finish', () async {
      begin = true;
      bool ran = false;
      await runBackgroundRefresh(<BackgroundRefreshTask>[
        BackgroundRefreshTask(id: 'x', run: () async => ran = true),
      ]);
      expect(ran, isTrue);
      expect(calls.map((MethodCall c) => c.method), <String>[
        'begin',
        'finish',
      ]);
      expect(calls.last.arguments, isTrue);
    });

    test('does nothing but finish when the job was switched off', () async {
      begin = false;
      bool ran = false;
      await runBackgroundRefresh(<BackgroundRefreshTask>[
        BackgroundRefreshTask(id: 'x', run: () async => ran = true),
      ]);
      expect(ran, isFalse);
      expect(calls.last.method, 'finish');
      expect(calls.last.arguments, isFalse);
    });
  });

  test('the Talk check is the only registered task so far', () {
    expect(
      backgroundRefreshTasks.map((BackgroundRefreshTask t) => t.id),
      <String>['talk.notifications'],
    );
  });
}
