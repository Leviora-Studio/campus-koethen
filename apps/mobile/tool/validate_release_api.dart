// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/core/network/api_config.dart';

/// Validates the origins embedded by Flutter's comma-separated, base64 Dart
/// defines: `API_BASE_URL`, and `REQUESTS_BASE_URL` when the build names one.
/// Distributable builds never permit the local HTTP exception.
ApiConfigProblem? releaseApiConfigurationProblem(String? dartDefines) {
  if (dartDefines == null || dartDefines.isEmpty) {
    return ApiConfigProblem.notConfigured;
  }

  String? baseUrl;
  String? requestsBaseUrl;
  try {
    for (final String encoded in dartDefines.split(',')) {
      if (encoded.isEmpty) continue;
      final String decoded = utf8.decode(base64.decode(encoded));
      final int separator = decoded.indexOf('=');
      if (separator <= 0) return ApiConfigProblem.malformed;
      final String key = decoded.substring(0, separator);
      final String value = decoded.substring(separator + 1);
      if (key == 'ALLOW_LOCAL_API') {
        if (value.trim().toLowerCase() != 'false') {
          return ApiConfigProblem.insecureScheme;
        }
        continue;
      }
      if (key == 'REQUESTS_BASE_URL') {
        if (requestsBaseUrl != null) return ApiConfigProblem.malformed;
        requestsBaseUrl = value;
        continue;
      }
      if (key != 'API_BASE_URL') continue;
      if (baseUrl != null) return ApiConfigProblem.malformed;
      baseUrl = value;
    }
  } on FormatException {
    return ApiConfigProblem.malformed;
  }

  return ApiConfig.validateBaseUrl(
        baseUrl ?? '',
        isExplicitlyConfigured: baseUrl != null,
        allowLoopback: false,
      ) ??
      requestsOriginProblem(requestsBaseUrl);
}

/// Validates the origin feedback is sent to, when the build names one.
///
/// A build without `REQUESTS_BASE_URL` is valid: the app then says that
/// feedback is not configured and sends nothing. A build that names one is
/// held to the rule of the Campus API origin: one exact HTTPS origin, never
/// a local address. Feedback can carry a name, and the status link the
/// server answers with is a secret; neither may go to a development host.
ApiConfigProblem? requestsOriginProblem(String? requestsBaseUrl) =>
    requestsBaseUrl == null
    ? null
    : ApiConfig.validateBaseUrl(
        requestsBaseUrl,
        isExplicitlyConfigured: true,
        allowLoopback: false,
      );

ApiConfigProblem? _directApiConfigurationProblem(
  String? baseUrl,
  String? requestsBaseUrl,
) =>
    ApiConfig.validateBaseUrl(
      baseUrl ?? '',
      isExplicitlyConfigured: baseUrl != null,
      allowLoopback: false,
    ) ??
    requestsOriginProblem(requestsBaseUrl);

void main(List<String> arguments) {
  final List<String> dartDefineArguments = arguments
      .where((String value) => value.startsWith('--dart-defines='))
      .toList(growable: false);
  final List<String> directArguments = arguments
      .where((String value) => value.startsWith('--api-base-url='))
      .toList(growable: false);
  final List<String> requestsArguments = arguments
      .where((String value) => value.startsWith('--requests-base-url='))
      .toList(growable: false);

  if (dartDefineArguments.length + directArguments.length != 1 ||
      requestsArguments.length > directArguments.length ||
      arguments.length !=
          dartDefineArguments.length +
              directArguments.length +
              requestsArguments.length) {
    stderr.writeln(
      'Expected exactly one --dart-defines=… argument, or one '
      '--api-base-url=… with an optional --requests-base-url=….',
    );
    exitCode = 64;
    return;
  }

  final ApiConfigProblem? problem;
  if (dartDefineArguments.isNotEmpty) {
    problem = releaseApiConfigurationProblem(
      dartDefineArguments.single.substring('--dart-defines='.length),
    );
  } else {
    problem = _directApiConfigurationProblem(
      directArguments.single.substring('--api-base-url='.length),
      requestsArguments.isEmpty
          ? null
          : requestsArguments.single.substring('--requests-base-url='.length),
    );
  }

  if (problem != null) {
    stderr.writeln(
      'Distributable builds require API_BASE_URL, and REQUESTS_BASE_URL when '
      'it is set, to be one exact HTTPS origin each (no credentials, path, '
      'query, fragment, or local address).',
    );
    stderr.writeln('Configuration rejected: ${problem.name}.');
    exitCode = 78;
    return;
  }

  stdout.writeln('Release origins are valid.');
}
