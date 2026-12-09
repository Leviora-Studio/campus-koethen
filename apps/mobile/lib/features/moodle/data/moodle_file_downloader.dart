// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io' show TlsException;
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/documents/app_document.dart';
import '../../../core/network/uri_segments.dart';
import '../domain/moodle_downloader.dart';
import '../domain/moodle_failure.dart';
import '../domain/moodle_profile.dart';
import 'moodle_http_client.dart';

/// Downloads a single Moodle file on demand into memory.
///
/// Security policy, all central and non-bypassable:
///  * the file URL must be HTTPS on `moodle.hs-anhalt.de` — otherwise the
///    request is refused and the token is never sent;
///  * the token travels in the POST body, never in the URL;
///  * redirects are never followed with the token;
///  * a declared size or an actual stream exceeding [kMaxInMemoryPreviewBytes]
///    aborts with [MoodleFailureKind.fileTooLarge];
///  * a cancelled or failed transfer keeps no partial bytes (the buffer is
///    local and simply discarded — nothing is written to disk);
///  * a cancel aborts the request itself and ends with
///    [MoodleDownloadCancelled], never with a failure;
///  * the Moodle transport timeouts apply, so a hung connection ends with
///    [MoodleFailureKind.timeout] instead of waiting forever.
class MoodleFileDownloaderImpl implements MoodleFileDownloader {
  MoodleFileDownloaderImpl({
    Dio? dio,
    this.profile = const MoodleProfile(),
    this.maxBytes = kMaxInMemoryPreviewBytes,
    this.receiveTimeout = kMoodleReceiveTimeout,
  }) : _dio = dio ?? Dio();

  final Dio _dio;
  final MoodleProfile profile;
  final int maxBytes;
  final Duration receiveTimeout;

