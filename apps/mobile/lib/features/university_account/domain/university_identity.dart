// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// Service-specific identifiers and their password, held only for a secure
/// storage operation or an explicitly requested connection.
@immutable
class UniversityIdentity {
  const UniversityIdentity({
    this.email = '',
    this.username = '',
    required this.password,
  });

  final String email;
  final String username;
  final String password;

  UniversityIdentity get normalized => UniversityIdentity(
    email: email.trim(),
    username: username.trim(),
    password: password,
  );

  bool get hasEmail =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim());
  bool get hasUsername => RegExp(r'^[^@\s]+$').hasMatch(username.trim());

  bool get isValid =>
      password.isNotEmpty &&
      (hasEmail || hasUsername) &&
      (email.trim().isEmpty || hasEmail) &&
      (username.trim().isEmpty || hasUsername);

  @override
  bool operator ==(Object other) =>
      other is UniversityIdentity &&
      other.email == email &&
      other.username == username &&
      other.password == password;

  @override
  int get hashCode => Object.hash(email, username, password);

  @override
  String toString() => 'UniversityIdentity(<redacted>)';
}

enum UniversityAccountFailureKind {
  invalidIdentity,
  identityMissing,
  secureStorageUnavailable,
  operationBlocked,
  connectionRollbackIncomplete,
  accountChangeCleanupIncomplete,
  accountChangeRollbackIncomplete,
}

/// Safe, deliberately detail-free failure at the university identity boundary.
@immutable
class UniversityAccountFailure implements Exception {
  const UniversityAccountFailure(this.kind);

  final UniversityAccountFailureKind kind;

  @override
  bool operator ==(Object other) =>
      other is UniversityAccountFailure && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;

  @override
  String toString() => 'UniversityAccountFailure(${kind.name})';
}
