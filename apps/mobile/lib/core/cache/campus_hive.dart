// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../storage/backup_exclusion.dart';

final RegExp _hiveDataFile = RegExp(r'^[A-Za-z0-9_.-]+\.(?:hive|hivec)$');
final RegExp _hiveLockFile = RegExp(r'^[A-Za-z0-9_.-]+\.lock$');

/// Initializes `hive_ce` in a backup-excluded directory on iOS.
///
/// `Hive.initFlutter()` defaults to `~/Documents/`, which iOS includes in
/// iCloud and computer backups. Moving Hive into
/// `~/Library/Application Support/hive` and marking that folder excluded via
/// [BackupExclusion] keeps every encrypted box and its unencrypted key frames
/// out of device backups (Android already forbids backups globally via
/// `android:allowBackup="false"` and `data_extraction_rules.xml`).
class CampusHiveInitializer {
  CampusHiveInitializer({
    Future<Directory> Function()? supportDirectory,
    Future<Directory> Function()? documentsDirectory,
    BackupExclusion? backupExclusion,
    Future<void> Function(String? dir)? initFlutter,
  }) : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory,
       _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory,
       _backupExclusion = backupExclusion ?? const BackupExclusion(),
       _initFlutter =
           initFlutter ??
           ((String? dir) =>
               dir == null ? Hive.initFlutter() : Hive.initFlutter(dir));

  final Future<Directory> Function() _supportDirectory;
  final Future<Directory> Function() _documentsDirectory;
  final BackupExclusion _backupExclusion;
  final Future<void> Function(String? dir) _initFlutter;

  Future<void>? _initialized;

  Future<void> ensureInitialized() {
    final Future<void>? existing = _initialized;
    if (existing != null) return existing;
    final Future<void> run = _initialize().catchError((
      Object error,
      StackTrace stack,
    ) {
      _initialized = null;
      Error.throwWithStackTrace(error, stack);
    });
    _initialized = run;
    return run;
  }

  Future<void> _initialize() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      await _initFlutter(null);
      return;
    }

    final Directory support = await _supportDirectory();
    final Directory target = Directory('${support.path}/hive');
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    await _backupExclusion.exclude(target);
    await _migrateLegacyDocuments(target);
    await _initFlutter(target.path);
  }

  /// Moves existing `.hive` / `.hivec` boxes out of `~/Documents/` into
  /// [target] once so an iOS update preserves local data while removing the
  /// backed-up originals.
  Future<void> _migrateLegacyDocuments(Directory target) async {
    final Directory documents;
    try {
      documents = await _documentsDirectory();
    } catch (_) {
      return;
    }
    if (!await documents.exists() || documents.path == target.path) return;

    final Set<String> movedBaseNames = <String>{};
    await for (final FileSystemEntity entity in documents.list(
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final String name = _basename(entity);
      if (!_hiveDataFile.hasMatch(name)) continue;
      final String baseName = name.substring(0, name.lastIndexOf('.'));
      final File destination = File('${target.path}/$name');
      try {
        if (!await destination.exists()) {
          final int sourceLength = await entity.length();
          await entity.copy(destination.path);
          if (await destination.length() == sourceLength) {
            await entity.delete();
            movedBaseNames.add(baseName);
          }
        } else if (await destination.length() > 0) {
          await entity.delete();
          movedBaseNames.add(baseName);
        }
      } catch (_) {
        // Leave the source untouched and retry on next launch.
      }
    }

    if (movedBaseNames.isEmpty) return;
    await for (final FileSystemEntity entity in documents.list(
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final String name = _basename(entity);
      if (!_hiveLockFile.hasMatch(name)) continue;
      final String baseName = name.substring(0, name.lastIndexOf('.'));
      if (!movedBaseNames.contains(baseName)) continue;
      try {
        await entity.delete();
      } catch (_) {}
    }
  }

  static String _basename(FileSystemEntity entity) {
    final List<String> segments = entity.uri.pathSegments;
    for (int i = segments.length - 1; i >= 0; i--) {
      if (segments[i].isNotEmpty) return segments[i];
    }
    return '';
  }

  @visibleForTesting
  void reset() {
    _initialized = null;
  }
}

final CampusHiveInitializer _defaultInitializer = CampusHiveInitializer();

/// Shared Hive initializer used by every box in the app.
Future<void> initCampusHive() => _defaultInitializer.ensureInitialized();
