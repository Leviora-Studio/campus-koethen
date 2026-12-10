// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Checks every locked Dart/Flutter dependency, and every Maven library the
/// Android release build ships (`android/app/gradle.lockfile`), against the
/// OSV database.
///
/// `pnpm audit --audit-level high` guards the Node side of the repository and
/// nothing guarded the Dart side (S-12) — even though `enough_mail`, `dio`,
/// `flutter_secure_storage`, `hive_ce` and `url_launcher` are precisely the
/// packages that touch credentials and personal content.
///
/// Uses the public OSV batch API rather than a downloaded scanner binary: no
/// extra binary to pin, verify and keep current, and the query needs nothing
/// but the lockfile that is already in the repository. Only package names and
/// versions leave the runner — no source, no lockfile hashes.
///
/// Exit codes:
///
/// * `0` — no advisory at or above the requested severity.
/// * `1` — at least one advisory. Every finding is printed with its id, the
///   package and a link.
/// * `2` — the audit could not be completed (lockfile unreadable, OSV
///   unreachable, unexpected response). Deliberately NOT `0`: an audit that
///   did not run must never read as an audit that found nothing.
///
/// Not covered: the native iOS code of the plugins. Flutter resolves it per
/// build, and the repository holds no lockfile for it (`ios/Podfile.lock`
/// lists only Flutter itself), so there is nothing fixed to ask OSV about.
///
/// `--allow-network-failure` downgrades exit code 2 to a warning, for a run
/// that must not be blocked by an outage of a third-party service. The default
/// is to fail, because that is the honest reading.
library;

import 'dart:convert';
import 'dart:io';

const String _osvBatchUrl = 'https://api.osv.dev/v1/querybatch';
const String _osvVulnUrl = 'https://api.osv.dev/v1/vulns';

/// Severities that fail the build, mirroring `--audit-level high` on the Node
/// side. `UNKNOWN` also blocks deliberately: an advisory whose detail lookup
/// failed or whose source supplied no trusted classification must never be
/// mistaken for a clean dependency set.
const Set<String> _blocking = <String>{'HIGH', 'CRITICAL', 'UNKNOWN'};

/// Public for the regression test; the audit itself remains a standalone tool.
bool severityBlocksBuild(String severity) =>
    _blocking.contains(severity.toUpperCase());

/// Where the Android release build's Maven libraries are locked.
const String gradleLockfilePath = 'android/app/gradle.lockfile';

/// The Gradle configuration whose libraries end up in the shipped app.
const String _shippedConfiguration = 'releaseRuntimeClasspath';

/// OSV answers at most this many queries in one batch.
const int _osvBatchLimit = 1000;

Future<void> main(List<String> args) async {
  exitCode = await runAudit(args);
}

/// Runs the dependency audit and returns its process exit code (`0`, `1`, `2`).
Future<int> runAudit(List<String> args) async {
  final bool allowNetworkFailure = args.contains('--allow-network-failure');

  final File lockfile = File('pubspec.lock');
  if (!lockfile.existsSync()) {
    stderr.writeln('audit: pubspec.lock not found — run from apps/mobile.');
    return 2;
  }

  final Map<String, String> packages;
  try {
    packages = _parseLockfile(lockfile.readAsLinesSync());
  } catch (error) {
    stderr.writeln('audit: could not read pubspec.lock: $error');
    return 2;
  }
  if (packages.isEmpty) {
    stderr.writeln('audit: pubspec.lock listed no hosted packages.');
    return 2;
  }

  final File gradleLockfile = File(gradleLockfilePath);
  if (!gradleLockfile.existsSync()) {
    stderr.writeln(
      'audit: $gradleLockfilePath not found — in android/, run '
      '`./gradlew :app:dependencies --write-locks`.',
    );
    return 2;
  }
  final Map<String, String> libraries;
  try {
    libraries = parseGradleLockfile(gradleLockfile.readAsLinesSync());
  } catch (error) {
    stderr.writeln('audit: could not read $gradleLockfilePath: $error');
    return 2;
  }
  if (libraries.isEmpty) {
    stderr.writeln(
      'audit: $gradleLockfilePath listed nothing for $_shippedConfiguration.',
    );
    return 2;
  }

  final List<_Dependency> dependencies = <_Dependency>[
    for (final MapEntry<String, String> entry in packages.entries)
      _Dependency('Pub', entry.key, entry.value),
    for (final MapEntry<String, String> entry in libraries.entries)
      _Dependency('Maven', entry.key, entry.value),
  ];
  stdout.writeln(
    'audit: querying OSV for ${packages.length} packages and '
    '${libraries.length} Android libraries…',
  );

  final List<List<String>> hits;
  try {
    hits = await _queryOsv(dependencies);
  } catch (error) {
    stderr.writeln('audit: OSV query failed: $error');
    if (allowNetworkFailure) {
      stderr.writeln('audit: continuing because --allow-network-failure.');
      return 0;
    }
    return 2;
  }

  bool blocked = false;
  for (int i = 0; i < hits.length; i++) {
    if (hits[i].isEmpty) continue;
    final _Dependency dependency = dependencies[i];
    for (final String id in hits[i]) {
      final String severity = await _severityOf(id);
      final bool blocks = severityBlocksBuild(severity);
      blocked = blocked || blocks;
      stdout.writeln(
        '${blocks ? 'BLOCKING' : 'advisory'} $severity  '
        '${dependency.ecosystem} ${dependency.name} ${dependency.version}  '
        '$id  https://osv.dev/vulnerability/$id',
      );
    }
  }

  if (blocked) {
    stderr.writeln(
      'audit: at least one HIGH/CRITICAL or unclassified advisory — failing.',
    );
    return 1;
  }
  stdout.writeln('audit: no HIGH/CRITICAL advisories.');
  return 0;
}

