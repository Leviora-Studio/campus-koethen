// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/security/app_secure_storage.dart';
import '../domain/nextcloud_account.dart';
import '../domain/nextcloud_failure.dart';
import '../domain/nextcloud_profile.dart';

class SecureNextcloudCredentialStore implements NextcloudCredentialStore {
  SecureNextcloudCredentialStore([FlutterSecureStorage? storage])
    : this._prefixed(storage, 'nextcloud');

  /// The separate app password of the Talk community groups. It is issued by
  /// its own Login Flow, so signing out of one feature never revokes the
  /// other (`docs/community-groups.md` § 6.2).
  ///
  /// Clearing it also deletes the ids of the Talk hints already shown, so a
  /// later account starts with a baseline again.
  SecureNextcloudCredentialStore.talk([FlutterSecureStorage? storage])
    : this._prefixed(storage, 'talk', const <String>[talkNotificationsSeenKey]);

  SecureNextcloudCredentialStore._prefixed(
    FlutterSecureStorage? storage,
    String prefix, [
    List<String> clearedWith = const <String>[],
  ]) : _storage = storage ?? appSecureStorage(),
       _key = '$prefix.credential.v2',
       _legacyKeys = <String>[
         '$prefix.server',
         '$prefix.loginName',
         '$prefix.userId',
         '$prefix.appPassword',
       ],
       _clearedWith = clearedWith;

  final FlutterSecureStorage _storage;

  /// The whole credential as ONE value, so no reader can see a part of it.
  ///
  /// It used to be four values written one after another. A read in between
  /// (the Talk notification isolate, a second screen) took the half-written
  /// credential for a broken one and deleted it, and the app password just
  /// issued stayed on the server. Only [write] and [clear] change it now.
  static const String credentialKey = 'nextcloud.credential.v2';

  /// The four values of the earlier format. [read] moves them to one.
  static const String serverKey = 'nextcloud.server';
  static const String loginNameKey = 'nextcloud.loginName';
  static const String userIdKey = 'nextcloud.userId';
  static const String appPasswordKey = 'nextcloud.appPassword';

  static const String talkLoginNameKey = 'talk.loginName';
  static const String talkAppPasswordKey = 'talk.appPassword';

  /// The ids of the Talk hints already shown (`SecureTalkNotificationCursor`).
  static const String talkNotificationsSeenKey = 'talk.notifications.seen.v1';

  final String _key;
  final List<String> _legacyKeys;

  /// Further values of the feature that go when its credential goes.
  final List<String> _clearedWith;

  @override
  Future<NextcloudCredential?> read() async {
    try {
      final String? stored = await _storage.read(key: _key);
      if (stored != null) return await _decodedOrCleared(stored);
      return await _readLegacy();
    } on NextcloudFailure {
      rethrow;
    } catch (_) {
      throw const NextcloudFailure(
        NextcloudFailureKind.secureStorageUnavailable,
      );
    }
  }

  @override
  Future<void> write(NextcloudCredential credential) async {
    if (!_isValid(credential)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    try {
      await _store(credential);
    } catch (_) {
      throw const NextcloudFailure(
        NextcloudFailureKind.secureStorageUnavailable,
      );
    }
    // An earlier account's values in the old format must not come back.
    await _deleteUnchecked(_legacyKeys);
  }

  @override
  Future<void> clear() async {
    Object? failure;
    final List<String> keys = <String>[_key, ..._legacyKeys, ..._clearedWith];
    for (final String key in keys) {
      try {
        await _storage.delete(key: key);
      } catch (error) {
        failure ??= error;
      }
    }
    for (final String key in keys) {
      try {
        if (await _storage.read(key: key) != null) {
          failure ??= StateError('secure storage value survived deletion');
        }
      } catch (error) {
        failure ??= error;
      }
    }
    if (failure != null) {
      throw const NextcloudFailure(
        NextcloudFailureKind.secureStorageUnavailable,
      );
    }
  }

  Future<NextcloudCredential?> _decodedOrCleared(String stored) async {
    final NextcloudCredential? credential = _decode(stored);
    if (credential != null) return credential;
    await clear();
    return null;
  }

  /// Reads the earlier four-value format and moves it to [_key].
  Future<NextcloudCredential?> _readLegacy() async {
    final List<String?> values = await Future.wait(
      _legacyKeys.map((String key) => _storage.read(key: key)),
    );
    if (values.every((String? value) => value == null)) return null;
    if (values.any((String? value) => value == null)) {
      // Another reader may be moving the same credential: it writes the new
      // value before it deletes the old ones.
      final String? moved = await _storage.read(key: _key);
      if (moved != null) return _decodedOrCleared(moved);
      await clear();
      return null;
    }
    final NextcloudCredential credential = NextcloudCredential(
      server: values[0]!,
      loginName: values[1]!,
      userId: values[2]!,
      appPassword: values[3]!,
    );
    if (!_isValid(credential)) {
      await clear();
      return null;
    }
    try {
      // A credential written in the meantime wins over the old one.
      if (await _storage.read(key: _key) == null) await _store(credential);
    } catch (_) {
      // The old values stay and the move is tried again on the next read.
      return credential;
    }
    await _deleteUnchecked(_legacyKeys);
    return credential;
  }

  /// Writes the credential as one value and reads it back.
  Future<void> _store(NextcloudCredential credential) async {
    final String encoded = jsonEncode(<String, String>{
      'server': credential.server,
      'loginName': credential.loginName,
      'userId': credential.userId,
      'appPassword': credential.appPassword,
    });
    try {
      await _storage.write(key: _key, value: encoded);
      if (await _storage.read(key: _key) != encoded) {
        throw StateError('secure storage write was not retained');
      }
    } catch (_) {
      await _deleteUnchecked(<String>[_key]);
      rethrow;
    }
  }

  NextcloudCredential? _decode(String stored) {
    final Object? decoded;
    try {
      decoded = jsonDecode(stored);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final Object? server = decoded['server'];
    final Object? loginName = decoded['loginName'];
    final Object? userId = decoded['userId'];
    final Object? appPassword = decoded['appPassword'];
    if (server is! String ||
        loginName is! String ||
        userId is! String ||
        appPassword is! String) {
      return null;
    }
    final NextcloudCredential credential = NextcloudCredential(
      server: server,
      loginName: loginName,
      userId: userId,
      appPassword: appPassword,
    );
    return _isValid(credential) ? credential : null;
  }

  bool _isValid(NextcloudCredential value) {
    final Uri? server = Uri.tryParse(value.server);
    const NextcloudProfile profile = NextcloudProfile();
    final bool scalarFieldsValid =
        server != null &&
        profile.allows(server) &&
        (server.path.isEmpty || server.path == '/') &&
        server.query.isEmpty &&
        server.fragment.isEmpty &&
        _validText(value.loginName, 512) &&
        _validText(value.userId, 512) &&
        _validText(value.appPassword, 4096);
    if (!scalarFieldsValid) return false;
    try {
      profile.davUri(userId: value.userId, path: '/');
      return true;
    } on ArgumentError {
      return false;
    }
  }

  bool _validText(String value, int maxLength) =>
      value.isNotEmpty &&
      value.length <= maxLength &&
      !_controlCharacters.hasMatch(value);

  Future<void> _deleteUnchecked(List<String> keys) async {
    for (final String key in keys) {
      try {
        await _storage.delete(key: key);
      } catch (_) {}
    }
  }
}

final RegExp _controlCharacters = RegExp(r'[\x00-\x1f\x7f]');
