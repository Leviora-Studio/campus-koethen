// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:campus_koethen/core/cache/campus_hive.dart';
import 'package:campus_koethen/core/storage/backup_exclusion.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingBackupExclusion extends BackupExclusion {
  _RecordingBackupExclusion({this.fail = false});

  final bool fail;
  final List<String> excludedPaths = <String>[];

  @override
  Future<void> exclude(Directory folder) async {
    if (fail) throw StateError('backup exclusion refused');
    excludedPaths.add(folder.path);
  }
}

void main() {
  late Directory root;
  late Directory documents;
  late Directory support;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('campus-hive-test-');
    documents = await Directory('${root.path}/Documents').create();
    support = await Directory('${root.path}/Library/Application Support')
        .create(recursive: true);
    addTearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      if (await root.exists()) await root.delete(recursive: true);
    });
  });

  test(
    'on iOS moves Hive boxes into an excluded Application Support folder',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final File legacyBox = File(
        '${documents.path}/campus_requests_secure_v1.hive',
      )..writeAsBytesSync(<int>[1, 2, 3, 4]);
      final File legacyLock = File(
        '${documents.path}/campus_requests_secure_v1.lock',
      )..writeAsBytesSync(<int>[0]);
      final File unrelated = File('${documents.path}/notes.txt')
        ..writeAsStringSync('keep');

      final _RecordingBackupExclusion exclusion = _RecordingBackupExclusion();
      final List<String?> initializedDirs = <String?>[];
      final CampusHiveInitializer initializer = CampusHiveInitializer(
        supportDirectory: () async => support,
        documentsDirectory: () async => documents,
        backupExclusion: exclusion,
        initFlutter: (String? dir) async => initializedDirs.add(dir),
      );

      await initializer.ensureInitialized();
      // Subsequent calls reuse the completed initialization.
      await initializer.ensureInitialized();

      final String expectedDir = '${support.path}/hive';
      expect(initializedDirs, <String?>[expectedDir]);
      expect(exclusion.excludedPaths, <String>[expectedDir]);
      expect(
        File('$expectedDir/campus_requests_secure_v1.hive').readAsBytesSync(),
        <int>[1, 2, 3, 4],
      );
      expect(legacyBox.existsSync(), isFalse);
      expect(legacyLock.existsSync(), isFalse);
      expect(unrelated.existsSync(), isTrue);
    },
  );

  test(
    'on iOS refuses to initialize when backup exclusion is not confirmed',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final _RecordingBackupExclusion exclusion = _RecordingBackupExclusion(
        fail: true,
      );
      final List<String?> initializedDirs = <String?>[];
      final CampusHiveInitializer initializer = CampusHiveInitializer(
        supportDirectory: () async => support,
        documentsDirectory: () async => documents,
        backupExclusion: exclusion,
        initFlutter: (String? dir) async => initializedDirs.add(dir),
      );

      await expectLater(initializer.ensureInitialized(), throwsStateError);
      expect(initializedDirs, isEmpty);
    },
  );

  test('on Android keeps the default Hive directory', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final _RecordingBackupExclusion exclusion = _RecordingBackupExclusion();
    final List<String?> initializedDirs = <String?>[];
    final CampusHiveInitializer initializer = CampusHiveInitializer(
      supportDirectory: () async => support,
      documentsDirectory: () async => documents,
      backupExclusion: exclusion,
      initFlutter: (String? dir) async => initializedDirs.add(dir),
    );

    await initializer.ensureInitialized();

    expect(initializedDirs, <String?>[null]);
    expect(exclusion.excludedPaths, isEmpty);
  });

  test('all production Hive initializers route through initCampusHive', () {
    final List<String> files = <String>[
      'lib/core/cache/encrypted_box.dart',
      'lib/core/cache/hive_content_cache.dart',
      'lib/features/community/data/encrypted_talk_photo_cache.dart',
      'lib/features/mail/data/mail_cache.dart',
      'lib/features/requests/data/encrypted_request_store.dart',
    ];
    for (final String path in files) {
      final String source = File(path).readAsStringSync();
      expect(
        source.contains('Hive.initFlutter('),
        isFalse,
        reason: '$path must use initCampusHive instead of Hive.initFlutter',
      );
    }
  });
}
