// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../domain/mail_credentials.dart';

/// What Exchange answered: the status, and the body of a success.
class EwsReply {
  const EwsReply(this.status, [this.body]);

  final int status;

  /// Only for a 2xx answer; any other body is not read.
  final String? body;
}

/// Not sent: Exchange refused these credentials a moment ago.
class EwsCredentialsRefused implements Exception {
  const EwsCredentialsRefused();
}

/// The answer passed its size limit and was cut off.
class EwsResponseTooLarge implements Exception {
  const EwsResponseTooLarge();
}

/// The request passed its total time limit and was canceled.
class EwsDeadlineExceeded implements Exception {
  const EwsDeadlineExceeded();
}

/// Not sent: the address is not the pinned EWS endpoint, so the password
/// would leave the university's server or travel in the clear.
class EwsEndpointRefused implements Exception {
  const EwsEndpointRefused();
}

/// Every request of the app to the pinned EWS endpoint, one after the other.
///
/// The university account locks after a few failed logins, and each EWS
/// request with a stale password is one. Requests that start together (the
/// calendar's windows, a name lookup) therefore wait for each other, and a
/// password Exchange refused is not sent again for [refusalHold] — unless
/// it changed. Only a fingerprint of it is kept, in memory.
class EwsSession {
  EwsSession({
    DateTime Function()? now,
    this.refusalHold = const Duration(minutes: 15),
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Duration refusalHold;

  Future<void> _tail = Future<void>.value();
  ({Digest fingerprint, DateTime at})? _refused;

  /// Posts [body] to [uri] with Basic authentication. Refuses an answer of
  /// more than [maxBytes] while it arrives and cancels the whole request
  /// after [deadline]; a redirect is returned as its status, never followed.
  ///
  /// [uri] must be the pinned endpoint exactly; any other address fails with
  /// [EwsEndpointRefused] before the credentials are used at all. The
  /// platforms' cleartext rules do not reach dio's `dart:io` sockets, so this
  /// is also the check that keeps the password off a plaintext connection.
  Future<EwsReply> post(
    Dio dio,
    Uri uri,
    MailCredentials credentials, {
    required String soapAction,
    required String body,
    required int maxBytes,
    required Duration deadline,
  }) => _serial(() async {
    if (!_isPinnedEndpoint(uri)) throw const EwsEndpointRefused();
    final Digest fingerprint = _fingerprintOf(credentials);
    final refused = _refused;
    if (refused != null &&
        refused.fingerprint == fingerprint &&
        _now().difference(refused.at) < refusalHold) {
      throw const EwsCredentialsRefused();
    }
    final CancelToken cancelToken = CancelToken();
    var expired = false;
    final Timer timer = Timer(deadline, () {
      expired = true;
      cancelToken.cancel('deadline');
    });
    try {
      final Response<ResponseBody> response = await dio.postUri<ResponseBody>(
        uri,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          contentType: 'text/xml; charset=utf-8',
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: <String, String>{
            'Authorization':
                'Basic ${base64Encode(utf8.encode('${credentials.emailAddress}:${credentials.password}'))}',
            'SOAPAction': soapAction,
          },
        ),
      );
      final int status = response.statusCode ?? 0;
      if (status == 401) {
        _refused = (fingerprint: fingerprint, at: _now());
      } else if (_refused?.fingerprint == fingerprint) {
        _refused = null;
      }
      if (status < 200 || status >= 300) {
        // Dio would otherwise go on receiving a body nobody reads.
        cancelToken.cancel('unread');
        return EwsReply(status);
      }
      return EwsReply(status, await _read(response, maxBytes, cancelToken));
    } on DioException {
      if (expired) throw const EwsDeadlineExceeded();
      rethrow;
    } finally {
      timer.cancel();
    }
  });

  /// Dio keeps receiving a body it handed out until its request is
  /// canceled, so a refusal cancels [cancelToken].
  static Future<String> _read(
    Response<ResponseBody> response,
    int maxBytes,
    CancelToken cancelToken,
  ) async {
    final ResponseBody? body = response.data;
    if (body == null) return '';
    final BytesBuilder bytes = BytesBuilder(copy: false);
    try {
      await for (final Uint8List chunk in body.stream) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const EwsResponseTooLarge();
        }
        bytes.add(chunk);
      }
    } on EwsResponseTooLarge {
      cancelToken.cancel('too large');
      rethrow;
    } on DioException {
      rethrow;
    } catch (error, stackTrace) {
      // Dio hands errors of a body it streams on raw (a connection closed
      // mid-answer is an HttpException); callers map Dio's errors, as they
      // did while Dio read the body itself.
      cancelToken.cancel('failed');
      Error.throwWithStackTrace(
        DioException(requestOptions: response.requestOptions, error: error),
        stackTrace,
      );
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  }

  static Digest _fingerprintOf(MailCredentials credentials) => sha256.convert(
    utf8.encode('${credentials.emailAddress}\u0000${credentials.password}'),
  );

  /// The one address the Basic header may go to (AGENTS.md §2).
  ///
  /// Spelled out here rather than read from `HsaMailProfile`: a profile is an
  /// overridable class, and the check that keeps the university password on
  /// the university's own server must not take its answer from the value it
  /// checks.
  static bool _isPinnedEndpoint(Uri uri) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      uri.host == 'mail.hs-anhalt.de' &&
      uri.port == 443 &&
      uri.path == '/EWS/Exchange.asmx' &&
      !uri.hasQuery &&
      !uri.hasFragment;

  Future<T> _serial<T>(Future<T> Function() action) {
    final Future<T> result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
