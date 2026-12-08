// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps a folder of the app out of the iOS device backup (iCloud and
/// computer), contents included.
///
/// Android needs nothing: the app allows no backup at all
/// (`android:allowBackup="false"` and `data_extraction_rules.xml`).
class BackupExclusion {
  const BackupExclusion();

  static const MethodChannel channel = MethodChannel(
    'campus_koethen/backup_exclusion',
  );

  /// Throws when iOS did not confirm the exclusion.
  Future<void> exclude(Directory folder) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    await channel.invokeMethod<void>('exclude', folder.path);
  }
}
