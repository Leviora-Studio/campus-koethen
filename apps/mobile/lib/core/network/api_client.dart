// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:dio/dio.dart';

import 'api_config.dart';
import 'api_failure.dart';
import 'api_meta.dart';
import 'bounded_response.dart';
import 'json.dart';

/// Thin typed wrapper around `dio` for the Campus API.
///
/// Responsibilities:
/// * attach the resolved locale to every request,
/// * unwrap the `{ data, meta }` envelope,
/// * translate transport errors into [ApiFailure].
///
/// It knows nothing about Strapi or any upstream data source — the app only
/// ever talks to `/v1` of the Campus API.
class ApiClient {
  ApiClient({Dio? dio, bool? allowLoopback})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: ApiConfig.root,
              connectTimeout: ApiConfig.connectTimeout,
              receiveTimeout: ApiConfig.receiveTimeout,
              followRedirects: false,
              maxRedirects: 0,
              responseType: ResponseType.json,
              headers: const <String, String>{'Accept': 'application/json'},
            ),
          ) {
    // Enforce no-redirect at the Dio base-options level too so direct
    // mutations (`client.dio.put(...)`) never silently follow server redirects.
    _dio.options
      ..followRedirects = false
      ..maxRedirects = 0;
    final bool permitsLoopback =
        allowLoopback ??
        (dio == null ? ApiConfig.allowLocalApi : _isLoopbackBaseUrl(dio));
    final Uri? pinnedBase = Uri.tryParse(_dio.options.baseUrl);
    _dio.interceptors.add(
      _CleartextGuard(allowLoopback: permitsLoopback, pinnedBase: pinnedBase),
    );
  }

  static bool _isLoopbackBaseUrl(Dio dio) {
    final Uri? base = Uri.tryParse(dio.options.baseUrl);
    return base != null &&
        base.scheme == 'http' &&
        ApiConfig.isLoopbackHost(base.host);
  }

  final Dio _dio;

  /// Hard cap on Campus API JSON envelopes so a misbehaving or compromised
  /// server cannot force unbounded heap allocation while streaming a response.
  static const int maxResponseBytes = 8 * 1024 * 1024;
  static const int _maxErrorResponseBytes = 64 * 1024;

  Dio get dio => _dio;

  /// Performs a `GET` and parses the envelope.
  ///
  /// [query] entries with a `null` value are dropped, which is how a parameter
  /// can be *omitted*. An empty string value is preserved on purpose — the
  /// `channels=` contract depends on the difference between "absent" and
  /// "present but empty".
  Future<ApiResponse<T>> get<T>(
    String path, {
    required T Function(Object? data) parse,
    Map<String, Object?> query = const <String, Object?>{},
    String? locale,
  }) async {
    final Map<String, Object?> parameters = <String, Object?>{};
    for (final MapEntry<String, Object?> entry in query.entries) {
      final Object? value = entry.value;
      if (value != null) parameters[entry.key] = value;
    }
    if (locale != null) parameters['locale'] = locale;

    final CancelToken cancelToken = CancelToken();
    try {
      final Response<ResponseBody> response = await _dio.get<ResponseBody>(
        path,
        queryParameters: parameters,
        cancelToken: cancelToken,
        // The configured API origin decides the network boundary. A response
        // must not silently replace it with a second host, even though these
        // public reads carry no authentication token. Stream with a strict
        // byte budget so an oversized response cannot exhaust app memory.
        options: Options(
          followRedirects: false,
          responseType: ResponseType.stream,
          validateStatus: (_) => true,
        ),
      );
      final int? status = response.statusCode;
      if (status == null || status < 200 || status >= 300) {
        final Object? decodedError = await _decodeBoundedJson(
          response,
          cancelToken,
          maxBytes: _maxErrorResponseBytes,
          ignoreErrors: true,
        );
        throw _statusToFailure(status, decodedError);
      }
      final Object? decoded = await _decodeBoundedJson(
        response,
        cancelToken,
        maxBytes: maxResponseBytes,
      );
      final Map<String, dynamic>? body = asJsonMap(decoded);
      if (body == null) {
        throw const ApiFailure(kind: ApiFailureKind.unknown);
      }
      return ApiResponse<T>(
        data: parse(body['data']),
        meta: ApiMeta.fromJson(body['meta']),
      );
    } on ResponseTooLargeException {
      throw const ApiFailure(kind: ApiFailureKind.unknown);
    } on DioException catch (error) {
      throw _toFailure(error);
    } on ApiFailure {
      rethrow;
    } catch (_) {
      if (!cancelToken.isCancelled) cancelToken.cancel('refused');
      throw const ApiFailure(kind: ApiFailureKind.unknown);
    }
  }

  static Future<Object?> _decodeBoundedJson(
    Response<dynamic> response,
    CancelToken cancelToken, {
    required int maxBytes,
    bool ignoreErrors = false,
  }) async {
    final Object? raw = response.data;
    if (raw is! ResponseBody) return raw;
    try {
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
        maxBytes: maxBytes,
      );
      if (text.trim().isEmpty) return null;
      return jsonDecode(text);
    } catch (_) {
      if (ignoreErrors) return null;
      rethrow;
    }
  }

  static ApiFailure _statusToFailure(int? status, Object? data) {
    final Map<String, dynamic>? errorBody = asJsonMap(
      asJsonMap(data)?['error'],
    );
    final String? code = asString(errorBody?['code']);

    if (status == null) {
      return const ApiFailure(kind: ApiFailureKind.network);
    }
    if (status == 404) {
      return ApiFailure(
        kind: ApiFailureKind.notFound,
        code: code,
        statusCode: status,
      );
    }
    if (status == 504) {
      return ApiFailure(
        kind: ApiFailureKind.timeout,
        code: code,
        statusCode: status,
      );
    }
    if (status >= 500) {
      return ApiFailure(
        kind: ApiFailureKind.server,
        code: code,
        statusCode: status,
      );
    }
    if (status >= 400) {
      return ApiFailure(
        kind: ApiFailureKind.badRequest,
        code: code,
        statusCode: status,
      );
    }
    return ApiFailure(
      kind: ApiFailureKind.unknown,
      code: code,
      statusCode: status,
    );
  }

  static ApiFailure _toFailure(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const ApiFailure(kind: ApiFailureKind.timeout);
      case DioExceptionType.connectionError:
      case DioExceptionType.cancel:
        return const ApiFailure(kind: ApiFailureKind.network);
      case DioExceptionType.badCertificate:
        return const ApiFailure(kind: ApiFailureKind.network);
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        break;
    }

    return _statusToFailure(error.response?.statusCode, error.response?.data);
  }
}

