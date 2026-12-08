// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A long body of 64 KiB chunks, one per turn of the event loop as a network
/// delivers them, that counts how many chunks it handed out.
///
/// Dio keeps reading a streamed body it handed out until its request is
/// canceled; [sent] shows whether a refused answer went on arriving.
class PacedBody {
  PacedBody({this.chunks = 1024});

  final int chunks;
  int sent = 0;

  ResponseBody response(int status, String mediaType, {int? length}) =>
      ResponseBody(
        _stream(),
        status,
        headers: <String, List<String>>{
          'content-type': <String>[mediaType],
          'content-length': ?(length == null ? null : <String>['$length']),
        },
      );

  Stream<Uint8List> _stream() async* {
    final Uint8List chunk = Uint8List(64 * 1024);
    for (var i = 0; i < chunks; i++) {
      await Future<void>.delayed(Duration.zero);
      sent++;
      yield chunk;
    }
  }

  /// Whether the body stopped arriving once it was refused: at most one
  /// chunk more a moment later, and never all of it.
  Future<bool> stoppedAfterRefusal() async {
    final int atRefusal = sent;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return sent - atRefusal <= 1 && sent < chunks;
  }
}

/// Answers every request with [body].
class PacedAdapter implements HttpClientAdapter {
  PacedAdapter(this.body);

  final ResponseBody Function(RequestOptions request) body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) await requestStream.drain<void>();
    return body(options);
  }

  @override
  void close({bool force = false}) {}
}
