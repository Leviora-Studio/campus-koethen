// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/network/bounded_response.dart';
import '../domain/case_status.dart';
import '../domain/gremio_origin.dart';
import '../domain/retry_after.dart';
import '../domain/status_gateway.dart';
import 'requests_api_config.dart';

/// Reads the public state of one case.
///
/// **POST, with the link in the JSON body.** The status link is a bearer
/// credential; as a query parameter it would land in proxy logs, access logs,
/// monitoring and browser history. The body keeps it out of all of them. The
/// call carries no idempotency key — it changes nothing and may be repeated.
///
/// The link is only ever sent to the configured instance's own status
/// endpoint. It is checked against the origin allowlist first: a stored link
/// that points somewhere else is not fetched and not forwarded, because doing
/// either would hand the token to whoever owns that host.
class GremioStatusGateway implements StatusGateway {
  GremioStatusGateway({required Dio dio, required String baseUrl})
    : this._(
        dio,
        RequestsApiConfig.stripTrailingSlash(baseUrl.trim()),
        GremioOrigin.parse(baseUrl),
      );

  GremioStatusGateway._(this._dio, this._base, this._origin);

  final Dio _dio;
  final String _base;
  final GremioOrigin? _origin;

  static const int maxResponseBytes = 1024 * 1024;

  @override
  Future<StatusResult> fetch(String statusUrl) async {
    final GremioOrigin? origin = _origin;
    if (origin == null) return const StatusNotConnected();
    // A link from another origin is treated exactly like a malformed one: it
    // is never sent anywhere, not even to our own endpoint.
    if (!origin.allows(statusUrl)) return const StatusLinkInvalid();

    final CancelToken cancelToken = CancelToken();
    try {
      final Response<ResponseBody> response = await _dio.post<ResponseBody>(
        '$_base${RequestsApiConfig.statusPath}',
        data: <String, dynamic>{'statusUrl': statusUrl},
        cancelToken: cancelToken,
        options: Options(
          // The body contains a bearer-equivalent status link. No response may
          // choose a second destination for it, even with a custom Dio client.
          followRedirects: false,
          responseType: ResponseType.stream,
          headers: <String, String>{'Accept': 'application/json'},
          contentType: Headers.jsonContentType,
          receiveTimeout: RequestsApiConfig.receiveTimeout,
          validateStatus: (int? status) => status != null && status < 500,
        ),
      );
      return await _read(response, cancelToken);
    } on ResponseTooLargeException {
      return const StatusUnavailable('response-too-large');
    } on DioException catch (error) {
      if (!cancelToken.isCancelled) cancelToken.cancel('error');
      return _readTransportError(error);
    }
  }

  Future<StatusResult> _read(
    Response<dynamic> response,
    CancelToken cancelToken,
  ) async {
    final int status = response.statusCode ?? 0;

    if (status == 200) {
      final Object? data = await _decodeBoundedJson(response, cancelToken);
      final CaseStatus? parsed = CaseStatus.fromJson(data);
      // A body that does not match the contract is a temporary read failure,
      // never "the case is gone".
      return parsed == null
          ? const StatusUnavailable('unreadable-body')
          : StatusLoaded(parsed);
    }

    if (!cancelToken.isCancelled) cancelToken.cancel('refused');
    return switch (status) {
      400 => const StatusLinkInvalid(),
      404 => const StatusNotFound(),
      429 => StatusRateLimited(
        retryAfter: parseRetryAfterSeconds(
          response.headers.value('Retry-After'),
        ),
      ),
      // 413 and 415 are protocol faults on our side. They are reported as
      // unavailable, not as a missing case — deleting a record over one would
      // destroy the only way back to it.
      _ => StatusUnavailable('http-$status'),
    };
  }

  static Future<Object?> _decodeBoundedJson(
    Response<dynamic> response,
    CancelToken cancelToken,
  ) async {
    final Object? raw = response.data;
    if (raw is! ResponseBody) return raw;
    final String text = await readBoundedTextResponse(
      Response<ResponseBody>(
        data: raw,
        headers: response.headers,
        requestOptions: response.requestOptions,
        isRedirect: response.isRedirect,
        statusCode: response.statusCode,
        statusMessage: response.statusMessage,
        redirects: response.redirects,
        extra: response.extra,
      ),
      cancelToken,
      maxBytes: maxResponseBytes,
    );
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  static StatusResult _readTransportError(DioException error) {
    final int? status = error.response?.statusCode;
    if (status != null) return StatusUnavailable('http-$status');
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => const StatusUnavailable('transport'),
      DioExceptionType.unknown when error.error is SocketException =>
        const StatusUnavailable('transport'),
      // A type name, never the link.
      _ => StatusUnavailable('dio-${error.type.name}'),
    };
  }
}
