// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/security/app_secure_storage.dart';
import '../../nextcloud/data/secure_nextcloud_credential_store.dart';
import '../domain/talk_notification_cursor.dart';

/// [TalkNotificationCursor] in the keychain/keystore.
///
/// The operating system's secure storage may be used from several isolates,
/// unlike a Hive box. The value is deleted with the Talk app password
/// (`SecureNextcloudCredentialStore.talk().clear()`).
class SecureTalkNotificationCursor implements TalkNotificationCursor {
  SecureTalkNotificationCursor([FlutterSecureStorage? storage])
    : _storage = storage ?? appSecureStorage();

  /// Notification ids remembered to avoid showing one twice.
  static const int maxIds = 500;

  static const String _key =
      SecureNextcloudCredentialStore.talkNotificationsSeenKey;

  final FlutterSecureStorage _storage;

  @override
  Future<List<int>?> read() async {
    final String? raw = await _storage.read(key: _key);
    if (raw == null) return null;
    if (raw.isEmpty) return <int>[];
    final List<int> ids = <int>[];
    for (final String part in raw.split(',')) {
      final int? id = int.tryParse(part);
      if (id == null || id < 0) return null;
      ids.add(id);
    }
    return ids;
  }

  @override
  Future<void> clear() => _storage.delete(key: _key);

  @override
  Future<void> write(List<int> ids) => _storage.write(
    key: _key,
    value: (ids.length > maxIds ? ids.sublist(ids.length - maxIds) : ids).join(
      ',',
    ),
  );
}
