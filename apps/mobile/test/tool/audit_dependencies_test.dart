// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import '../../tool/audit_dependencies.dart';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'dependency audit blocks high, critical and unclassified advisories',
    () {
      expect(severityBlocksBuild('HIGH'), isTrue);
      expect(severityBlocksBuild('critical'), isTrue);
      expect(severityBlocksBuild('UNKNOWN'), isTrue);
    },
  );

  test('dependency audit does not block an explicitly lower severity', () {
    expect(severityBlocksBuild('MODERATE'), isFalse);
    expect(severityBlocksBuild('LOW'), isFalse);
  });

  // The Android side ships Maven libraries of its own and of every plugin;
  // nothing audited them.
  group('the Gradle lockfile', () {
    test('lists what the release build ships, by group and artifact', () {
      expect(
        parseGradleLockfile(<String>[
          '# This is a Gradle generated file for dependency locking.',
          '# Manual edits can break the build and are not advised.',
          '# This file is expected to be part of source control.',
          'androidx.core:core:1.16.0=debugRuntimeClasspath,'
              'releaseCompileClasspath,releaseRuntimeClasspath',
          'com.google.guava:guava:33.4.0-android=releaseRuntimeClasspath',
          'junit:junit:4.13.2=debugUnitTestRuntimeClasspath',
          'org.jetbrains:annotations:23.0.0=releaseCompileClasspath',
          'empty=androidTestCompileClasspath',
          '',
        ]),
        <String, String>{
          'androidx.core:core': '1.16.0',
          'com.google.guava:guava': '33.4.0-android',
        },
      );
    });

    // An audit that skips what it cannot read reads as a clean one.
    test('refuses a line it does not understand', () {
      expect(
        () => parseGradleLockfile(<String>['androidx.core:core=release']),
        throwsFormatException,
      );
    });
  });

  // OSV answers a long list of advisories in pages. Reading only the first
  // one would let a package with many advisories pass on a harmless page.
  group('the OSV query', () {
    Map<String, Object?> query(String name) => <String, Object?>{
      'package': <String, String>{'name': name, 'ecosystem': 'Pub'},
      'version': '1.0.0',
    };

    test('follows next_page_token until a query is answered in full', () async {
      final List<Object?> sent = <Object?>[];
      final List<List<String>> hits = await osvAdvisoryIds(
        <Map<String, Object?>>[query('demo_a'), query('demo_b')],
        (String _, Object? body) async {
          sent.add(body);
          final List<Object?> queries =
              (body! as Map<String, Object?>)['queries']! as List<Object?>;
          if (sent.length == 1) {
            expect(queries, hasLength(2));
            return <String, Object?>{
              'results': <Object?>[
                <String, Object?>{
                  'vulns': <Object?>[
                    <String, Object?>{'id': 'DEMO-1'},
                  ],
                  'next_page_token': 'page-2',
                },
                <String, Object?>{},
              ],
            };
          }
          // Only the unfinished query is asked again, with its token.
          expect(queries, hasLength(1));
          final Map<String, Object?> again =
              queries.single! as Map<String, Object?>;
          expect((again['package']! as Map<String, String>)['name'], 'demo_a');
          expect(again['page_token'], 'page-2');
          return <String, Object?>{
            'results': <Object?>[
              <String, Object?>{
                'vulns': <Object?>[
                  <String, Object?>{'id': 'DEMO-2'},
                ],
              },
            ],
          };
        },
      );

      expect(sent, hasLength(2));
      expect(hits, <List<String>>[
        <String>['DEMO-1', 'DEMO-2'],
        <String>[],
      ]);
    });

    test('paging that never ends fails the audit instead of passing', () async {
      await expectLater(
        osvAdvisoryIds(
          <Map<String, Object?>>[query('demo_a')],
          (String _, Object? _) async => <String, Object?>{
            'results': <Object?>[
              <String, Object?>{'next_page_token': 'again'},
            ],
          },
        ),
        throwsFormatException,
      );
    });

    test('an answer for fewer queries than asked fails the audit', () async {
      await expectLater(
        osvAdvisoryIds(
          <Map<String, Object?>>[query('demo_a'), query('demo_b')],
          (String _, Object? _) async => <String, Object?>{
            'results': <Object?>[<String, Object?>{}],
          },
        ),
        throwsFormatException,
      );
    });
  });

  group('process exit code', () {
    test('exits non-zero (2) when pubspec.lock is missing so CI cannot pass silently', () async {
      final Directory temp = await Directory.systemTemp.createTemp(
        'audit_deps_test_',
      );
      addTearDown(() => temp.delete(recursive: true));
      final String script = File('tool/audit_dependencies.dart').absolute.path;
      final ProcessResult result = await Process.run('dart', <String>[
        'run',
        script,
      ], workingDirectory: temp.path);
      expect(result.exitCode, 2);
    });
  });
}
