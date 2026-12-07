// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_entry.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_favourite_store.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_gateway.dart';

class InMemoryNextcloudFavouriteStore implements NextcloudFavouriteStore {
  Set<String> value = <String>{};
  int clears = 0;

  @override
  Future<void> clear() async {
    clears++;
    value = <String>{};
  }

  @override
  Future<Set<String>> read(NextcloudAccount account) async =>
      Set<String>.unmodifiable(value);

  @override
  Future<void> write(NextcloudAccount account, Set<String> paths) async {
    value = <String>{...paths};
  }
}

class InMemoryNextcloudCredentialStore implements NextcloudCredentialStore {
  NextcloudCredential? value;
  int clears = 0;

  /// The next this many reads fail like an unavailable keychain.
  int failingReads = 0;

  @override
  Future<void> clear() async {
    clears++;
    value = null;
  }

  @override
  Future<NextcloudCredential?> read() async {
    if (failingReads > 0) {
      failingReads--;
      throw const NextcloudFailure(
        NextcloudFailureKind.secureStorageUnavailable,
      );
    }
    return value;
  }

  @override
  Future<void> write(NextcloudCredential credential) async {
    value = credential;
  }
}

class FakeNextcloudGateway implements NextcloudGateway {
  var revokeCalls = 0;
  Object? revokeError;
  List<NextcloudEntry> entries = const <NextcloudEntry>[];
  AppDocument? document;
  NextcloudCredential? loginCredential;
  final List<String> listedPaths = <String>[];
  final List<String> deletedPaths = <String>[];
  final List<String> uploadedDirectories = <String>[];

  /// When set, a delete fails with it instead of removing the entry.
  Object? deleteError;
  @override
  Future<NextcloudLoginStart> startLogin() async => NextcloudLoginStart(
    loginUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/flow/test'),
    pollUri: Uri.parse('https://cloud.hs-anhalt.de/login/v2/poll'),
    pollToken: 'fake-poll-token',
  );

  /// When set, a login waits for it, as for someone still in the browser.
  /// Its cancellation ends it as Login Flow v2 does.
  Completer<NextcloudCredential>? pendingLogin;

  @override
  Future<NextcloudCredential> completeLogin(
    NextcloudLoginStart start, {
    required Future<void> canceled,
  }) async {
    final Completer<NextcloudCredential>? pending = pendingLogin;
    if (pending != null) {
      return Future.any(<Future<NextcloudCredential>>[
        pending.future,
        canceled.then<NextcloudCredential>(
          (_) => throw const NextcloudFailure(NextcloudFailureKind.canceled),
        ),
      ]);
    }
    return loginCredential ?? (throw StateError('No fake login configured'));
  }

  @override
  Future<void> revoke(NextcloudCredential credential) async {
    revokeCalls++;
    if (revokeError != null) throw revokeError!;
  }

  @override
  Future<List<NextcloudEntry>> listFolder(
    NextcloudCredential credential,
    String path,
  ) async {
    listedPaths.add(path);
    return entries;
  }

  @override
  Future<AppDocument> downloadFile(
    NextcloudCredential credential,
    NextcloudEntry entry, {
    NextcloudDownloadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    final AppDocument result =
        document ?? (throw StateError('No fake document configured'));
    onProgress?.call(result.bytes.length, result.bytes.length);
    return result;
  }

  @override
  Future<void> uploadFile(
    NextcloudCredential credential, {
    required String directoryPath,
    required NextcloudUploadFile file,
    NextcloudUploadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    uploadedDirectories.add(directoryPath);
    onProgress?.call(file.length, file.length);
  }

  @override
  Future<void> deleteEntry(
    NextcloudCredential credential,
    NextcloudEntry entry,
  ) async {
    if (deleteError != null) throw deleteError!;
    deletedPaths.add(entry.path);
  }
}
