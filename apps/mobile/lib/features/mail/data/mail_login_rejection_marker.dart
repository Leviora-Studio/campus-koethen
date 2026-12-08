// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/mail_credentials.dart';
import '../domain/mail_failure.dart';

/// Remembers, across engines, that the mail server rejected one exact
/// address and password.
///
/// The background new-mail check runs on an engine of its own and cannot see
/// the foreground's lock after a rejected password
/// (`mailCredentialsRejectionProvider`). Without this it sent the stale
/// password at every run — each one a failed login at the central university
/// account, which locks after a few (docs/student-mail.md).
///
/// Only a SHA-256 fingerprint of address and password is kept, in the same
/// keychain/keystore that holds the password itself. A different password is
/// tried at once; a successful foreground sync ([clear]) and signing in again
/// (`SecureMailCredentialStore.write`) lift the block, signing out removes it.
class MailLoginRejectionMarker {
  const MailLoginRejectionMarker(this._storage);

  final FlutterSecureStorage _storage;

  static const String storageKey = 'mail.login.rejected.v1';

  /// Runs [login] with [credentials] unless the server already rejected
  /// exactly these: `false` when it was skipped. A rejection [login] throws is
  /// remembered, then thrown on.
  Future<bool> guard(
    MailCredentials credentials,
    Future<void> Function() login,
  ) async {
    final String fingerprint = _fingerprintOf(credentials);
    if (await _storage.read(key: storageKey) == fingerprint) return false;
    try {
      await login();
    } on MailFailure catch (failure) {
      if (failure.kind == MailFailureKind.invalidCredentials) {
        await _storage.write(key: storageKey, value: fingerprint);
      }
      rethrow;
    }
    return true;
  }

  /// Lifts the block; best effort, since a locked keystore must not fail the
  /// sync that succeeded.
  Future<void> clear() async {
    try {
      await _storage.delete(key: storageKey);
    } catch (_) {}
  }

  static String _fingerprintOf(MailCredentials credentials) => sha256
      .convert(
        utf8.encode('${credentials.emailAddress}\u0000${credentials.password}'),
      )
      .toString();
}