  @override
  Future<AppDocument> download({
    required String token,
    required String fileUrl,
    required String fileName,
    String? declaredMimeType,
    int? declaredSize,
    MoodleDownloadProgress? onProgress,
    MoodleDownloadCancel? cancel,
  }) async {
    final Uri? uri = _validatedDownloadUri(fileUrl);
    if (uri == null) {
      // Wrong scheme, host, path or query: never attach the token, never send.
      throw const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
    }
    if (declaredSize != null && declaredSize > maxBytes) {
      throw const MoodleFailure(MoodleFailureKind.fileTooLarge);
    }
    if (cancel?.isCancelled ?? false) throw const MoodleDownloadCancelled();

    // Bound to the caller's handle so a cancel aborts the request itself,
    // whether it still waits for headers or its body has stopped arriving.
    final CancelToken cancelToken = CancelToken();
    unawaited(cancel?.whenCancelled.then((_) => cancelToken.cancel()));

    late final Response<ResponseBody> response;
    try {
      response = await _dio.postUri<ResponseBody>(
        uri,
        data: <String, String>{'token': token},
        // Pinned per request, like the redirect policy, so they also hold for
        // an injected Dio: without them a hung connection kept the file tile
        // locked indefinitely.
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          connectTimeout: kMoodleConnectTimeout,
          sendTimeout: kMoodleSendTimeout,
          receiveTimeout: receiveTimeout,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw _classify(error, cancel);
    }

    // Dio keeps reading a streamed body it handed out until its request is
    // canceled, so every answer refused from here on cancels it: a refused
    // or oversized file must not go on loading in the background.
    Never refuse(MoodleFailureKind kind) {
      cancelToken.cancel('refused');
      throw MoodleFailure(kind);
    }

    final int status = response.statusCode ?? 0;
    if (status >= 300 && status < 400) {
      refuse(MoodleFailureKind.tlsOrHostRejected);
    }
    if (status == 401 || status == 403 || status == 404) {
      refuse(MoodleFailureKind.permissionDenied);
    }
    if (status >= 500) {
      refuse(MoodleFailureKind.serviceUnavailable);
    }
    if (status < 200 || status >= 300) {
      refuse(MoodleFailureKind.downloadFailed);
    }

    final int? contentLength = int.tryParse(
      response.headers.value(Headers.contentLengthHeader) ?? '',
    );
    if (contentLength != null && contentLength > maxBytes) {
      refuse(MoodleFailureKind.fileTooLarge);
    }

    final ResponseBody? body = response.data;
    if (body == null) {
      refuse(MoodleFailureKind.downloadFailed);
    }

    final BytesBuilder builder = BytesBuilder(copy: false);
    try {
      await for (final Uint8List chunk in body.stream) {
        if (cancel?.isCancelled ?? false) {
          throw const MoodleDownloadCancelled();
        }
        builder.add(chunk);
        if (builder.length > maxBytes) {
          refuse(MoodleFailureKind.fileTooLarge);
        }
        if (contentLength != null && contentLength > 0) {
          onProgress?.call(builder.length / contentLength);
        } else {
          onProgress?.call(null);
        }
      }
    } on MoodleFailure {
      rethrow;
    } on MoodleDownloadCancelled {
      cancelToken.cancel('canceled');
      rethrow;
    } catch (error) {
      // Any transport error mid-stream: discard the partial buffer.
      cancelToken.cancel('failed');
      throw _classify(error, cancel);
    }
    if (cancel?.isCancelled ?? false) throw const MoodleDownloadCancelled();

    final Uint8List data = builder.takeBytes();
    return AppDocument(
      filename: fileName,
      mediaType: mediaTypeFor(fileName, declared: declaredMimeType),
      bytes: data,
      sizeBytes: data.length,
    );
  }

  static const int _maxDownloadUrlLength = 2048;
  static final RegExp _unsafeRawUrlChars = RegExp(r'[\x00-\x1f\x7f\\]');
  static final RegExp _encodedPathControl = RegExp(
    r'%(?:2e|2f|5c|25)',
    caseSensitive: false,
  );
  static final RegExp _dotSegment = RegExp(r'(?:^|/)\.{1,2}(?:/|$)');
  static final RegExp _positiveInt = RegExp(r'^[1-9][0-9]*$');
  static final RegExp _safePreviewParam = RegExp(r'^[A-Za-z0-9_-]{1,32}$');

  /// Ensures [rawUrl] targets a Moodle webservice pluginfile download on the
  /// pinned host before attaching the webservice token in the POST body.
  Uri? _validatedDownloadUri(String rawUrl) {
    final String value = rawUrl.trim();
    if (value.isEmpty ||
        value.length > _maxDownloadUrlLength ||
        _unsafeRawUrlChars.hasMatch(value)) {
      return null;
    }
    final Uri? uri = Uri.tryParse(value);
    if (uri == null || !profile.allows(uri) || uri.hasFragment) return null;
    final String rawPath = value.split('?').first;
    if (_encodedPathControl.hasMatch(rawPath) ||
        _dotSegment.hasMatch(uri.path)) {
      return null;
    }
    if (!uri.path.startsWith('/webservice/pluginfile.php/')) return null;
    final List<String>? segments = decodedPathSegments(uri);
    if (segments == null ||
        segments.length < 6 ||
        segments[0] != 'webservice' ||
        segments[1] != 'pluginfile.php' ||
        !_positiveInt.hasMatch(segments[2])) {
      return null;
    }
    for (final String segment in segments.skip(2)) {
      if (segment.isEmpty ||
          segment == '.' ||
          segment == '..' ||
          segment.contains(RegExp(r'[/\\\x00-\x1f\x7f]'))) {
        return null;
      }
    }
    final Map<String, List<String>> parameters;
    try {
      parameters = uri.queryParametersAll;
    } on FormatException {
      // Escapes that are not UTF-8: refused like any other unknown query,
      // instead of a raw parser error reaching the file tile.
      return null;
    } on ArgumentError {
      return null;
    }
    for (final MapEntry<String, List<String>> entry in parameters.entries) {
      if (entry.value.length != 1) return null;
      final String paramValue = entry.value.single;
      switch (entry.key) {
        case 'forcedownload':
          if (paramValue != '0' && paramValue != '1') return null;
        case 'preview':
          if (!_safePreviewParam.hasMatch(paramValue)) return null;
        default:
          return null;
      }
    }
    return uri;
  }

  /// A deliberate cancel stays a cancel even if the transport reports it as
  /// some other error; only real transport problems become failures.
  Exception _classify(Object error, MoodleDownloadCancel? cancel) {
    if ((cancel?.isCancelled ?? false) ||
        (error is DioException && error.type == DioExceptionType.cancel)) {
      return const MoodleDownloadCancelled();
    }
    if (error is DioException &&
        error.type == DioExceptionType.badCertificate) {
      return const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
    }
    // By type: an obfuscated release build renames the class.
    if (error is DioException &&
        error.type == DioExceptionType.unknown &&
        error.error is TlsException) {
      return const MoodleFailure(MoodleFailureKind.tlsOrHostRejected);
    }
    if (error is DioException &&
        (error.type == DioExceptionType.connectionTimeout ||
            error.type == DioExceptionType.sendTimeout ||
            error.type == DioExceptionType.receiveTimeout)) {
      return const MoodleFailure(MoodleFailureKind.timeout);
    }
    if (error is DioException &&
        error.type == DioExceptionType.connectionError) {
      return const MoodleFailure(MoodleFailureKind.networkUnavailable);
    }
    return const MoodleFailure(MoodleFailureKind.downloadFailed);
  }
}
