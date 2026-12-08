// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'app_document.dart';

/// Where the copy of a shared document lives, inside the temporary directory.
const String _sharedCopiesFolder = 'campi_share';

/// Where share_plus copies a file on Android before handing it out.
const String _pluginCopiesFolder = 'share_plus';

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
  const DocumentShareService({this._temporaryDirectory, this._share});

  final Future<Directory> Function()? _temporaryDirectory;
  final Future<void> Function(ShareParams params)? _share;

  /// The share still running. A second share (a double tap) waits for it:
  /// it would otherwise empty the folder while the first share sheet is
  /// still handing its copy to another app.
  static Future<void>? _running;

  Future<void> share(AppDocument document) async {
    final Future<void>? previous = _running;
    final Completer<void> done = Completer<void>();
    _running = done.future;
    try {
      if (previous != null) await previous;
      await _shareNow(document);
    } finally {
      done.complete();
      if (identical(_running, done.future)) _running = null;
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
    final Future<void> Function(ShareParams params)? share = _share;
    if (share != null) {
      await share(params);
    } else {
      await SharePlus.instance.share(params);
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