/// Name → version for every `hosted` package in the lockfile.
///
/// Deliberately a small line scanner rather than a YAML dependency: this runs
/// before `pub get` has necessarily produced anything, and adding a package to
/// audit the packages is its own kind of problem.
Map<String, String> _parseLockfile(List<String> lines) {
  final Map<String, String> packages = <String, String>{};
  String? current;
  bool inPackages = false;
  bool isHosted = false;

  for (final String line in lines) {
    if (line.startsWith('packages:')) {
      inPackages = true;
      continue;
    }
    if (!inPackages) continue;
    // A new top-level key ends the packages block.
    if (line.isNotEmpty && !line.startsWith(' ')) break;

    final RegExpMatch? name = RegExp(r'^  ([A-Za-z0-9_]+):$').firstMatch(line);
    if (name != null) {
      current = name.group(1);
      isHosted = false;
      continue;
    }
    if (current == null) continue;
    if (line.trim() == 'source: hosted') {
      isHosted = true;
      continue;
    }
    final RegExpMatch? version = RegExp(r'^    version: "?([^"]+)"?$')
        .firstMatch(line);
    if (version != null && isHosted) {
      packages[current] = version.group(1)!;
      current = null;
    }
  }
  return packages;
}

/// Group and artifact (`androidx.core:core`) → version for every library
/// the release build ships, from a Gradle dependency lockfile.
///
/// Libraries only a debug build, a test or the compiler sees are left out:
/// they never reach a phone. A line that is neither a comment, the `empty=`
/// list nor `group:artifact:version=configurations` fails the whole read,
/// because an audit that skipped it would read as a clean one.
Map<String, String> parseGradleLockfile(List<String> lines) {
  final RegExp entry = RegExp(r'^([^:=\s]+):([^:=\s]+):([^:=\s]+)=(.*)$');
  final Map<String, String> libraries = <String, String>{};
  for (final String raw in lines) {
    final String line = raw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith('empty=')) {
      continue;
    }
    final RegExpMatch? match = entry.firstMatch(line);
    if (match == null) {
      throw FormatException('unexpected lockfile line', line);
    }
    if (!match.group(4)!.split(',').contains(_shippedConfiguration)) continue;
    libraries['${match.group(1)}:${match.group(2)}'] = match.group(3)!;
  }
  return libraries;
}

/// One locked dependency, as OSV names it.
class _Dependency {
  const _Dependency(this.ecosystem, this.name, this.version);

  final String ecosystem;
  final String name;
  final String version;
}

/// Batch queries for every dependency. Returns the advisory ids per
/// dependency, in the order the dependencies were given.
Future<List<List<String>>> _queryOsv(List<_Dependency> dependencies) =>
    osvAdvisoryIds(<Map<String, Object?>>[
      for (final _Dependency dependency in dependencies)
        <String, Object?>{
          'package': <String, String>{
            'name': dependency.name,
            'ecosystem': dependency.ecosystem,
          },
          'version': dependency.version,
        },
    ], _postJson);

