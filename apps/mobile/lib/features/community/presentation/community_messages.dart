// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../l10n/l10n.dart';
import '../application/community_providers.dart';
import '../domain/community_folders.dart';
import '../domain/talk_failure.dart';

/// Classified, localised text for any error of the community feature.
String communityFailureMessage(AppLocalizations l10n, Object? error) {
  if (error is ChatFolderException) {
    return switch (error.reason) {
      ChatFolderFailure.emptyName => l10n.communityFolderErrorEmpty,
      ChatFolderFailure.nameTooLong => l10n.communityFolderErrorTooLong,
      ChatFolderFailure.duplicateName => l10n.communityFolderErrorDuplicate,
      ChatFolderFailure.tooMany => l10n.communityFolderErrorTooMany,
    };
  }
  final TalkFailureKind kind = error == null
      ? TalkFailureKind.unknown
      : talkFailureOf(error).kind;
  return switch (kind) {
    TalkFailureKind.browserLaunchFailed => l10n.communityErrorBrowser,
    TalkFailureKind.loginTimedOut => l10n.communityErrorLoginTimedOut,
    TalkFailureKind.loginRejected => l10n.communityErrorLoginRejected,
    TalkFailureKind.sessionExpired => l10n.communityErrorSessionExpired,
    TalkFailureKind.networkUnavailable => l10n.communityErrorNetwork,
    TalkFailureKind.timeout => l10n.communityErrorTimeout,
    TalkFailureKind.tlsOrHostRejected ||
    TalkFailureKind.redirectRejected => l10n.communityErrorSecurity,
    TalkFailureKind.serviceUnavailable => l10n.communityErrorUnavailable,
    TalkFailureKind.permissionDenied => l10n.communityErrorPermission,
    TalkFailureKind.notFound => l10n.communityErrorNotFound,
    TalkFailureKind.conflict => l10n.communityErrorConflict,
    TalkFailureKind.tooLarge => l10n.communityErrorTooLarge,
    TalkFailureKind.rateLimited => l10n.communityErrorRateLimited,
    TalkFailureKind.readOnly => l10n.communityErrorReadOnly,
    TalkFailureKind.lastModerator => l10n.communityErrorLastModerator,
    TalkFailureKind.featureUnavailable => l10n.communityErrorFeatureUnavailable,
    TalkFailureKind.descriptionTooLong => l10n.communityErrorDescriptionTooLong,
    TalkFailureKind.messageTooOld => l10n.communityErrorMessageTooOld,
    TalkFailureKind.invalidImage => l10n.communityErrorInvalidImage,
    TalkFailureKind.noLocation => l10n.communityErrorNoLocation,
    TalkFailureKind.invalidResponse => l10n.communityErrorInvalidResponse,
    TalkFailureKind.secureStorageUnavailable =>
      l10n.communityErrorSecureStorage,
    TalkFailureKind.cacheUnavailable => l10n.communityErrorCache,
    TalkFailureKind.notConnected => l10n.communityErrorNotConnected,
    TalkFailureKind.canceled ||
    TalkFailureKind.unknown => l10n.communityErrorUnknown,
  };
}
