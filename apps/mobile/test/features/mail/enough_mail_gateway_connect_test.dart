// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/features/mail/data/enough_mail_gateway.dart';
import 'package:campus_koethen/features/mail/domain/hsa_mail_profile.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_gateway.dart';
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_imap_server.dart';

const MailCredentials _credentials = MailCredentials(
  emailAddress: 'stud@hs-anhalt.de',
  password: 'pw',
);

/// A real IMAP client whose socket opens only when the test says so, and
/// then to the loopback [FakeImapServer].
///
/// Until then it is in the state of enough_mail before the TCP/TLS handshake
/// has finished: `logout` fails and `disconnect` does nothing, because there
/// is no connection yet. That is the window a stop or a timeout can fall into.
class _HeldImapClient extends ImapClient {
  _HeldImapClient(this._port) : super(isLogEnabled: false);

  final int _port;
  final Completer<void> socketOpen = Completer<void>();

  // The return type is inferred: enough_mail does not export it.
  @override
  connectToServer(
    String host,
    int port, {
    bool isSecure = true,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    await socketOpen.future;
    return super.connectToServer('127.0.0.1', _port, isSecure: false);
  }
}

void main() {
  late FakeImapServer server;

  setUp(() async {
    server = await FakeImapServer.start(
      (String tag, String command) => <String>['$tag OK done'],
    );
  });

  tearDown(() => server.close());

  bool loggedIn() =>
      server.receivedCommands.any((String line) => line.contains('LOGIN'));

  test('a live sync stopped while its socket opens closes it again and never '
      'logs in', () async {
    final _HeldImapClient client = _HeldImapClient(server.port);
    final EnoughMailGateway gateway = EnoughMailGateway(
      const HsaMailProfile(),
      cleanupTimeout: const Duration(milliseconds: 10),
      imapClientFactory: () => client,
    );

    final StreamSubscription<MailLiveSignal> subscription = gateway
        .watchInbox(_credentials)
        .listen((_) {}, onError: (Object _) {});
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();
    client.socketOpen.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(loggedIn(), isFalse);
    expect(client.isConnected, isFalse);
  });

  test('a request that timed out while its socket opened closes it again and '
      'never logs in', () async {
    final _HeldImapClient client = _HeldImapClient(server.port);
    final EnoughMailGateway gateway = EnoughMailGateway(
      const HsaMailProfile(),
      cleanupTimeout: const Duration(milliseconds: 10),
      verificationTimeout: const Duration(milliseconds: 30),
      imapClientFactory: () => client,
    );

    await expectLater(
      gateway.verifyConnection(_credentials),
      throwsA(anything),
    );
    client.socketOpen.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(loggedIn(), isFalse);
    expect(client.isConnected, isFalse);
  });
}
