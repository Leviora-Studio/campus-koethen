// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../images/bounded_image.dart';
import '../images/encoded_image_size.dart';
import 'api_config.dart';

/// Maximum byte size accepted for an editorial image, matching the backend's
/// `MEDIA_MAX_BYTES` limit (12 MiB).
const int kCampusMediaMaxBytes = 12 * 1024 * 1024;

/// Thrown when an editorial image fetch violates origin, redirect, content-type,
/// size, or decoded-pixel limits. Carries no URL or upstream payload.
class CampusMediaRejectedException implements Exception {
  const CampusMediaRejectedException(this.reason);

  final String reason;

  @override
  String toString() => 'CampusMediaRejectedException($reason)';
}

/// Single-origin, redirect-free, byte- and pixel-bounded [FileService] for
/// editorial images served by the Campus API.
///
/// `flutter_cache_manager`'s default [HttpFileService] uses `package:http` with
/// automatic redirects (up to 5 hops) and unbounded streams — bypassing the
/// app's single-origin boundary (AGENTS.md §2.1), cleartext guard (§3), and
/// [BoundedImage] pixel limit.
class CampusMediaFileService extends FileService {
  CampusMediaFileService({
    Dio? dio,
    String? baseUrl,
    bool? allowLoopback,
    this.maxBytes = kCampusMediaMaxBytes,
    this.maxPixels = maxDecodedImagePixels,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: ApiConfig.connectTimeout,
               receiveTimeout: ApiConfig.receiveTimeout,
               followRedirects: false,
               maxRedirects: 0,
               validateStatus: (_) => true,
             ),
           ),
       _baseUrl = baseUrl ?? ApiConfig.baseUrl,
       _allowLoopback = allowLoopback ?? ApiConfig.allowLocalApi;

  static const Map<String, String> _allowedMimeExtensions = <String, String>{
    'image/jpeg': '.jpg',
    'image/png': '.png',
    'image/webp': '.webp',
    'image/gif': '.gif',
  };

  static const int _maxDiscardedBytes = 64 * 1024;

  final Dio _dio;
  final String _baseUrl;
  final bool _allowLoopback;
  final int maxBytes;
  final int maxPixels;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final Uri uri = _validateUrl(url);
    final Map<String, String> requestHeaders = <String, String>{
      HttpHeaders.acceptHeader: 'image/jpeg, image/png, image/webp, image/gif',
    };
    if (headers != null) {
      for (final MapEntry<String, String> entry in headers.entries) {
        final String lower = entry.key.toLowerCase();
        if (lower == HttpHeaders.ifNoneMatchHeader ||
            lower == HttpHeaders.ifModifiedSinceHeader) {
          requestHeaders[lower] = entry.value;
        }
      }
    }

    final CancelToken transfer = CancelToken();
    final Response<ResponseBody> response;
    try {
      response = await _dio.requestUri<ResponseBody>(
        uri,
        cancelToken: transfer,
        options: Options(
          method: 'GET',
          headers: requestHeaders,
          responseType: ResponseType.stream,
          followRedirects: false,
          maxRedirects: 0,
          validateStatus: (_) => true,
        ),
      );
    } catch (_) {
      throw const CampusMediaRejectedException('transport');
    }

    final int status = response.statusCode ?? 0;
    final String? eTag = response.headers.value(HttpHeaders.etagHeader);
    final DateTime validTill = _parseValidTill(
      response.headers.value(HttpHeaders.cacheControlHeader),
    );

    if (status == HttpStatus.notModified) {
      await _discard(response, transfer);
      return _VerifiedMediaResponse(
        statusCode: HttpStatus.notModified,
        bytes: Uint8List(0),
        eTag: eTag,
        validTill: validTill,
        fileExtension: _extensionFromPath(uri.path),
      );
    }

    if (status != HttpStatus.ok) {
      await _discard(response, transfer);
      throw const CampusMediaRejectedException('status');
    }

    final String rawType =
        response.headers.value(HttpHeaders.contentTypeHeader) ?? '';
    final String bareMime = rawType.split(';').first.trim().toLowerCase();
    final String? extension = _allowedMimeExtensions[bareMime];
    if (extension == null) {
      await _discard(response, transfer);
      throw const CampusMediaRejectedException('mime');
    }

    final Uint8List bytes = await _readCapped(response, transfer, maxBytes);
    final ({int width, int height})? size = encodedImageSize(bytes);
    if (size == null ||
        imageDimensionsExceedMaxPixels(size.width, size.height, maxPixels)) {
      throw const CampusMediaRejectedException('dimensions');
    }

