// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/security/app_secure_storage.dart';
import '../domain/university_identity.dart';
import '../domain/university_identity_store.dart';

/// Device-bound storage for the optional shared university credentials.
class SecureUniversityIdentityStore implements UniversityIdentityStore {
  SecureUniversityIdentityStore([FlutterSecureStorage? storage])
    : _storage = storage ?? appSecureStorage();

  final FlutterSecureStorage _storage;

  static const String _key = 'university.identity.v2';
  static const String _oldIdentifier = 'university.identity.identifier';
  static const String _oldPassword = 'university.identity.password';
  static const String _oldUsername = 'university.identity.username';
  static const String _oldEmail = 'university.identity.email';
  static const List<String> _oldKeys = <String>[
    _oldIdentifier,
    _oldPassword,
    _oldUsername,
    _oldEmail,
  ];

  static const _unavailable = UniversityAccountFailure(
    UniversityAccountFailureKind.secureStorageUnavailable,
  );

  @override
  Future<UniversityIdentity?> read() async {
    try {
      final String? encoded = await _storage.read(key: _key);
      if (encoded != null) {
        final Object? value = jsonDecode(encoded);
        if (value case {
          'email': final String email,
          'username': final String username,
          'password': final String password,
        }) {
          return _validated(
            UniversityIdentity(
              email: email,
              username: username,
              password: password,
            ),
          );
        }
        throw _unavailable;
      }

      final List<String?> old = await Future.wait(
        _oldKeys.map((String key) => _storage.read(key: key)),
      );
      if (old.every((String? value) => value == null)) return null;
      final String identifier = old[0]?.trim() ?? '';
      final UniversityIdentity legacy = UniversityIdentity(
        email: old[3] ?? (identifier.contains('@') ? identifier : ''),
        username: old[2] ?? (identifier.contains('@') ? '' : identifier),
        password: old[1] ?? '',
      ).normalized;
      // A legacy record that lost a field (an interrupted write or delete of
      // the old four-key layout) holds nothing to sign in with. Reporting the
      // storage as unavailable would lock the account screen for good;
      // "nothing saved" lets the student enter the identity again, and that
      // write removes the leftovers.
      return legacy.isValid ? legacy : null;
    } on Object {
      throw _unavailable;
    }
  }

  static UniversityIdentity _validated(UniversityIdentity identity) {
    final UniversityIdentity value = identity.normalized;
    if (!value.isValid) throw _unavailable;
    return value;
  }

  @override
  Future<void> write(UniversityIdentity identity) async {
    final UniversityIdentity value = identity.normalized;
    if (!value.isValid) {
      throw const UniversityAccountFailure(
        UniversityAccountFailureKind.invalidIdentity,
      );
    }
    try {
      final String encoded = jsonEncode(<String, String>{
        'email': value.email,
        'username': value.username,
        'password': value.password,
      });
      await _storage.write(key: _key, value: encoded);
      if (await _storage.read(key: _key) != encoded) throw _unavailable;
      await _delete(_oldKeys);
    } on Object {
      throw _unavailable;
    }
  }

  @override
  Future<void> clear() => _delete(const <String>[_key, ..._oldKeys]);

  Future<void> _delete(List<String> keys) async {
    bool failed = false;
    for (final String key in keys) {
      try {
        await _storage.delete(key: key);
        if (await _storage.read(key: key) != null) failed = true;
      } on Object {
        failed = true;
      }
    }
    if (failed) throw _unavailable;
  }
}
