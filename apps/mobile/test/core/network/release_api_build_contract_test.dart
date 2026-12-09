// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/core/network/api_config.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/validate_release_api.dart' as release_validator;

void main() {
  test('release validator decodes Flutter Dart defines', () {
    final String encoded = <String>[
      'OTHER=value',
      'API_BASE_URL=https://api.example.org',
    ].map((String value) => base64.encode(utf8.encode(value))).join(',');

    expect(release_validator.releaseApiConfigurationProblem(encoded), isNull);
  });

  test('release validator closes on absent and non-production origins', () {
    expect(
      release_validator.releaseApiConfigurationProblem(null),
      ApiConfigProblem.notConfigured,
    );

    final String loopback = base64.encode(
      utf8.encode('API_BASE_URL=http://localhost:3000'),
    );
    expect(
      release_validator.releaseApiConfigurationProblem(loopback),
      ApiConfigProblem.insecureScheme,
    );

    final String secureLoopback = base64.encode(
      utf8.encode('API_BASE_URL=https://localhost:3443'),
    );
    expect(
      release_validator.releaseApiConfigurationProblem(secureLoopback),
      ApiConfigProblem.malformed,
    );

    final String withLocalOptIn = <String>[
      'API_BASE_URL=https://api.example.org',
      'ALLOW_LOCAL_API=true',
    ].map((String value) => base64.encode(utf8.encode(value))).join(',');
    expect(
      release_validator.releaseApiConfigurationProblem(withLocalOptIn),
      isNotNull,
    );
  });

  test('release validator refuses every spelling of a local host', () {
    // Each of these reaches the developer's own machine or the emulator
    // host, never a server a shipped app can use.
    for (final String host in <String>[
      'localhost',
      'localhost.',
      'api.localhost',
      '127.0.0.1',
      '127.0.0.2',
      '127.1',
      '2130706433',
      '0x7f.0.0.1',
      '0.0.0.0',
      '10.0.2.2',
      '[::1]',
      '[::]',
      '[0:0:0:0:0:0:0:1]',
      '[::ffff:127.0.0.1]',
      '[::ffff:7f00:1]',
    ]) {
      final String encoded = base64.encode(
        utf8.encode('API_BASE_URL=https://$host'),
      );
      expect(
        release_validator.releaseApiConfigurationProblem(encoded),
        isNotNull,
        reason: host,
      );
    }
    // A public address that merely looks similar is not caught by this.
    for (final String host in <String>['api.example.org', '128.0.0.1']) {
      final String encoded = base64.encode(
        utf8.encode('API_BASE_URL=https://$host'),
      );
      expect(
        release_validator.releaseApiConfigurationProblem(encoded),
        isNull,
        reason: host,
      );
    }
  });

  test('release validator holds REQUESTS_BASE_URL to the same rule', () {
    String defines(String requests) => <String>[
      'API_BASE_URL=https://api.example.org',
      'REQUESTS_BASE_URL=$requests',
    ].map((String value) => base64.encode(utf8.encode(value))).join(',');

    expect(
      release_validator.releaseApiConfigurationProblem(
        defines('https://antrag.example.org'),
      ),
      isNull,
    );
    for (final String requests in <String>[
      'http://antrag.example.org',
      'https://localhost:8443',
      'https://10.0.2.2',
      'https://user:secret@antrag.example.org',
      'https://antrag.example.org/prefix',
      'https://antrag.example.org?x=1',
      '',
    ]) {
      expect(
        release_validator.releaseApiConfigurationProblem(defines(requests)),
        isNotNull,
        reason: requests,
      );
    }
    // Given twice, nobody can say which one the build uses.
    final String twice = <String>[
      'API_BASE_URL=https://api.example.org',
      'REQUESTS_BASE_URL=https://antrag.example.org',
      'REQUESTS_BASE_URL=https://other.example.org',
    ].map((String value) => base64.encode(utf8.encode(value))).join(',');
    expect(release_validator.releaseApiConfigurationProblem(twice), isNotNull);
  });

  test('a build without REQUESTS_BASE_URL stays valid', () {
    // The app then says that feedback is not configured; nothing is sent
    // anywhere.
    final String encoded = base64.encode(
      utf8.encode('API_BASE_URL=https://api.example.org'),
    );
    expect(release_validator.releaseApiConfigurationProblem(encoded), isNull);
  });

  test('Android release and profile builds depend on the validator', () {
    final String gradle = File('android/app/build.gradle.kts')
        .readAsStringSync();

    expect(gradle, contains('validateDistributableApiConfiguration'));
    expect(gradle, contains('preReleaseBuild'));
    expect(gradle, contains('preProfileBuild'));
    expect(gradle, contains('tool/validate_release_api.dart'));
  });

  test('iOS release and profile builds run the same validator first', () {
    final String project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();

    expect(project, contains('Validate API configuration'));
    expect(project, contains('tool/validate_release_api.dart'));
    expect(project, contains(r'$DART_DEFINES'));
  });
}