    return _VerifiedMediaResponse(
      statusCode: HttpStatus.ok,
      bytes: bytes,
      eTag: eTag,
      validTill: validTill,
      fileExtension: extension,
    );
  }

  Uri _validateUrl(String url) {
    if (ApiConfig.validateBaseUrl(
          _baseUrl,
          isExplicitlyConfigured: true,
          allowLoopback: _allowLoopback,
        ) !=
        null) {
      throw const CampusMediaRejectedException('origin_config');
    }
    final Uri origin = Uri.parse(_baseUrl);
    final Uri? uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.isAbsolute ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const CampusMediaRejectedException('malformed');
    }
    if (uri.scheme != origin.scheme ||
        uri.host != origin.host ||
        uri.port != origin.port) {
      throw const CampusMediaRejectedException('origin_mismatch');
    }
    if (ApiConfig.resolveMediaUrl(uri.path, baseUrl: _baseUrl) == null) {
      throw const CampusMediaRejectedException('path');
    }
    return uri;
  }

  static Future<Uint8List> _readCapped(
    Response<ResponseBody> response,
    CancelToken transfer,
    int limit,
  ) async {
    final ResponseBody? body = response.data;
    if (body == null) return Uint8List(0);
    final int? declared = int.tryParse(
      response.headers.value(Headers.contentLengthHeader)?.trim() ?? '',
    );
    final BytesBuilder builder = BytesBuilder(copy: false);
    try {
      if (declared != null && declared > limit) {
        throw const CampusMediaRejectedException('size');
      }
      await for (final Uint8List chunk in body.stream) {
        if (builder.length + chunk.length > limit) {
          throw const CampusMediaRejectedException('size');
        }
        builder.add(chunk);
      }
    } catch (error) {
      if (!transfer.isCancelled) transfer.cancel('refused');
      if (error is CampusMediaRejectedException) rethrow;
      throw const CampusMediaRejectedException('stream');
    }
    return builder.takeBytes();
  }

  static Future<void> _discard(
    Response<ResponseBody> response,
    CancelToken transfer,
  ) async {
    try {
      await _readCapped(response, transfer, _maxDiscardedBytes);
    } catch (_) {}
  }

  /// The longest a server may ask for an image to be kept without asking.
  static const Duration _maxAge = Duration(days: 30);

  static DateTime _parseValidTill(String? cacheControl) {
    Duration age = const Duration(days: 7);
    if (cacheControl != null) {
      for (final String part in cacheControl.split(',')) {
        final String directive = part.trim().toLowerCase();
        if (directive == 'no-cache' || directive == 'no-store') {
          return DateTime.now();
        }
        if (directive.startsWith('max-age=')) {
          final int? seconds = int.tryParse(directive.substring(8).trim());
          if (seconds != null) {
            if (seconds <= 0) {
              age = Duration.zero;
            } else {
              // Capped: a number no date can be moved by made `add` throw, and
              // a picture must not stay unchecked for years either.
              age = seconds >= _maxAge.inSeconds
                  ? _maxAge
                  : Duration(seconds: seconds);
            }
          }
        }
      }
    }
    return DateTime.now().add(age);
  }

  static String _extensionFromPath(String path) {
    final int dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return '';
    return path.substring(dot).toLowerCase();
  }
}

class _VerifiedMediaResponse implements FileServiceResponse {
  _VerifiedMediaResponse({
    required this.statusCode,
    required this.bytes,
    required this.eTag,
    required this.validTill,
    required this.fileExtension,
  });

  final Uint8List bytes;

  @override
  final int statusCode;

  @override
  Stream<List<int>> get content => bytes.isEmpty
      ? const Stream<List<int>>.empty()
      : Stream<List<int>>.value(bytes);

  @override
  int? get contentLength => bytes.length;

  @override
  final DateTime validTill;

  @override
  final String? eTag;

  @override
  final String fileExtension;
}

/// Dedicated disk cache manager for editorial images published by the Campus API.
class CampusMediaCacheManager extends CacheManager with ImageCacheManager {
  static const String key = 'campusMediaImageCache';

  static final CampusMediaCacheManager instance = CampusMediaCacheManager._();

  CampusMediaCacheManager._()
    : super(
        Config(
          key,
          stalePeriod: const Duration(days: 7),
          maxNrOfCacheObjects: 200,
          fileService: CampusMediaFileService(),
        ),
      );
}
