// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The background new-mail check runs on its own engine and cannot see the
/// foreground's lock after a rejected password. Without a lock of its own it
/// sent the stale password at every run — each one a failed login at the
/// central university account, which locks after a few.
library;

import 'package:campus_koethen/features/mail/data/mail_login_rejection_marker.dart';
import 'package:campus_koethen/features/mail/data/secure_mail_credential_store.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_failure.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const MailCredentials _stale = MailCredentials(
  emailAddress: 'demo.student@example.test',
  password: 'demo-old-password',
);
const MailCredentials _renewed = MailCredentials(
  emailAddress: 'demo.student@example.test',
  password: 'demo-new-password',
);

void main() {
  late FlutterSecureStorage storage;
  late MailLoginRejectionMarker marker;
  late int logins;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    storage = const FlutterSecureStorage();
    marker = MailLoginRejectionMarker(storage);
    logins = 0;
  });

  Future<void> rejected() async {
    logins++;
    throw const MailFailure(MailFailureKind.invalidCredentials);
  }

  Future<void> accepted() async => logins++;

  test('a password the server rejected is not sent again', () async {
    await expectLater(
      marker.guard(_stale, rejected),
      throwsA(_failure(MailFailureKind.invalidCredentials)),
    );
    expect(await marker.guard(_stale, rejected), isFalse);
    expect(await marker.guard(_stale, accepted), isFalse);
    expect(logins, 1);
  });

  test('another password is tried at once', () async {
    await expectLater(marker.guard(_stale, rejected), throwsA(anything));
    expect(await marker.guard(_renewed, accepted), isTrue);
    expect(logins, 2);
  });

  test('a failure that is not a rejection blocks nothing', () async {
    await expectLater(
      marker.guard(_stale, () async {
        logins++;
        throw const MailFailure(MailFailureKind.network);
      }),
      throwsA(_failure(MailFailureKind.network)),
    );
    expect(await marker.guard(_stale, accepted), isTrue);
    expect(logins, 2);
  });

  test('a successful foreground sync lifts the block', () async {
    await expectLater(marker.guard(_stale, rejected), throwsA(anything));
    await marker.clear();
    expect(await marker.guard(_stale, accepted), isTrue);
  });

  test('the marker holds no password in the clear', () async {
    await expectLater(marker.guard(_stale, rejected), throwsA(anything));
    final String? stored = await storage.read(
      key: MailLoginRejectionMarker.storageKey,
    );
    expect(stored, isNotNull);
    expect(stored, isNot(contains(_stale.password)));
    expect(stored, isNot(contains(_stale.emailAddress)));
  });

  test('signing in again lifts the block, signing out removes it', () async {
    final SecureMailCredentialStore credentials = SecureMailCredentialStore(
      storage,
    );
    await expectLater(marker.guard(_stale, rejected), throwsA(anything));
    await credentials.write(_stale);
    expect(await marker.guard(_stale, accepted), isTrue);

    await expectLater(marker.guard(_stale, rejected), throwsA(anything));
    await credentials.clear();
    expect(
      await storage.read(key: MailLoginRejectionMarker.storageKey),
      isNull,
    );
  });
}

Matcher _failure(MailFailureKind kind) =>
    isA<MailFailure>().having((MailFailure f) => f.kind, 'kind', kind);
