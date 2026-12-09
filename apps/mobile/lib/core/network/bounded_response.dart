// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io' show TlsException;
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Thrown when a streamed HTTP response exceeds the caller's byte budget.
class ResponseTooLargeException implements Exception {
  const ResponseTooLargeException();
}

/// Reads a streamed Dio response body into a decoded string up to [maxBytes],
/// canceling [cancelToken] immediately if the declared `Content-Length` or the
/// incoming stream exceeds [maxBytes].
///
/// Unlike `ResponseType.plain`, Dio's `ResponseType.stream` surfaces raw
/// `dart:io` stream errors (`SocketException`, `HttpException`, `TlsException`)
/// unwrapped. Any unexpected stream error cancels [cancelToken] and is wrapped
/// into a classified [DioException] so callers never leak raw URIs or break
/// offline fallbacks.
Future<String> readBoundedTextResponse(
  Response<ResponseBody> response,
  CancelToken cancelToken, {
  required int maxBytes,
}) async {
  final int? declaredLength = int.tryParse(
    response.headers.value(Headers.contentLengthHeader) ?? '',
  );
  if (declaredLength != null && declaredLength > maxBytes) {
    cancelToken.cancel('response-too-large');
    throw const ResponseTooLargeException();
  }
  final ResponseBody? body = response.data;
  if (body == null) return '';

  final BytesBuilder builder = BytesBuilder(copy: false);
  try {
    await for (final Uint8List chunk in body.stream) {
      if (builder.length + chunk.length > maxBytes) {
        cancelToken.cancel('response-too-large');
        throw const ResponseTooLargeException();
      }
      builder.add(chunk);
    }
  } on ResponseTooLargeException {
    rethrow;
  } on DioException {
    if (!cancelToken.isCancelled) cancelToken.cancel('stream-error');
    rethrow;
  } on TimeoutException catch (error) {
    if (!cancelToken.isCancelled) cancelToken.cancel('stream-timeout');
    throw DioException(
      requestOptions: response.requestOptions,
      type: DioExceptionType.receiveTimeout,
      error: error,
    );
  } catch (error) {
    if (!cancelToken.isCancelled) cancelToken.cancel('stream-error');
    // By type, never by `runtimeType.toString()`: release builds are
    // obfuscated, and the name no longer reads "Handshake" or "Tls" there.
    // `HandshakeException` and `CertificateException` are both a
    // `TlsException`.
    final DioExceptionType kind = error is TlsException
        ? DioExceptionType.badCertificate
        : DioExceptionType.connectionError;
    throw DioException(
      requestOptions: response.requestOptions,
      type: kind,
      error: error,
    );
  }
  final Uint8List bytes = builder.takeBytes();
  if (bytes.isEmpty) return '';

  final String contentType =
      (response.headers.value(Headers.contentTypeHeader) ?? '').toLowerCase();
  if (contentType.contains('iso-8859-1') || contentType.contains('latin1')) {
    return latin1.decode(bytes);
  }
  return utf8.decode(bytes, allowMalformed: true);
}