/// Refuses a request that would leave this device in the clear.
///
/// iOS ATS and Android's `usesCleartextTraffic=false` cover the platforms'
/// own network stacks only. dio talks through `dart:io` sockets, which
/// neither rule reaches. Release builds already refuse a non-HTTPS
/// `API_BASE_URL`; this guard keeps every other build, and reactions and
/// votes sent through [ApiClient.dio], from sending plain HTTP to another
/// machine. A development API on this device stays reachable.
class _CleartextGuard extends Interceptor {
  _CleartextGuard({required this.allowLoopback, required this.pinnedBase})
    : pinnedPathPrefix = _normalizeBasePath(pinnedBase?.path ?? '');

  final bool allowLoopback;
  final Uri? pinnedBase;
  final String pinnedPathPrefix;

  static const bool _isRelease = bool.fromEnvironment('dart.vm.product');
  static final RegExp _dotSegment = RegExp(r'(?:^|/)\.{1,2}(?:/|$)');
  static final RegExp _encodedBackslash = RegExp(r'\\|%5[cC]');
  static final RegExp _encodedDot = RegExp(r'%2[eE]');
  static final RegExp _encodedSlash = RegExp(r'%2[fF]');

  static String _normalizeBasePath(String path) {
    if (path.isEmpty || path == '/') return '';
    return path.replaceFirst(RegExp(r'/+$'), '');
  }

  static bool _hasUnsafePath(String rawPath, String pinnedPathPrefix) {
    if (_encodedBackslash.hasMatch(rawPath) || _dotSegment.hasMatch(rawPath)) {
      return true;
    }
    for (final String segment in rawPath.split('/')) {
      final String dotDecoded = segment.replaceAll(_encodedDot, '.');
      if (dotDecoded == '.' || dotDecoded == '..') return true;
    }
    if (pinnedPathPrefix.isEmpty) return false;
    final bool absoluteUrl =
        rawPath.startsWith('http://') || rawPath.startsWith('https://');
    final String pathOnly = absoluteUrl
        ? (Uri.tryParse(rawPath)?.path ?? '')
        : rawPath;
    final String decoded = pathOnly
        .replaceAll(_encodedDot, '.')
        .replaceAll(_encodedSlash, '/');
    final List<String> prefixSegments = pinnedPathPrefix
        .split('/')
        .where((String s) => s.isNotEmpty)
        .toList(growable: false);
    final List<String> stack = absoluteUrl
        ? <String>[]
        : List<String>.of(prefixSegments);
    for (final String part in decoded.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (stack.isEmpty) return true;
        stack.removeLast();
        if (!absoluteUrl && stack.length < prefixSegments.length) return true;
      } else {
        stack.add(part);
      }
    }
    if (stack.length < prefixSegments.length) return true;
    for (int i = 0; i < prefixSegments.length; i++) {
      if (stack[i] != prefixSegments[i]) return true;
    }
    return false;
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.followRedirects != false) {
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Redirects are refused on the Campus API client.',
        ),
      );
      return;
    }
    final Uri uri = options.uri;
    if (uri.userInfo.isNotEmpty) {
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Credentials in Campus API URLs are refused.',
        ),
      );
      return;
    }
    final bool schemeAllowed =
        uri.scheme == 'https' ||
        (uri.scheme == 'http' &&
            !_isRelease &&
            allowLoopback &&
            ApiConfig.isLoopbackHost(uri.host));
    if (!schemeAllowed) {
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Plain HTTP to another machine is refused.',
        ),
      );
      return;
    }
    final Uri? base = pinnedBase;
    if (base != null && base.hasScheme && base.host.isNotEmpty) {
      if (uri.scheme != base.scheme ||
          uri.host != base.host ||
          uri.port != base.port) {
        handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            message:
                'Off-origin requests are refused on the Campus API client.',
          ),
        );
        return;
      }
      final String rawPath = options.path.split(RegExp(r'[?#]')).first;
      if (_hasUnsafePath(rawPath, pinnedPathPrefix) ||
          (pinnedPathPrefix.isNotEmpty &&
              uri.path != pinnedPathPrefix &&
              !uri.path.startsWith('$pinnedPathPrefix/'))) {
        handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            message: 'Paths outside the configured API prefix are refused.',
          ),
        );
        return;
      }
    }
    handler.next(options);
  }
}
