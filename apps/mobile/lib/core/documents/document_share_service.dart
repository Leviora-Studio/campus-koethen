// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'app_document.dart';

/// Where the copy of a shared document lives, inside the temporary directory.
const String _sharedCopiesFolder = 'campi_share';

/// Where share_plus copies a file on Android before handing it out.
const String _pluginCopiesFolder = 'share_plus';

/// How long a share sheet may stay without reporting back before the next
/// share may begin.
const Duration kShareSheetTimeout = Duration(minutes: 1);

/// Shares a downloaded document through the OS share sheet.
///
/// Sharing needs a file, and that file is a plaintext copy of what is
/// otherwise kept only in memory or encrypted: a grade report, a mail
/// attachment. It is therefore written to a folder of its own, which is
/// emptied before the next share, at the next app start and with a complete
/// deletion ([clearSharedDocumentCopies]).
///
/// The name is sanitised first. The name of a mail attachment, a Moodle file
/// or a case document is chosen by whoever sent it, and a `..` in there would
/// put the bytes outside that folder (`safeDocumentFilename`).
class DocumentShareService {
  const DocumentShareService({
    this._temporaryDirectory,
    this._share,
    this._shareResult,
    this._sheetTimeout = kShareSheetTimeout,
  });

  final Future<Directory> Function()? _temporaryDirectory;
  final Future<void> Function(ShareParams params)? _share;
  final Future<ShareResult> Function(ShareParams params)? _shareResult;
  final Duration _sheetTimeout;

  /// The share still running. A second share (a double tap) is dropped: it
  /// would otherwise empty the folder while the first share sheet is still
  /// handing its copy to another app, and waiting for it opened a second
  /// sheet once the first one was closed.
  ///
  /// share_plus does not always learn that its sheet was closed, so a share
  /// counts as running for at most [kShareSheetTimeout]. While a sheet is
  /// open it covers the share button anyway.
  static Future<void>? _running;

  Future<void> share(AppDocument document) async {
    if (_running != null) return;
    final Future<void> run = _shareNow(document);
    _running = run;
    try {
      await run.timeout(_sheetTimeout);
    } on TimeoutException {
      // The sheet may still be open; nothing failed.
    } finally {
      if (identical(_running, run)) _running = null;
    }
  }

  Future<void> _shareNow(AppDocument document) async {
    final Future<Directory> Function() temporary =
        _temporaryDirectory ?? getTemporaryDirectory;
    await clearSharedDocumentCopies(temporary);
    final Directory folder = await Directory(
      '${(await temporary()).path}/$_sharedCopiesFolder',
    ).create(recursive: true);
    final File copy = File(
      '${folder.path}/${safeDocumentFilename(document.filename)}',
    );
    await copy.writeAsBytes(document.bytes, flush: true);
    final ShareParams params = ShareParams(
      files: <XFile>[XFile(copy.path, mimeType: document.mediaType)],
    );
    try {
      final Future<void> Function(ShareParams params)? share = _share;
      if (share != null) {
        await share(params);
        return;
      }
      final Future<ShareResult> Function(ShareParams params)? shareResult =
          _shareResult;
      final ShareResult result = shareResult != null
          ? await shareResult(params)
          : await SharePlus.instance.share(params);
      if (result.status == ShareResultStatus.dismissed) {
        await clearSharedDocumentCopies(temporary);
      }
    } catch (_) {
      await clearSharedDocumentCopies(temporary);
      rethrow;
    }
  }
}

/// Removes the copies of shared documents, this app's and share_plus's own.
/// Never fails: a copy that cannot be removed now goes with the next try.
Future<void> clearSharedDocumentCopies([
  Future<Directory> Function() temporaryDirectory = getTemporaryDirectory,
]) async {
  try {
    final String base = (await temporaryDirectory()).path;
    for (final String folder in <String>[
      _sharedCopiesFolder,
      _pluginCopiesFolder,
    ]) {
      final Directory directory = Directory('$base/$folder');
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  } catch (_) {
    // Missing platform support (tests) or a file in use; see above.
  }
}

/// [clearSharedDocumentCopies] for signing out of a single service: a copy
/// may be a grade report or an attachment of that service, and none is still
/// needed once no share sheet is open.
final Provider<Future<void> Function()> sharedDocumentCopiesCleanerProvider =
    Provider<Future<void> Function()>(
      (Ref ref) =>
          () => clearSharedDocumentCopies(),
    );
