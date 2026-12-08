// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/features/nextcloud/data/secure_nextcloud_credential_store.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const NextcloudCredential _credential = NextcloudCredential(
  server: 'https://cloud.hs-anhalt.de',
  loginName: 'ab123',
  userId: 'AB123',
  appPassword: 'secret-app-password',
);

void main() {
  test(
    'round-trips credentials without exposing the secret in account',
    () async {
      final _ControlledStorage storage = _ControlledStorage();
      final SecureNextcloudCredentialStore store =
          SecureNextcloudCredentialStore(storage);

      await store.write(_credential);

      expect(await store.read(), _credential);
      expect(
        (await store.read())!.toAccount().toString(),
        isNot(contains('secret')),
      );
    },
  );

  test('failed verified write removes every partially written value', () async {
    final _ControlledStorage storage = _ControlledStorage(
      droppedWrites: <String>{SecureNextcloudCredentialStore.credentialKey},
    );

    await expectLater(
      SecureNextcloudCredentialStore(storage).write(_credential),
      throwsA(
        const NextcloudFailure(NextcloudFailureKind.secureStorageUnavailable),
      ),
    );
    expect(storage.values, isEmpty);
  });

  test('clear rejects a secret that survives deletion', () async {
    final _ControlledStorage storage = _ControlledStorage(
      values: <String, String>{
        SecureNextcloudCredentialStore.appPasswordKey: 'secret',
      },
      droppedDeletes: <String>{SecureNextcloudCredentialStore.appPasswordKey},
    );

    await expectLater(
      SecureNextcloudCredentialStore(storage).clear(),
      throwsA(
        const NextcloudFailure(NextcloudFailureKind.secureStorageUnavailable),
      ),
    );
  });

  test(
    'read reports secure-storage failure instead of looking signed out',
    () async {
      final _ControlledStorage storage = _ControlledStorage(readFails: true);

      await expectLater(
        SecureNextcloudCredentialStore(storage).read(),
        throwsA(
          const NextcloudFailure(NextcloudFailureKind.secureStorageUnavailable),
        ),
      );
    },
  );

  // The credential was four values written one after another. A read in
  // between (the Talk notification isolate, a second screen) saw some of
  // them, took that for a broken credential and deleted all of them: the
  // login failed and the app password just issued stayed on the server.
  test(
    'a read while the credential is written sees all or nothing of it',
    () async {
      final _ControlledStorage storage = _ControlledStorage()
        ..writeGate = Completer<void>();
      final SecureNextcloudCredentialStore store =
          SecureNextcloudCredentialStore(storage);

      final Future<void> writing = store.write(_credential);
      await pumpEventQueue();
      expect(await store.read(), anyOf(isNull, _credential));
      expect(storage.deletes, isEmpty);

      storage.writeGate!.complete();
      await writing;
      expect(await store.read(), _credential);
    },
  );

  test('a credential stored as four values is moved to one', () async {
    final _ControlledStorage storage = _ControlledStorage(
      values: <String, String>{
        SecureNextcloudCredentialStore.serverKey: _credential.server,
        SecureNextcloudCredentialStore.loginNameKey: _credential.loginName,
        SecureNextcloudCredentialStore.userIdKey: _credential.userId,
        SecureNextcloudCredentialStore.appPasswordKey: _credential.appPassword,
      },
    );

    expect(await SecureNextcloudCredentialStore(storage).read(), _credential);
    expect(storage.values.keys, <String>[
      SecureNextcloudCredentialStore.credentialKey,
    ]);
    expect(await SecureNextcloudCredentialStore(storage).read(), _credential);
  });

  test('an unreadable or foreign stored credential is wiped', () async {
    for (final String stored in <String>[
      'not json',
      '["https://cloud.hs-anhalt.de"]',
      '{"server":"https://evil.example","loginName":"ab123",'
          '"userId":"AB123","appPassword":"secret"}',
    ]) {
      final _ControlledStorage storage = _ControlledStorage(
        values: <String, String>{
          SecureNextcloudCredentialStore.credentialKey: stored,
        },
      );

      expect(await SecureNextcloudCredentialStore(storage).read(), isNull);
      expect(storage.values, isEmpty, reason: stored);
    }
  });

  test('the Talk and the Files credential stay apart', () async {
    final _ControlledStorage storage = _ControlledStorage();
    const NextcloudCredential talk = NextcloudCredential(
      server: 'https://cloud.hs-anhalt.de',
      loginName: 'ab123',
      userId: 'AB123',
      appPassword: 'other-app-password',
    );

    await SecureNextcloudCredentialStore(storage).write(_credential);
    await SecureNextcloudCredentialStore.talk(storage).write(talk);
    await SecureNextcloudCredentialStore.talk(storage).clear();

    expect(await SecureNextcloudCredentialStore(storage).read(), _credential);
    expect(await SecureNextcloudCredentialStore.talk(storage).read(), isNull);
  });

  test(
    'incomplete credential is wiped and a retained secret is reported',
    () async {
      final _ControlledStorage storage = _ControlledStorage(
        values: <String, String>{
          SecureNextcloudCredentialStore.serverKey:
              'https://cloud.hs-anhalt.de',
          SecureNextcloudCredentialStore.appPasswordKey: 'orphaned-secret',
        },
        droppedDeletes: <String>{SecureNextcloudCredentialStore.appPasswordKey},
      );

      await expectLater(
        SecureNextcloudCredentialStore(storage).read(),
        throwsA(
          const NextcloudFailure(NextcloudFailureKind.secureStorageUnavailable),
        ),
      );
    },
  );
}

class _ControlledStorage extends FlutterSecureStorage {
  _ControlledStorage({
    Map<String, String>? values,
    Set<String>? droppedWrites,
    Set<String>? droppedDeletes,
    this.readFails = false,
  }) : values = values ?? <String, String>{},
       droppedWrites = droppedWrites ?? <String>{},
       droppedDeletes = droppedDeletes ?? <String>{};

  final Map<String, String> values;
  final Set<String> droppedWrites;
  final Set<String> droppedDeletes;
  final bool readFails;

  /// Holds every write back after storing its value until completed, so a
  /// read in between sees what a slow keystore would show at that moment.
  Completer<void>? writeGate;
  final List<String> deletes = <String>[];

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (readFails) throw StateError('secure storage unavailable');
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!droppedWrites.contains(key)) {
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
      }
    }
    final Completer<void>? gate = writeGate;
    if (gate != null) await gate.future;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deletes.add(key);
    if (!droppedDeletes.contains(key)) values.remove(key);
  }
}
