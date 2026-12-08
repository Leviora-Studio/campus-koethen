// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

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
}
