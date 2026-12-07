// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/documents/app_document.dart';
import '../data/nextcloud_dav_gateway.dart';
import '../data/nextcloud_upload_picker.dart';
import '../data/secure_nextcloud_credential_store.dart';
import '../data/secure_nextcloud_favourite_store.dart';
import '../domain/nextcloud_account.dart';
import '../domain/nextcloud_contact_image.dart';
import '../domain/nextcloud_entry.dart';
import '../domain/nextcloud_failure.dart';
import '../domain/nextcloud_favourite_store.dart';
import '../domain/nextcloud_gateway.dart';
import '../domain/nextcloud_profile.dart';

final Provider<NextcloudProfile> nextcloudProfileProvider =
    Provider<NextcloudProfile>((Ref ref) => const NextcloudProfile());

final Provider<NextcloudCredentialStore> nextcloudCredentialStoreProvider =
    Provider<NextcloudCredentialStore>(
      (Ref ref) => SecureNextcloudCredentialStore(),
    );

final Provider<NextcloudFavouriteStore> nextcloudFavouriteStoreProvider =
    Provider<NextcloudFavouriteStore>(
      (Ref ref) => SecureNextcloudFavouriteStore(),
    );

final _nextcloudDavGatewayProvider = Provider<NextcloudDavGateway>(
  (ref) => NextcloudDavGateway(profile: ref.watch(nextcloudProfileProvider)),
);

final nextcloudGatewayProvider = Provider<NextcloudGateway>(
  (ref) => ref.watch(_nextcloudDavGatewayProvider),
);

final nextcloudContactImagesProvider = Provider<NextcloudContactImages>(
  (ref) => ref.watch(_nextcloudDavGatewayProvider),
);

final Provider<NextcloudUploadPicker> nextcloudUploadPickerProvider =
    Provider<NextcloudUploadPicker>(
      (Ref ref) => const SystemNextcloudUploadPicker(),
    );

/// The Nextcloud session that work runs in.
///
/// [state] counts sessions; listeners rebuild when it moves. A logout first
/// [end]s the current session — running transfers are cancelled and later
/// steps refuse to go on — while it is still revoking on the server, and
/// [advance]s once the local data is gone.
class NextcloudSessionGeneration extends Notifier<int> {
  Completer<void> _ended = Completer<void>();

  @override
  int build() => 0;

  /// Completes when the current session ends.
  Future<void> get ended => _ended.future;

  /// Whether work begun in [generation] may still go on.
  bool isCurrent(int generation) => generation == state && !_ended.isCompleted;

  /// Ends the current session's work without moving to the next session yet.
  void end() {
    if (!_ended.isCompleted) _ended.complete();
  }

  void advance() {
    end();
    _ended = Completer<void>();
    state++;
  }
}

final NotifierProvider<NextcloudSessionGeneration, int>
nextcloudSessionGenerationProvider =
    NotifierProvider<NextcloudSessionGeneration, int>(
      NextcloudSessionGeneration.new,
    );

final nextcloudFolderProvider = FutureProvider.autoDispose
    .family<List<NextcloudEntry>, String>((Ref ref, String path) async {
      ref.watch(nextcloudSessionGenerationProvider);
      final NextcloudCredential? credential = await ref
          .watch(nextcloudCredentialStoreProvider)
          .read();
      if (credential == null) {
        throw const NextcloudFailure(NextcloudFailureKind.notConnected);
      }
      return ref.watch(nextcloudGatewayProvider).listFolder(credential, path);
    });

class NextcloudFileService {
  const NextcloudFileService(this._ref);

  final Ref _ref;

  Future<AppDocument> download(
    NextcloudEntry entry, {
    NextcloudDownloadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    final _Session session = await _session();
    final AppDocument document = await _whileCurrent(
      session,
      () => _ref
          .read(nextcloudGatewayProvider)
          .downloadFile(
            session.credential,
            entry,
            onProgress: onProgress,
            canceled: _untilEnded(session, canceled),
          ),
    );
    _ensureCurrent(session);
    return document;
  }

  Future<void> upload(
    String directoryPath,
    NextcloudUploadFile file, {
    NextcloudUploadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    final _Session session = await _session();
    await _whileCurrent(
      session,
      () => _ref
          .read(nextcloudGatewayProvider)
          .uploadFile(
            session.credential,
            directoryPath: directoryPath,
            file: file,
            onProgress: onProgress,
            canceled: _untilEnded(session, canceled),
          ),
    );
    _ensureCurrent(session);
  }

  Future<void> delete(NextcloudEntry entry) async {
    final _Session session = await _session();
    await _ref
        .read(nextcloudGatewayProvider)
        .deleteEntry(session.credential, entry);
    _ensureCurrent(session);
  }

  NextcloudSessionGeneration get _sessions =>
      _ref.read(nextcloudSessionGenerationProvider.notifier);

  Future<_Session> _session() async {
    final int generation = _ref.read(nextcloudSessionGenerationProvider);
    final Future<void> ended = _sessions.ended;
    final NextcloudCredential? credential = await _ref
        .read(nextcloudCredentialStoreProvider)
        .read();
    if (credential == null) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final _Session session = (
      generation: generation,
      ended: ended,
      credential: credential,
    );
    _ensureCurrent(session);
    return session;
  }

  /// A transfer stops when the person cancels it or the session ends,
  /// whichever comes first: a logout must not leave a file streaming.
  Future<void> _untilEnded(_Session session, Future<void>? canceled) =>
      canceled == null
      ? session.ended
      : Future.any(<Future<void>>[canceled, session.ended]);

  /// A transfer the logout cancelled reports the logout, not a cancel by the
  /// person.
  Future<T> _whileCurrent<T>(
    _Session session,
    Future<T> Function() operation,
  ) async {
    try {
      return await operation();
    } on Object {
      _ensureCurrent(session);
      rethrow;
    }
  }

  void _ensureCurrent(_Session session) {
    if (!_sessions.isCurrent(session.generation)) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
  }
}

typedef _Session = ({
  int generation,
  Future<void> ended,
  NextcloudCredential credential,
});

final Provider<NextcloudFileService> nextcloudFileServiceProvider =
    Provider<NextcloudFileService>((Ref ref) => NextcloudFileService(ref));
