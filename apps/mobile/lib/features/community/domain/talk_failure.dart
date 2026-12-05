// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

enum TalkFailureKind {
  notConnected,
  canceled,
  browserLaunchFailed,
  loginTimedOut,
  loginRejected,
  sessionExpired,
  networkUnavailable,
  timeout,
  tlsOrHostRejected,
  redirectRejected,
  serviceUnavailable,
  permissionDenied,
  notFound,
  conflict,
  tooLarge,
  rateLimited,
  readOnly,
  lastModerator,
  featureUnavailable,
  descriptionTooLong,

  /// Talk refused an edit or deletion because the message is too old
  /// (400 `age`).
  messageTooOld,

  /// Talk refused the group picture, or it could not be read.
  invalidImage,
  noLocation,
  invalidResponse,
  secureStorageUnavailable,
  cacheUnavailable,
  unknown,
}

/// Classified only: URLs, tokens, app passwords and server bodies never
/// enter an error (`docs/community-groups.md` § 6.1).
@immutable
class TalkFailure implements Exception {
  const TalkFailure(this.kind);

  final TalkFailureKind kind;

  @override
  String toString() => 'TalkFailure(${kind.name})';

  @override
  bool operator ==(Object other) => other is TalkFailure && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;
}
