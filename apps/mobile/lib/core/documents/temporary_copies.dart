// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'document_share_service.dart';

/// A random (version 4) UUID, as Java's `UUID.randomUUID()` and Dart's
/// `Uuid().v4()` write it.
const String _uuidV4 =
    '[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}';

/// A random UUID or one derived from a name (version 3), as Java's
/// `UUID.nameUUIDFromBytes` writes it.
const String _uuidV3OrV4 =
    '[0-9a-f]{8}-[0-9a-f]{4}-[34][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}';

/// Picker copies in the cache directory (Android `getCacheDir`): image_picker
/// copies a pick into a folder named by a random UUID, file_selector into one
/// named by a UUID derived from the picked URI, share_plus did the former
/// for documents shared by earlier releases, and the camera plugin may write
/// into a `camera` folder.
final RegExp _uuidFolder = RegExp('^(?:$_uuidV3OrV4|camera)\$');

/// A camera photo or video: `File.createTempFile(uuid, suffix)`, Android
/// camera plugin captures (`CAP<num>.<ext>`), a photo image_picker scaled
/// down, or a temporary GPS-stripping copy from `PhotoLocationBridge.kt`
/// (`photo-<num>[.<ext>]`).
final RegExp _cacheFile = RegExp(
  '^(?:$_uuidV4-?[0-9]+\\.[A-Za-z0-9]+|CAP-?[0-9]+\\.[A-Za-z0-9]+|scaled_.+|photo--?[0-9]+(?:\\.[A-Za-z0-9]+)?)\$',
);

/// iOS image_picker: `NSTemporaryDirectory()/image_picker_<GUID>.<ext>`.
final RegExp _iosPickerFile = RegExp(
  r'^image_picker_[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}',
);

/// iOS file_selector imports a document into `tmp/<bundle id>-Inbox`, and
/// `camera_avfoundation` writes captured chat photos under `tmp/camera/`.
final RegExp _iosInboxFolder = RegExp(r'^(?:.+-Inbox|camera)$');

/// A voice message being recorded: `File.createTempFile("voice-", ".m4a")`
/// in the Android cache (`VoiceRecorderBridge.kt`); older Android releases
/// may write a negative number …
final RegExp _androidVoiceRecording = RegExp(r'^voice--?[0-9]+\.m4a$');

/// … and `tmp/voice-<UUID>.m4a` on iOS (`AppDelegate.swift`).
final RegExp _iosVoiceRecording = RegExp(
  r'^voice-[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}\.m4a$',
);

/// Matches nothing; stands in for a kind of copy the sweep leaves alone.
final RegExp _nothing = RegExp(r'(?!)');

/// The iOS `tmp` directory of the app's container. Elsewhere (desktop, the
/// test runner) the system temporary directory is shared with every other
/// program and is left alone.
Directory? _iosTemporaryDirectory() =>
    Platform.isIOS ? Directory.systemTemp : null;

/// Removes the plaintext copies a run of the app leaves in its temporary
/// directories: shared documents ([clearSharedDocumentCopies]) and what the
/// platform pickers copied before handing over a path, a mail attachment or a
/// chat photo.
///
/// Only at app start and with a complete deletion: while the app runs, a
/// composer may still hold a picked file until it is sent. Only names these
/// copies get are touched. Never fails: a copy that cannot be removed now goes
/// with the next try.
///
/// [voiceRecordings] also removes voice messages an earlier run was
/// recording when it ended. Only at app start: a complete deletion runs in a
/// live app, where one may be recording right now.
Future<void> clearTemporaryPlaintextCopies({
  Future<Directory> Function() temporaryDirectory = getTemporaryDirectory,
  Directory? Function() systemTemporaryDirectory = _iosTemporaryDirectory,
  bool voiceRecordings = false,
}) async {
  await clearSharedDocumentCopies(temporaryDirectory);
  try {
    await _removeMatching(
      await temporaryDirectory(),
      folders: _uuidFolder,
      files: _cacheFile,
      alsoFiles: voiceRecordings ? _androidVoiceRecording : _nothing,
    );
  } catch (_) {
    // Missing platform support (tests) or a file in use; see above.
  }
  try {
    final Directory? systemTemporary = systemTemporaryDirectory();
    if (systemTemporary == null) return;
    await _removeMatching(
      systemTemporary,
      folders: _iosInboxFolder,
      files: _iosPickerFile,
      alsoFiles: voiceRecordings ? _iosVoiceRecording : _nothing,
    );
  } catch (_) {
    // See above.
  }
}

Future<void> _removeMatching(
  Directory directory, {
  required RegExp folders,
  required RegExp files,
  required RegExp alsoFiles,
}) async {
  if (!await directory.exists()) return;
  await for (final FileSystemEntity entity in directory.list(
    followLinks: false,
  )) {
    try {
      final String name = entity.uri.pathSegments.lastWhere(
        (String segment) => segment.isNotEmpty,
        orElse: () => '',
      );
      if (name.isEmpty) continue;
      if (entity is Directory && folders.hasMatch(name)) {
        await entity.delete(recursive: true);
      } else if (entity is File &&
          (files.hasMatch(name) || alsoFiles.hasMatch(name))) {
        await entity.delete();
      }
    } on FileSystemException {
      // In use or already gone; the next start tries again.
    }
  }
}

/// [clearTemporaryPlaintextCopies] for a complete deletion (after active
/// recordings have been cancelled).
final Provider<Future<void> Function()>
temporaryPlaintextCopiesCleanerProvider = Provider<Future<void> Function()>(
  (Ref ref) =>
      () => clearTemporaryPlaintextCopies(voiceRecordings: true),
);