/// How often one query may answer "there is more". Far above what any real
/// package needs; an answer that keeps paging past it is not trusted.
const int _osvMaxPages = 50;

/// The advisory ids OSV knows for each of [queries], in their order.
///
/// OSV answers a long list in pages: a result that carries `next_page_token`
/// is incomplete, and the query is asked again with that token until it is
/// not. Reading only the first page would let a package with many advisories
/// pass on a page of harmless ones.
///
/// Public for the regression test, with [post] as the transport.
Future<List<List<String>>> osvAdvisoryIds(
  List<Map<String, Object?>> queries,
  Future<Map<String, Object?>> Function(String url, Object? body) post,
) async {
  final List<List<String>> hits = <List<String>>[
    for (int i = 0; i < queries.length; i++) <String>[],
  ];
  // Which query still has to be asked, and from which page on.
  List<(int, String?)> pending = <(int, String?)>[
    for (int i = 0; i < queries.length; i++) (i, null),
  ];
  for (int page = 0; pending.isNotEmpty; page++) {
    if (page >= _osvMaxPages) {
      throw const FormatException('OSV kept answering with further pages');
    }
    final List<(int, String?)> unfinished = <(int, String?)>[];
    for (int start = 0; start < pending.length; start += _osvBatchLimit) {
      final List<(int, String?)> batch = pending.sublist(
        start,
        (start + _osvBatchLimit).clamp(0, pending.length),
      );
      final Map<String, Object?> decoded = await post(
        _osvBatchUrl,
        <String, Object?>{
          'queries': <Map<String, Object?>>[
            for (final (int index, String? token) in batch)
              <String, Object?>{...queries[index], 'page_token': ?token},
          ],
        },
      );
      final Object? results = decoded['results'];
      if (results is! List || results.length != batch.length) {
        throw const FormatException('OSV did not answer every query');
      }
      for (int i = 0; i < batch.length; i++) {
        final Object? result = results[i];
        if (result is! Map) continue;
        final Object? vulns = result['vulns'];
        if (vulns is List) {
          hits[batch[i].$1].addAll(<String>[
            for (final Object? vuln in vulns)
              if (vuln is Map && vuln['id'] is String) vuln['id'] as String,
          ]);
        }
        final Object? token = result['next_page_token'];
        if (token is String && token.isNotEmpty) {
          unfinished.add((batch[i].$1, token));
        }
      }
    }
    pending = unfinished;
  }
  return hits;
}

/// The severity OSV assigns to [id], or `UNKNOWN`.
Future<String> _severityOf(String id) async {
  try {
    final Map<String, Object?> vuln = await _getJson('$_osvVulnUrl/$id');
    final Object? specific = vuln['database_specific'];
    if (specific is Map && specific['severity'] is String) {
      return (specific['severity'] as String).toUpperCase();
    }
    // OSV's generic `severity.score` can be a full CVSS vector rather than a
    // numeric score. This tool does not implement its own CVSS calculator;
    // returning UNKNOWN makes the caller fail closed instead of silently
    // accepting a potentially high advisory.
    return 'UNKNOWN';
  } catch (_) {
    return 'UNKNOWN';
  }
}

Future<Map<String, Object?>> _postJson(String url, Object? body) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientRequest request = await client.postUrl(Uri.parse(url));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
    final HttpClientResponse response = await request.close();
    // Awaited inside the try: the client must not be closed before the body
    // has been read.
    return await _decode(url, response);
  } finally {
    client.close();
  }
}

Future<Map<String, Object?>> _getJson(String url) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientResponse response = await (await client.getUrl(
      Uri.parse(url),
    )).close();
    return await _decode(url, response);
  } finally {
    client.close();
  }
}

Future<Map<String, Object?>> _decode(
  String url,
  HttpClientResponse response,
) async {
  final String text = await response.transform(utf8.decoder).join();
  if (response.statusCode != 200) {
    throw HttpException('$url answered ${response.statusCode}');
  }
  final Object? decoded = jsonDecode(text);
  if (decoded is! Map<String, Object?>) {
    throw FormatException('$url did not answer with an object');
  }
  return decoded;
}
