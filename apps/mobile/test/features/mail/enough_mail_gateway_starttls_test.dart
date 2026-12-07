// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:campus_koethen/features/mail/data/enough_mail_gateway.dart';
import 'package:campus_koethen/features/mail/domain/hsa_mail_profile.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_failure.dart';
import 'package:campus_koethen/features/mail/domain/mail_message.dart';
import 'package:flutter_test/flutter_test.dart';

/// Points SMTP at the loopback fake instead of `mail.hs-anhalt.de`.
class _LoopbackSmtpProfile extends HsaMailProfile {
  const _LoopbackSmtpProfile(this.port);

  final int port;

  @override
  String get smtpHost => '127.0.0.1';

  @override
  int get smtpPort => port;
}

/// Someone between the app and the mail server: offers STARTTLS, then
/// answers it with [startTlsReply] and never starts TLS, hoping the client
/// goes on in the clear.
class _StrippingSmtpServer {
  _StrippingSmtpServer._(this._server, this.startTlsReply) {
    _server.listen(_handle);
  }

  final ServerSocket _server;
  final String startTlsReply;
  final List<String> commands = <String>[];

  static Future<_StrippingSmtpServer> start(String startTlsReply) async =>
      _StrippingSmtpServer._(
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
        startTlsReply,
      );

  int get port => _server.port;

  void _handle(Socket socket) {
    socket.write('220 fake ESMTP ready\r\n');
    String pending = '';
    socket.listen((List<int> data) {
      pending += utf8.decode(data, allowMalformed: true);
      int index;
      while ((index = pending.indexOf('\r\n')) != -1) {
        final String line = pending.substring(0, index);
        pending = pending.substring(index + 2);
        commands.add(line);
        final String upper = line.toUpperCase();
        if (upper.startsWith('EHLO')) {
          socket.write('250-fake\r\n250-STARTTLS\r\n250 AUTH LOGIN\r\n');
        } else if (upper == 'STARTTLS') {
          socket.write('$startTlsReply\r\n');
        } else if (upper.startsWith('AUTH')) {
          socket.write('334 VXNlcm5hbWU6\r\n');
        } else if (upper == 'QUIT') {
          socket.write('221 bye\r\n');
        } else {
          socket.write('334 UGFzc3dvcmQ6\r\n');
        }
      }
    }, onError: (Object _) {});
  }

  Future<void> close() => _server.close();
}

const MailCredentials _credentials = MailCredentials(
  emailAddress: 'stud@hs-anhalt.de',
  password: 'pw',
);

void main() {
  // enough_mail counts a 1xx reply as neither success nor failure: the
  // command completes without an error and without the TLS upgrade, which
  // only a 2xx reply starts.
  for (final String reply in <String>['100 go on', '199 continue']) {
    test('a STARTTLS answered with "$reply" instead of starting TLS stops '
        'before the password is sent', () async {
      final _StrippingSmtpServer server = await _StrippingSmtpServer.start(
        reply,
      );
      addTearDown(server.close);
      final EnoughMailGateway gateway = EnoughMailGateway(
        _LoopbackSmtpProfile(server.port),
        commandTimeout: const Duration(seconds: 2),
        cleanupTimeout: const Duration(milliseconds: 50),
      );

      Object? failure;
      try {
        await gateway.send(
          _credentials,
          const OutgoingMessage(
            to: <String>['empfang@hs-anhalt.de'],
            subject: 'Demo',
            text: 'Demo-Inhalt',
          ),
        );
      } catch (error) {
        failure = error;
      }

      expect(server.commands, contains('STARTTLS'));
      expect(
        server.commands.where((String c) => c.toUpperCase().startsWith('AUTH')),
        isEmpty,
      );
      expect(
        server.commands,
        isNot(contains(base64.encode(utf8.encode(_credentials.password)))),
      );
      expect(
        failure,
        isA<MailFailure>().having(
          (MailFailure failure) => failure.kind,
          'kind',
          MailFailureKind.tls,
        ),
      );
    }, timeout: const Timeout(Duration(seconds: 15)));
  }
}
