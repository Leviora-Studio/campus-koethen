// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../nextcloud/application/nextcloud_providers.dart';
import '../../nextcloud/data/nextcloud_dav_gateway.dart';
import '../../nextcloud/data/secure_nextcloud_credential_store.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import '../../nextcloud/domain/nextcloud_failure.dart';
import '../../nextcloud/domain/nextcloud_gateway.dart';
import '../data/encrypted_talk_cache.dart';
import '../data/encrypted_talk_photo_cache.dart';
import '../data/talk_http_client.dart';
import '../domain/talk_api.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_photo_store.dart';

/// Talk keeps its own app password, apart from the file explorer's
/// (`docs/community-groups.md` § 6). Logging out of one never revokes the
/// other.
final Provider<NextcloudCredentialStore> talkCredentialStoreProvider =
    Provider<NextcloudCredentialStore>(
      (Ref ref) => SecureNextcloudCredentialStore.talk(),
    );

/// Login Flow v2 and revocation, with the Talk user agent so the device is
/// recognisable under "Devices & sessions" in Nextcloud.
final Provider<NextcloudGateway> talkLoginGatewayProvider =
    Provider<NextcloudGateway>(
      (Ref ref) => NextcloudDavGateway(
        profile: ref.watch(nextcloudProfileProvider),
        dio: talkDio(),
      ),
    );

final Provider<TalkApi> talkApiProvider = Provider<TalkApi>(
  (Ref ref) => TalkHttpClient(),
);

/// A fresh store per Talk session, like [talkPhotoStoreProvider]: the one
/// wiped at logout stays sealed, so a chat list or message request that
/// answers late cannot write into it — or into the next session.
final Provider<TalkLocalStore> talkLocalStoreProvider =
    Provider<TalkLocalStore>((Ref ref) {
      ref.watch(talkSessionGenerationProvider);
      return EncryptedTalkCache();
    });

/// A fresh store per Talk session: the one wiped at logout stays closed, so
/// a download that finishes late cannot write into the next session.
final Provider<TalkPhotoStore> talkPhotoStoreProvider =
    Provider<TalkPhotoStore>((Ref ref) {
      ref.watch(talkSessionGenerationProvider);
      return EncryptedTalkPhotoCache();
    });

/// Advanced on every login and logout. Work started under an older
/// generation must not publish its result.
class TalkSessionGeneration extends Notifier<int> {
  @override
  int build() => 0;

  void advance() => state++;
}

final NotifierProvider<TalkSessionGeneration, int>
talkSessionGenerationProvider = NotifierProvider<TalkSessionGeneration, int>(
  TalkSessionGeneration.new,
);

/// Classifies any error of the Talk stack. Never carries a URL, token or
/// response body.
TalkFailure talkFailureOf(Object error) {
  if (error is TalkFailure) return error;
  if (error is NextcloudFailure) {
    return TalkFailure(switch (error.kind) {
      NextcloudFailureKind.canceled => TalkFailureKind.canceled,
      NextcloudFailureKind.browserLaunchFailed =>
        TalkFailureKind.browserLaunchFailed,
      NextcloudFailureKind.loginTimedOut => TalkFailureKind.loginTimedOut,
      NextcloudFailureKind.loginRejected => TalkFailureKind.loginRejected,
      NextcloudFailureKind.networkUnavailable =>
        TalkFailureKind.networkUnavailable,
      NextcloudFailureKind.timeout => TalkFailureKind.timeout,
      NextcloudFailureKind.tlsOrHostRejected =>
        TalkFailureKind.tlsOrHostRejected,
      NextcloudFailureKind.serviceUnavailable =>
        TalkFailureKind.serviceUnavailable,
      NextcloudFailureKind.permissionDenied => TalkFailureKind.permissionDenied,
      NextcloudFailureKind.invalidResponse => TalkFailureKind.invalidResponse,
      NextcloudFailureKind.secureStorageUnavailable =>
        TalkFailureKind.secureStorageUnavailable,
      NextcloudFailureKind.notConnected => TalkFailureKind.notConnected,
      NextcloudFailureKind.fileTooLarge => TalkFailureKind.tooLarge,
      NextcloudFailureKind.alreadyExists => TalkFailureKind.conflict,
      _ => TalkFailureKind.unknown,
    });
  }
  return const TalkFailure(TalkFailureKind.unknown);
}

/// Runs Talk calls with the stored credential. The credential is read per
/// call and never put into provider state (AGENTS.md § 2).
class TalkService {
  const TalkService(this._ref);

  final Ref _ref;

  Future<T> run<T>(
    Future<T> Function(TalkApi api, NextcloudCredential credential) call,
  ) async {
    final int generation = _ref.read(talkSessionGenerationProvider);
    final NextcloudCredential? credential;
    try {
      credential = await _ref.read(talkCredentialStoreProvider).read();
    } catch (_) {
      throw const TalkFailure(TalkFailureKind.secureStorageUnavailable);
    }
    if (credential == null) {
      throw const TalkFailure(TalkFailureKind.notConnected);
    }
    final T result;
    try {
      result = await call(_ref.read(talkApiProvider), credential);
    } catch (error) {
      throw talkFailureOf(error);
    }
    if (_ref.read(talkSessionGenerationProvider) != generation) {
      throw const TalkFailure(TalkFailureKind.notConnected);
    }
    return result;
  }
}

final Provider<TalkService> talkServiceProvider = Provider<TalkService>(
  (Ref ref) => TalkService(ref),
);
