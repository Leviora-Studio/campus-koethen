// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../../../core/documents/app_document.dart';
import '../../../core/text/bounded_xml.dart';
import '../domain/nextcloud_account.dart';
import '../domain/nextcloud_contact_image.dart';
import '../domain/nextcloud_entry.dart';
import '../domain/nextcloud_failure.dart';
import '../domain/nextcloud_gateway.dart';
import '../domain/nextcloud_profile.dart';

/// Sent with every request of the file explorer. Login Flow v2 names the app
/// password after the user agent of the starting request, so this is what
/// students see under "Geräte & Sitzungen" in Nextcloud.
///
/// ASCII only, hence "Koethen": dart:io sends a header's code units as raw
/// bytes, and the university's Nextcloud answers a Latin-1 "ö" with 500.
const String kNextcloudUserAgent = 'Campi Anhalt (Dateien)';

class NextcloudDavGateway implements NextcloudGateway, NextcloudContactImages {
  NextcloudDavGateway({
    required this._profile,
    Dio? dio,
    this.pollInterval = const Duration(seconds: 1),
    this.maxPollAttempts = 1200,
    this.loginTimeout = const Duration(minutes: 20),
  }) : _dio = dio ?? defaultDio();

  final NextcloudProfile _profile;
  final Dio _dio;
  final Duration pollInterval;
  final int maxPollAttempts;
  final Duration loginTimeout;

  static Dio defaultDio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      followRedirects: false,
      validateStatus: (_) => true,
      headers: <String, Object?>{
        HttpHeaders.userAgentHeader: kNextcloudUserAgent,
      },
    ),
  );

  @override
  Future<NextcloudLoginStart> startLogin() async {
    final CancelToken cancelToken = CancelToken();
    try {
      final Response<ResponseBody> response = await _dio.postUri<ResponseBody>(
        _profile.loginFlowUri,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.stream),
      );
      if (response.statusCode != HttpStatus.ok) {
        cancelToken.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.serviceUnavailable);
      }
      final Map<String, Object?> body = _objectMap(
        await _readCappedJson(response, cancelToken),
      );
      final Map<String, Object?> poll = _objectMap(body['poll']);
      final String token = _boundedString(poll['token'], max: 4096);
      final Uri pollUri = _strictUri(
        _boundedString(poll['endpoint'], max: 2048),
      );
      final Uri loginUri = _strictUri(_boundedString(body['login'], max: 2048));
      if (!_profile.allowsPollUri(pollUri) ||
          !_profile.allowsLoginUri(loginUri)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      return NextcloudLoginStart(
        loginUri: loginUri,
        pollUri: pollUri,
        pollToken: token,
      );
    } on NextcloudFailure {
      rethrow;
    } on DioException catch (error) {
      throw _mapDio(error);
    } catch (_) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
  }

  @override
  Future<NextcloudCredential> completeLogin(
    NextcloudLoginStart start, {
    required Future<void> canceled,
  }) async {
    if (!_profile.allowsPollUri(start.pollUri) ||
        !_validText(start.pollToken, 4096)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    var wasCanceled = false;
    unawaited(canceled.then((_) => wasCanceled = true));
    final Stopwatch elapsed = Stopwatch()..start();

    try {
      for (var attempt = 0; attempt < maxPollAttempts; attempt++) {
        if (elapsed.elapsed >= loginTimeout) {
          throw const NextcloudFailure(NextcloudFailureKind.loginTimedOut);
        }
        if (wasCanceled) {
          throw const NextcloudFailure(NextcloudFailureKind.canceled);
        }
        // Deliberately not cancelable by user cancel. Nextcloud hands out the
        // app password in exactly one 200 answer and then forgets the flow;
        // aborting a poll in flight could discard that answer and leave a
        // password issued that nobody can revoke. The poll is bounded by the
        // transport timeouts and byte cap, and a 200 that lands after a cancel
        // is revoked below.
        final CancelToken pollCancel = CancelToken();
        final Response<ResponseBody> response;
        try {
          response = await _dio.postUri<ResponseBody>(
            start.pollUri,
            data: <String, String>{'token': start.pollToken},
            cancelToken: pollCancel,
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              responseType: ResponseType.stream,
            ),
          );
        } on DioException catch (error) {
          // While the student signs in in the browser, the app is in the
          // background, and Android 15+ blocks its network: every poll fails
          // before it reaches the server. That is the expected state of a
          // pending login, not a failure of it; the next poll after the
          // return collects the app password. Bounded by loginTimeout.
          if (wasCanceled || !_pollNeverReachedServer(error)) rethrow;
          final bool canceledDuringDelay = await _delayOrCancel(canceled);
          if (canceledDuringDelay) {
            throw const NextcloudFailure(NextcloudFailureKind.canceled);
          }
          continue;
        }
        if (wasCanceled) {
          if (response.statusCode == HttpStatus.ok) {
            await _revokeIssuedAfterCancel(response, pollCancel);
          } else {
            pollCancel.cancel('refused');
          }
          throw const NextcloudFailure(NextcloudFailureKind.canceled);
        }
        if (response.statusCode == HttpStatus.notFound) {
          await _discardBody(response, pollCancel);
          final bool canceledDuringDelay = await _delayOrCancel(canceled);
          if (canceledDuringDelay) {
            throw const NextcloudFailure(NextcloudFailureKind.canceled);
          }
          continue;
        }
        if (response.statusCode != HttpStatus.ok) {
          pollCancel.cancel('refused');
          throw const NextcloudFailure(NextcloudFailureKind.loginRejected);
        }
        final Map<String, Object?> body = _objectMap(
          await _readCappedJson(response, pollCancel),
        );
        // Login name and app password first, and nothing else before the
        // `try` below: this answer is the only one that carries the app
        // password, so every later refusal has to be able to revoke it.
        final String loginName = _boundedString(body['loginName'], max: 512);
        final String appPassword = _boundedString(
          body['appPassword'],
          max: 4096,
        );
        final NextcloudCredential issuedCredential = _issuedCredential(
          loginName: loginName,
          appPassword: appPassword,
        );
        try {
          final Uri serverUri = _strictUri(
            _boundedString(body['server'], max: 2048),
          );
          if (!_profile.allows(serverUri) ||
              (serverUri.path.isNotEmpty && serverUri.path != '/') ||
              serverUri.query.isNotEmpty ||
              serverUri.fragment.isNotEmpty) {
            throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
          }
          final String userId = await _fetchUserId(
            loginName: loginName,
            appPassword: appPassword,
            canceled: canceled,
          );
          _profile.davUri(userId: userId, path: '/');
          return NextcloudCredential(
            server: NextcloudProfile.server.toString(),
            loginName: loginName,
            userId: userId,
            appPassword: appPassword,
          );
        } catch (_) {
          await _revokeIgnoringFailure(issuedCredential);
          rethrow;
        }
      }
      throw const NextcloudFailure(NextcloudFailureKind.loginTimedOut);
    } on NextcloudFailure {
      rethrow;
    } on DioException catch (error) {
      if (wasCanceled || CancelToken.isCancel(error)) {
        throw const NextcloudFailure(NextcloudFailureKind.canceled);
      }
      throw _mapDio(error);
    } catch (_) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
  }

  Future<String> _fetchUserId({
    required String loginName,
    required String appPassword,
    required Future<void> canceled,
  }) async {
    final CancelToken cancelToken = CancelToken();
    unawaited(canceled.then((_) => cancelToken.cancel('canceled')));
    final Response<ResponseBody> response = await _dio.getUri<ResponseBody>(
      _profile.currentUserUri,
      options: Options(
        responseType: ResponseType.stream,
        headers: _authorizedHeaders(loginName, appPassword),
      ),
      cancelToken: cancelToken,
    );
    if (response.statusCode == HttpStatus.unauthorized ||
        response.statusCode == HttpStatus.forbidden) {
      cancelToken.cancel('refused');
      throw const NextcloudFailure(NextcloudFailureKind.loginRejected);
    }
    if (response.statusCode != HttpStatus.ok) {
      cancelToken.cancel('refused');
      throw const NextcloudFailure(NextcloudFailureKind.serviceUnavailable);
    }
    final Map<String, Object?> ocs = _objectMap(
      _objectMap(await _readCappedJson(response, cancelToken))['ocs'],
    );
    final Map<String, Object?> meta = _objectMap(ocs['meta']);
    if (meta['statuscode'] != 100 && meta['statuscode'] != 200) {
      throw const NextcloudFailure(NextcloudFailureKind.loginRejected);
    }
    return _boundedString(_objectMap(ocs['data'])['id'], max: 512);
  }

  @override
  Future<void> revoke(NextcloudCredential credential) async {
    _validateCredential(credential);
    final CancelToken cancelToken = CancelToken();
    try {
      final Response<ResponseBody> response = await _dio
          .deleteUri<ResponseBody>(
            _profile.revokeAppPasswordUri,
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.stream,
              headers: _authorizedHeaders(
                credential.loginName,
                credential.appPassword,
              ),
            ),
          );
      final int status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        cancelToken.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.serviceUnavailable);
      }
      await _discardBody(response, cancelToken);
    } on NextcloudFailure {
      rethrow;
    } on DioException catch (error) {
      throw _mapDio(error);
    }
  }

  /// The credential exactly as the poll issued it, before the DAV uid is known.
  NextcloudCredential _issuedCredential({
    required String loginName,
    required String appPassword,
  }) => NextcloudCredential(
    server: NextcloudProfile.server.toString(),
    loginName: loginName,
    // Revocation authenticates with loginName and appPassword only. Use a
    // safe placeholder until OCS returns the canonical DAV uid.
    userId: 'pending-login',
    appPassword: appPassword,
  );

  /// Revokes an app password that was issued after the login was canceled.
  /// It is never returned, stored or logged; a body without a usable
  /// credential issued nothing that could be revoked.
  Future<void> _revokeIssuedAfterCancel(
    Response<ResponseBody> response,
    CancelToken cancelToken,
  ) async {
    final NextcloudCredential issued;
    try {
      final Map<String, Object?> body = _objectMap(
        await _readCappedJson(response, cancelToken),
      );
      issued = _issuedCredential(
        loginName: _boundedString(body['loginName'], max: 512),
        appPassword: _boundedString(body['appPassword'], max: 4096),
      );
    } catch (_) {
      return;
    }
    await _revokeIgnoringFailure(issued);
  }

  Future<void> _revokeIgnoringFailure(NextcloudCredential credential) async {
    try {
      await revoke(credential);
    } catch (_) {
      // The caller must still surface the original login/validation failure.
    }
  }

  @override
  Future<List<NextcloudEntry>> listFolder(
    NextcloudCredential credential,
    String path,
  ) async {
    _validateCredential(credential);
    late final Uri uri;
    late final List<String> requestedSegments;
    try {
      requestedSegments = _profile.normalizedSegments(path);
      uri = _profile.davUri(userId: credential.userId, path: path);
    } on ArgumentError {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final CancelToken cancelToken = CancelToken();
    try {
      final Response<ResponseBody> response = await _dio
          .requestUri<ResponseBody>(
            uri,
            cancelToken: cancelToken,
            data: _propfindBody,
            options: Options(
              method: 'PROPFIND',
              responseType: ResponseType.stream,
              contentType: 'application/xml; charset=utf-8',
              headers: <String, Object?>{
                ..._authorizedHeaders(
                  credential.loginName,
                  credential.appPassword,
                ),
                'Depth': '1',
              },
            ),
          );
      if (response.statusCode == HttpStatus.unauthorized ||
          response.statusCode == HttpStatus.forbidden) {
        throw const NextcloudFailure(NextcloudFailureKind.permissionDenied);
      }
      if (response.statusCode != HttpStatus.multiStatus) {
        throw const NextcloudFailure(NextcloudFailureKind.serviceUnavailable);
      }
      final String mediaType =
          response.headers
              .value(Headers.contentTypeHeader)
              ?.split(';')
              .first
              .trim()
              .toLowerCase() ??
          '';
      if (mediaType != 'application/xml' && mediaType != 'text/xml') {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final String body = await _readCappedText(response, cancelToken);
      if (_unsafeXmlDeclaration.hasMatch(body)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      return _parseListing(
        body,
        credential: credential,
        requestedSegments: requestedSegments,
      );
    } on NextcloudFailure {
      // An answer turned away unread would otherwise keep arriving.
      cancelToken.cancel('refused');
      rethrow;
    } on DioException catch (error) {
      cancelToken.cancel('refused');
      throw _mapDio(error);
    } catch (_) {
      cancelToken.cancel('refused');
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
  }

  List<NextcloudEntry> _parseListing(
    String body, {
    required NextcloudCredential credential,
    required List<String> requestedSegments,
  }) {
    if (!isBoundedXml(body, maxDepth: 32, maxElements: 200000)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final XmlDocument document = XmlDocument.parse(body);
    final XmlElement root = document.rootElement;
    if (!_isDavElement(root, 'multistatus')) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final List<XmlElement> responses = root.childElements
        .where((XmlElement element) => _isDavElement(element, 'response'))
        .toList(growable: false);
    if (responses.isEmpty || responses.length > _maxListingEntries) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }

    final List<NextcloudEntry> result = <NextcloudEntry>[];
    for (final XmlElement response in responses) {
      final String href = _directChildText(response, 'href', required: true)!;
      if (!_validText(href, 4096)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final Uri uri = NextcloudProfile.server.resolve(href);
      if (!_profile.allows(uri) ||
          uri.query.isNotEmpty ||
          uri.fragment.isNotEmpty) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final List<String> allSegments = uri.pathSegments.toList();
      // Collections are normally returned with a trailing slash. Dart may
      // represent that slash as one final empty path segment; no other empty
      // segment is valid inside the DAV hierarchy.
      if (allSegments.isNotEmpty && allSegments.last.isEmpty) {
        allSegments.removeLast();
      }
      if (allSegments.any((String segment) => segment.isEmpty)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final List<String> root = <String>[
        'remote.php',
        'dav',
        'files',
        credential.userId,
      ];
      if (allSegments.length < root.length || !_startsWith(allSegments, root)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final List<String> relative = allSegments.sublist(root.length);
      try {
        _profile.normalizedPath(relative);
      } on ArgumentError {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final List<XmlElement> properties = _successfulProperties(response);
      if (_listEquals(relative, requestedSegments)) continue;
      if (relative.length != requestedSegments.length + 1 ||
          !_startsWith(relative, requestedSegments)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }

      final bool isDirectory = properties.any(
        (XmlElement propertySet) => propertySet.descendants
            .whereType<XmlElement>()
            .any((XmlElement element) => _isDavElement(element, 'collection')),
      );
      final String fallbackName = relative.last;
      final String displayName =
          _propertyText(properties, 'displayname')?.trim() ?? fallbackName;
      final String name = displayName.isEmpty ? fallbackName : displayName;
      if (!_validText(name, 1024)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final String? sizeRaw = _propertyText(properties, 'getcontentlength');
      final int? size = sizeRaw == null ? null : int.tryParse(sizeRaw.trim());
      if (sizeRaw != null && (size == null || size < 0)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      final String? modifiedRaw = _propertyText(properties, 'getlastmodified');
      final String? mediaTypeRaw = _propertyText(
        properties,
        'getcontenttype',
      )?.trim();
      if (mediaTypeRaw != null && !_validText(mediaTypeRaw, 512)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      result.add(
        NextcloudEntry(
          path: _profile.normalizedPath(relative),
          name: name,
          isDirectory: isDirectory,
          sizeBytes: isDirectory ? null : size,
          mediaType: isDirectory ? null : mediaTypeRaw,
          modifiedAt: _parseHttpDate(modifiedRaw),
          etag: strongEtag(_propertyText(properties, 'getetag')?.trim()),
        ),
      );
    }
    result.sort((NextcloudEntry a, NextcloudEntry b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return List<NextcloudEntry>.unmodifiable(result);
  }

  @override
  Future<AppDocument> downloadFile(
    NextcloudCredential credential,
    NextcloudEntry entry, {
    NextcloudDownloadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    _validateCredential(credential);
    if (entry.isDirectory ||
        (entry.sizeBytes != null &&
            entry.sizeBytes! > kMaxInMemoryPreviewBytes)) {
      throw const NextcloudFailure(NextcloudFailureKind.fileTooLarge);
    }
    late final Uri uri;
    try {
      uri = _profile.davUri(userId: credential.userId, path: entry.path);
    } on ArgumentError {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final CancelToken cancelToken = CancelToken();
    var wasCanceled = false;
    if (canceled != null) {
      unawaited(
        canceled.then((_) {
          wasCanceled = true;
          cancelToken.cancel('canceled');
        }),
      );
    }
    try {
      final Response<ResponseBody> response = await _dio
          .requestUri<ResponseBody>(
            uri,
            options: Options(
              method: 'GET',
              responseType: ResponseType.stream,
              headers: _authorizedHeaders(
                credential.loginName,
                credential.appPassword,
              ),
            ),
            cancelToken: cancelToken,
          );
      if (response.statusCode == HttpStatus.unauthorized ||
          response.statusCode == HttpStatus.forbidden) {
        throw const NextcloudFailure(NextcloudFailureKind.permissionDenied);
      }
      if (response.statusCode != HttpStatus.ok || response.data == null) {
        throw const NextcloudFailure(NextcloudFailureKind.downloadFailed);
      }
      final String? declaredLengthRaw = response.headers.value(
        Headers.contentLengthHeader,
      );
      final int? declaredLength = declaredLengthRaw == null
          ? null
          : int.tryParse(declaredLengthRaw.trim());
      if (declaredLengthRaw != null &&
          (declaredLength == null || declaredLength < 0)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      if (declaredLength != null && declaredLength > kMaxInMemoryPreviewBytes) {
        throw const NextcloudFailure(NextcloudFailureKind.fileTooLarge);
      }
      final int? progressTotal = declaredLength ?? entry.sizeBytes;
      final BytesBuilder bytes = BytesBuilder(copy: false);
      var received = 0;
      onProgress?.call(received, progressTotal);
      await for (final Uint8List chunk in response.data!.stream) {
        if (wasCanceled) {
          throw const NextcloudFailure(NextcloudFailureKind.canceled);
        }
        received += chunk.length;
        if (received > kMaxInMemoryPreviewBytes) {
          throw const NextcloudFailure(NextcloudFailureKind.fileTooLarge);
        }
        bytes.add(chunk);
        onProgress?.call(received, progressTotal);
      }
      final String filename = safeDocumentFilename(entry.name);
      return AppDocument(
        filename: filename,
        mediaType: mediaTypeFor(
          filename,
          declared:
              response.headers.value(Headers.contentTypeHeader) ??
              entry.mediaType,
        ),
        bytes: bytes.takeBytes(),
        sizeBytes: received,
      );
    } on NextcloudFailure {
      // A refused download would otherwise keep arriving in the background.
      cancelToken.cancel('refused');
      rethrow;
    } on DioException catch (error) {
      cancelToken.cancel('refused');
      if (wasCanceled || CancelToken.isCancel(error)) {
        throw const NextcloudFailure(NextcloudFailureKind.canceled);
      }
      throw _mapDio(error, download: true);
    } catch (_) {
      cancelToken.cancel('refused');
      throw const NextcloudFailure(NextcloudFailureKind.downloadFailed);
    }
  }

  @override
  Future<void> uploadFile(
    NextcloudCredential credential, {
    required String directoryPath,
    required NextcloudUploadFile file,
    NextcloudUploadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    await _putFile(
      credential,
      directoryPath: directoryPath,
      file: file,
      onProgress: onProgress,
      canceled: canceled,
    );
  }

  Future<Headers> _putFile(
    NextcloudCredential credential, {
    required String directoryPath,
    required NextcloudUploadFile file,
    NextcloudUploadProgress? onProgress,
    Future<void>? canceled,
  }) async {
    _validateCredential(credential);
    if (file.length < 0 ||
        !_validText(file.filename, 1024) ||
        !_validText(file.mediaType, 512)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidFileName);
    }
    late final Uri uri;
    try {
      final List<String> directory = _profile.normalizedSegments(directoryPath);
      final List<String> filename = _profile.normalizedSegments(
        '/${file.filename}',
      );
      if (filename.length != 1) throw const FormatException();
      uri = _profile.davUri(
        userId: credential.userId,
        path: _profile.normalizedPath(<String>[...directory, ...filename]),
      );
    } catch (_) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidFileName);
    }
    final CancelToken cancelToken = CancelToken();
    var wasCanceled = false;
    if (canceled != null) {
      unawaited(
        canceled.then((_) {
          wasCanceled = true;
          cancelToken.cancel('canceled');
        }),
      );
    }
    try {
      final Response<ResponseBody> response = await _dio
          .requestUri<ResponseBody>(
            uri,
            data: file.openRead(),
            options: Options(
              method: 'PUT',
              responseType: ResponseType.stream,
              contentType: file.mediaType,
              sendTimeout: const Duration(minutes: 10),
              followRedirects: false,
              headers: <String, Object?>{
                ..._authorizedHeaders(
                  credential.loginName,
                  credential.appPassword,
                ),
                Headers.contentLengthHeader: file.length,
                'If-None-Match': '*',
              },
            ),
            cancelToken: cancelToken,
            onSendProgress: (int sent, int total) {
              if (!wasCanceled) onProgress?.call(sent, file.length);
            },
          );
      if (response.statusCode == HttpStatus.unauthorized ||
          response.statusCode == HttpStatus.forbidden) {
        cancelToken.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.permissionDenied);
      }
      if (response.statusCode == HttpStatus.preconditionFailed) {
        cancelToken.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.alreadyExists);
      }
      if (!_successfulMutationStatus(response.statusCode)) {
        cancelToken.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.uploadFailed);
      }
      await _discardBody(response, cancelToken);
      return response.headers;
    } on NextcloudFailure {
      rethrow;
    } on DioException catch (error) {
      if (wasCanceled || CancelToken.isCancel(error)) {
        throw const NextcloudFailure(NextcloudFailureKind.canceled);
      }
      throw _mapDio(error, mutation: NextcloudFailureKind.uploadFailed);
    } catch (_) {
      throw const NextcloudFailure(NextcloudFailureKind.uploadFailed);
    }
  }

  @override
  Future<void> deleteEntry(
    NextcloudCredential credential,
    NextcloudEntry entry,
  ) async {
    _validateCredential(credential);
    late final Uri uri;
    try {
      if (_profile.normalizedSegments(entry.path).isEmpty) {
        throw const FormatException();
      }
      uri = _profile.davUri(userId: credential.userId, path: entry.path);
    } catch (_) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final String? listed = entry.etag;
    try {
      // WebDAV compares If-Match only for files. A folder's ETag changes with
      // everything in it, so it is compared right before the delete instead.
      if (entry.isDirectory &&
          listed != null &&
          await _currentFolderEtag(credential, uri) != listed) {
        throw const NextcloudFailure(NextcloudFailureKind.changedOnServer);
      }
      final CancelToken deleteCancel = CancelToken();
      final Response<ResponseBody> response = await _dio
          .deleteUri<ResponseBody>(
            uri,
            cancelToken: deleteCancel,
            options: Options(
              responseType: ResponseType.stream,
              followRedirects: false,
              headers: <String, Object?>{
                ..._authorizedHeaders(
                  credential.loginName,
                  credential.appPassword,
                ),
                if (!entry.isDirectory) HttpHeaders.ifMatchHeader: ?listed,
              },
            ),
          );
      if (response.statusCode == HttpStatus.unauthorized ||
          response.statusCode == HttpStatus.forbidden) {
        deleteCancel.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.permissionDenied);
      }
      if (response.statusCode == HttpStatus.preconditionFailed) {
        deleteCancel.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.changedOnServer);
      }
      if (!_successfulMutationStatus(response.statusCode)) {
        deleteCancel.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.deleteFailed);
      }
      await _discardBody(response, deleteCancel);
    } on NextcloudFailure {
      rethrow;
    } on DioException catch (error) {
      throw _mapDio(error, mutation: NextcloudFailureKind.deleteFailed);
    } catch (_) {
      throw const NextcloudFailure(NextcloudFailureKind.deleteFailed);
    }
  }

  /// The folder's ETag as the server reports it now; null once it is gone.
  Future<String?> _currentFolderEtag(
    NextcloudCredential credential,
    Uri uri,
  ) async {
    final CancelToken cancelToken = CancelToken();
    final Response<ResponseBody> response = await _dio.requestUri<ResponseBody>(
      uri,
      cancelToken: cancelToken,
      data: _etagPropfindBody,
      options: Options(
        method: 'PROPFIND',
        responseType: ResponseType.stream,
        followRedirects: false,
        contentType: 'application/xml; charset=utf-8',
        headers: <String, Object?>{
          ..._authorizedHeaders(credential.loginName, credential.appPassword),
          'Depth': '0',
        },
      ),
    );
    final int? status = response.statusCode;
    final String? mediaType = _responseMediaType(response.headers);
    if (status != HttpStatus.multiStatus ||
        (mediaType != 'application/xml' && mediaType != 'text/xml')) {
      // An answer turned away unread would otherwise keep arriving.
      cancelToken.cancel('refused');
      if (status == HttpStatus.unauthorized || status == HttpStatus.forbidden) {
        throw const NextcloudFailure(NextcloudFailureKind.permissionDenied);
      }
      if (status == HttpStatus.notFound) return null;
      throw const NextcloudFailure(NextcloudFailureKind.deleteFailed);
    }
    final String body = await _readCappedText(response, cancelToken);
    if (_unsafeXmlDeclaration.hasMatch(body) ||
        !isBoundedXml(body, maxDepth: 32, maxElements: 10000)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final XmlElement root = XmlDocument.parse(body).rootElement;
    final List<XmlElement> responses = root.childElements
        .where((XmlElement element) => _isDavElement(element, 'response'))
        .toList(growable: false);
    if (!_isDavElement(root, 'multistatus') || responses.length != 1) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    return strongEtag(
      _propertyText(_successfulProperties(responses.single), 'getetag')?.trim(),
    );
  }

  /// Reads a text answer of at most [maxBytes]. A longer one is
  /// refused while it is still arriving, not after it was held in full:
  /// Dio keeps reading a body it handed out until its request is canceled,
  /// so [cancelToken] is what stops the transfer.
  Future<String> _readCappedText(
    Response<ResponseBody> response,
    CancelToken cancelToken, {
    int maxBytes = _maxListingBytes,
  }) async {
    const NextcloudFailure tooLarge = NextcloudFailure(
      NextcloudFailureKind.invalidResponse,
    );
    final String? declaredRaw = response.headers.value(
      Headers.contentLengthHeader,
    );
    final int? declared = declaredRaw == null
        ? null
        : int.tryParse(declaredRaw.trim());
    final ResponseBody? body = response.data;
    if (body == null) return '';
    final BytesBuilder bytes = BytesBuilder(copy: false);
    try {
      if (declared != null && declared > maxBytes) throw tooLarge;
      await for (final Uint8List chunk in body.stream) {
        if (bytes.length + chunk.length > maxBytes) throw tooLarge;
        bytes.add(chunk);
      }
    } catch (_) {
      cancelToken.cancel('refused');
      rethrow;
    }
    return utf8.decode(bytes.takeBytes());
  }

  Future<Object?> _readCappedJson(
    Response<ResponseBody> response,
    CancelToken cancelToken,
  ) async {
    try {
      final String text = await _readCappedText(
        response,
        cancelToken,
        maxBytes: _maxJsonBytes,
      );
      return jsonDecode(text);
    } on FormatException {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
  }

  /// Lets a short unread body finish so the connection stays reusable, and
  /// cancels the transfer if a server sends an unexpectedly large body.
  Future<void> _discardBody(
    Response<ResponseBody> response,
    CancelToken cancelToken,
  ) async {
    final ResponseBody? body = response.data;
    if (body == null) return;
    final int? declared = int.tryParse(
      response.headers.value(Headers.contentLengthHeader)?.trim() ?? '',
    );
    if (declared != null && declared > _maxDiscardedBytes) {
      if (!cancelToken.isCancelled) cancelToken.cancel('refused');
      return;
    }
    var seen = 0;
    try {
      await for (final Uint8List chunk in body.stream) {
        seen += chunk.length;
        if (seen > _maxDiscardedBytes) {
          if (!cancelToken.isCancelled) cancelToken.cancel('refused');
          return;
        }
      }
    } catch (_) {
      if (!cancelToken.isCancelled) cancelToken.cancel('refused');
    }
  }

  @override
  Future<String?> uploadContactImage(
    NextcloudCredential account,
    String filename,
    Uint8List bytes,
  ) async {
    _validateCredential(account);
    _contactImagePath(filename);
    if (!isBoundedContactPng(bytes)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    for (final directory in const [contactImageParent, contactImageDirectory]) {
      final folder = await _contactDavRequest(
        account,
        'MKCOL',
        directory,
        failure: NextcloudFailureKind.uploadFailed,
      );
      if (folder.statusCode != HttpStatus.created &&
          folder.statusCode != HttpStatus.methodNotAllowed) {
        throw const NextcloudFailure(NextcloudFailureKind.uploadFailed);
      }
      await _ensureOwnContactFolder(account, directory);
    }
    final headers = await _putFile(
      account,
      directoryPath: contactImageDirectory,
      file: NextcloudUploadFile(
        filename: filename,
        mediaType: 'image/png',
        length: bytes.length,
        openRead: () => Stream.value(bytes),
      ),
    );
    return contactImageEtag(headers.value(HttpHeaders.etagHeader));
  }

  @override
  Future<NextcloudContactShare> shareContactImage(
    NextcloudCredential account,
    String filename,
    ContactImageExpiry expiry,
  ) async {
    _validateCredential(account);
    final path = _contactImagePath(filename);
    final CancelToken cancelToken = CancelToken();
    final Response<ResponseBody> response;
    final Object? decoded;
    try {
      response = await _dio.postUri<ResponseBody>(
        _profile.sharesUri,
        cancelToken: cancelToken,
        data: <String, String>{
          'path': path,
          'shareType': '3',
          'permissions': '1',
          'expireDate': expiry.value,
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.stream,
          followRedirects: false,
          headers: _authorizedHeaders(account.loginName, account.appPassword),
        ),
      );
      if (!_successfulMutationStatus(response.statusCode)) {
        cancelToken.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.shareFailed);
      }
      decoded = await _readCappedJson(response, cancelToken);
    } on DioException catch (error) {
      throw _mapDio(error, mutation: NextcloudFailureKind.shareFailed);
    }
    final ocs = _successfulShareBody(decoded);
    final data = _objectMap(ocs['data']);
    final url = data['url'];
    final link = url is String ? publicContactImageUri(url) : null;
    final id = data['id'];
    final confirmedExpiry = expiry.confirmedBy(data['expiration']);
    final shareId = id is int ? id : (id is String ? int.tryParse(id) : null);
    // Nextcloud may add the federation bit to the requested read bit.
    // These are the only two masks without file mutation rights that we accept.
    final permissions = data['permissions'];
    if (link == null ||
        shareId == null ||
        shareId <= 0 ||
        data['share_type'] != 3 ||
        (permissions != 1 && permissions != 17) ||
        data['path'] != path ||
        data['uid_file_owner'] != account.userId ||
        data['item_type'] != 'file' ||
        confirmedExpiry == null) {
      // A link the server did create must not outlive the refusal: nothing
      // records it, so nothing would revoke it before it expires.
      if (shareId != null && shareId > 0) {
        try {
          await revokeContactImageShare(account, shareId);
        } catch (_) {
          // Reported as the refusal below; the link expires on its own.
        }
      }
      throw const NextcloudFailure(NextcloudFailureKind.shareFailed);
    }
    return NextcloudContactShare(
      link: link,
      expiry: confirmedExpiry,
      shareId: shareId,
    );
  }

  @override
  Future<void> revokeContactImageShare(
    NextcloudCredential account,
    int shareId,
  ) async {
    _validateCredential(account);
    if (shareId <= 0) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final shares = _profile.sharesUri;
    final CancelToken cancelToken = CancelToken();
    try {
      final response = await _dio.deleteUri<ResponseBody>(
        shares.replace(path: '${shares.path}/$shareId'),
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          headers: _authorizedHeaders(account.loginName, account.appPassword),
        ),
      );
      if (response.statusCode == HttpStatus.notFound) {
        await _discardBody(response, cancelToken);
        return;
      }
      if (!_successfulMutationStatus(response.statusCode)) {
        cancelToken.cancel('refused');
        throw const NextcloudFailure(NextcloudFailureKind.shareFailed);
      }
      _successfulShareBody(await _readCappedJson(response, cancelToken));
    } on DioException catch (error) {
      throw _mapDio(error, mutation: NextcloudFailureKind.deleteFailed);
    }
  }

  @override
  Future<void> deleteContactImage(
    NextcloudCredential account,
    String filename, {
    String? expectedEtag,
  }) async {
    final path = _contactImagePath(filename);
    const failure = NextcloudFailureKind.deleteFailed;
    final head = await _contactDavRequest(
      account,
      'HEAD',
      path,
      failure: failure,
    );
    if (head.statusCode == HttpStatus.notFound) return;
    if (head.statusCode != HttpStatus.ok) throw const NextcloudFailure(failure);

    // A name alone cannot authorize a recursive DELETE on a replacement
    // folder. Verify the type and condition the request on the current ETag.
    final mediaType = _responseMediaType(head.headers);
    if (mediaType == 'httpd/unix-directory') return;
    final etag = contactImageEtag(head.headers.value(HttpHeaders.etagHeader));
    if (etag == null) throw const NextcloudFailure(failure);
    if (expectedEtag != null && etag != expectedEtag) return;
    if (mediaType != 'image/png') throw const NextcloudFailure(failure);

    final response = await _contactDavRequest(
      account,
      'DELETE',
      path,
      failure: failure,
      ifMatch: etag,
    );
    if (response.statusCode != HttpStatus.notFound &&
        !_successfulMutationStatus(response.statusCode)) {
      throw const NextcloudFailure(failure);
    }
  }

  /// The contact-card folders must be the account's own (AGENTS.md: "eigener
  /// Unterordner"). A folder another account shared under the same name is
  /// mounted in the root as well, and MKCOL then answers 405 exactly as for
  /// an own one: the picture would be written into that account's storage,
  /// beyond the reach of the cleanup. Checked before anything goes into it.
  Future<void> _ensureOwnContactFolder(
    NextcloudCredential account,
    String directory,
  ) async {
    const NextcloudFailure refused = NextcloudFailure(
      NextcloudFailureKind.uploadFailed,
    );
    final CancelToken cancelToken = CancelToken();
    final Response<ResponseBody> response;
    try {
      response = await _dio.requestUri<ResponseBody>(
        _profile.davUri(userId: account.userId, path: directory),
        cancelToken: cancelToken,
        data: _ownershipPropfindBody,
        options: Options(
          method: 'PROPFIND',
          responseType: ResponseType.stream,
          followRedirects: false,
          contentType: 'application/xml; charset=utf-8',
          headers: <String, Object?>{
            ..._authorizedHeaders(account.loginName, account.appPassword),
            'Depth': '0',
          },
        ),
      );
    } on DioException catch (error) {
      throw _mapDio(error, mutation: NextcloudFailureKind.uploadFailed);
    }
    final String? mediaType = _responseMediaType(response.headers);
    if (response.statusCode != HttpStatus.multiStatus ||
        (mediaType != 'application/xml' && mediaType != 'text/xml')) {
      // An answer turned away unread would otherwise keep arriving.
      cancelToken.cancel('refused');
      throw refused;
    }
    final String body;
    try {
      body = await _readCappedText(response, cancelToken);
    } on DioException catch (error) {
      throw _mapDio(error, mutation: NextcloudFailureKind.uploadFailed);
    } catch (_) {
      throw refused;
    }
    if (_unsafeXmlDeclaration.hasMatch(body) ||
        !isBoundedXml(body, maxDepth: 32, maxElements: 10000)) {
      throw refused;
    }
    final XmlElement root;
    try {
      root = XmlDocument.parse(body).rootElement;
    } on XmlException {
      throw refused;
    }
    final List<XmlElement> responses = root.childElements
        .where((XmlElement element) => _isDavElement(element, 'response'))
        .toList(growable: false);
    if (!_isDavElement(root, 'multistatus') || responses.length != 1) {
      throw refused;
    }
    String? owner;
    String? permissions;
    for (final XmlElement propertySet in _successfulProperties(
      responses.single,
    )) {
      for (final XmlElement property in propertySet.childElements) {
        if (property.name.namespaceUri != _ownCloudNamespace) continue;
        if (property.name.local == 'owner-id') owner = property.innerText;
        if (property.name.local == 'permissions') {
          permissions = property.innerText;
        }
      }
    }
    // `S`: shared with this account; `M`: a mount such as external storage.
    if (owner?.trim() != account.userId ||
        permissions == null ||
        permissions.contains('S') ||
        permissions.contains('M')) {
      throw refused;
    }
  }

  String _contactImagePath(String filename) {
    if (!isContactImageName(filename)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidFileName);
    }
    return '$contactImageDirectory/$filename';
  }

  Future<Response<ResponseBody>> _contactDavRequest(
    NextcloudCredential account,
    String method,
    String path, {
    required NextcloudFailureKind failure,
    String? ifMatch,
  }) async {
    _validateCredential(account);
    final CancelToken cancelToken = CancelToken();
    try {
      final Response<ResponseBody> response = await _dio
          .requestUri<ResponseBody>(
            _profile.davUri(userId: account.userId, path: path),
            cancelToken: cancelToken,
            options: Options(
              method: method,
              responseType: ResponseType.stream,
              followRedirects: false,
              headers: {
                ..._authorizedHeaders(account.loginName, account.appPassword),
                HttpHeaders.ifMatchHeader: ?ifMatch,
              },
            ),
          );
      await _discardBody(response, cancelToken);
      return response;
    } on DioException catch (error) {
      throw _mapDio(error, mutation: failure);
    }
  }

  String? _responseMediaType(Headers headers) => headers
      .value(Headers.contentTypeHeader)
      ?.split(';')
      .first
      .trim()
      .toLowerCase();

  Map<String, Object?> _successfulShareBody(Object? body) {
    final ocs = _objectMap(_objectMap(body)['ocs']);
    final code = _objectMap(ocs['meta'])['statuscode'];
    if (code != 100 && code != 200 && code != 201) {
      throw const NextcloudFailure(NextcloudFailureKind.shareFailed);
    }
    return ocs;
  }

  @override
  Future<Uint8List> downloadContactImage(Uri link) async {
    final share = publicContactImageUri(link.toString());
    if (share == null) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final token = share.pathSegments.last;
    final download = share.replace(path: '${share.path}/download');
    final davDownload = NextcloudProfile.server.resolve(
      '/public.php/dav/files/$token',
    );
    final cancel = CancelToken();
    try {
      var response = await _publicImageRequest(download, cancel);
      // Nextcloud 34 redirects a single-file download to its public DAV
      // endpoint. Only follow that one exact same-origin target for this token.
      if (response.statusCode == HttpStatus.found) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location != davDownload.toString() &&
            location != davDownload.path) {
          throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
        }
        final body = response.data;
        if (body != null) await body.stream.listen(null).cancel();
        response = await _publicImageRequest(davDownload, cancel);
      }

      final body = response.data;
      if (body == null ||
          response.statusCode != HttpStatus.ok ||
          _responseMediaType(response.headers) != 'image/png') {
        throw const NextcloudFailure(NextcloudFailureKind.downloadFailed);
      }
      final rawLength = response.headers.value(Headers.contentLengthHeader);
      final length = rawLength == null ? null : int.tryParse(rawLength);
      if (rawLength != null &&
          (length == null || length < 0 || length > maxContactImageBytes)) {
        throw const NextcloudFailure(NextcloudFailureKind.fileTooLarge);
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in body.stream) {
        if (bytes.length + chunk.length > maxContactImageBytes) {
          throw const NextcloudFailure(NextcloudFailureKind.fileTooLarge);
        }
        bytes.add(chunk);
      }
      final result = bytes.takeBytes();
      if ((length != null && length != result.length) ||
          !isBoundedContactPng(result)) {
        throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
      }
      return result;
    } on NextcloudFailure {
      cancel.cancel();
      rethrow;
    } on DioException catch (error) {
      cancel.cancel();
      throw _mapDio(error, download: true);
    } catch (_) {
      cancel.cancel();
      throw const NextcloudFailure(NextcloudFailureKind.downloadFailed);
    }
  }

  Future<Response<ResponseBody>> _publicImageRequest(
    Uri uri,
    CancelToken cancel,
  ) => _dio.getUri<ResponseBody>(
    uri,
    cancelToken: cancel,
    options: Options(
      followRedirects: false,
      responseType: ResponseType.stream,
      headers: const {'Accept': 'image/png'},
    ),
  );

  Map<String, String> _authorizedHeaders(String username, String password) =>
      <String, String>{
        'authorization':
            'Basic ${base64Encode(utf8.encode('$username:$password'))}',
        'OCS-APIRequest': 'true',
      };

  void _validateCredential(NextcloudCredential credential) {
    final Uri? server = Uri.tryParse(credential.server);
    if (server == null ||
        !_profile.allows(server) ||
        (server.path.isNotEmpty && server.path != '/') ||
        server.query.isNotEmpty ||
        server.fragment.isNotEmpty ||
        !_validText(credential.loginName, 512) ||
        !_validText(credential.userId, 512) ||
        !_validText(credential.appPassword, 4096)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    try {
      _profile.davUri(userId: credential.userId, path: '/');
    } on ArgumentError {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
  }

  /// A connection that could not be opened, so the server never saw the poll
  /// and cannot have spent its one app-password answer on it. A rejected TLS
  /// handshake is a host problem, not a blocked network, and stays fatal.
  bool _pollNeverReachedServer(DioException error) =>
      error.type == DioExceptionType.connectionTimeout ||
      _mapDio(error).kind == NextcloudFailureKind.networkUnavailable;

  Future<bool> _delayOrCancel(Future<void> canceled) =>
      Future.any(<Future<bool>>[
        Future<void>.delayed(pollInterval).then((_) => false),
        canceled.then((_) => true),
      ]);

  NextcloudFailure _mapDio(
    DioException error, {
    bool download = false,
    NextcloudFailureKind? mutation,
  }) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return const NextcloudFailure(NextcloudFailureKind.timeout);
    }
    if (error.type == DioExceptionType.badCertificate ||
        error.error is HandshakeException ||
        error.error is CertificateException) {
      return const NextcloudFailure(NextcloudFailureKind.tlsOrHostRejected);
    }
    if (error.type == DioExceptionType.connectionError) {
      return const NextcloudFailure(NextcloudFailureKind.networkUnavailable);
    }
    return NextcloudFailure(
      mutation ??
          (download
              ? NextcloudFailureKind.downloadFailed
              : NextcloudFailureKind.serviceUnavailable),
    );
  }
}

bool _successfulMutationStatus(int? status) =>
    status == HttpStatus.ok ||
    status == HttpStatus.created ||
    status == HttpStatus.noContent;

Map<String, Object?> _objectMap(Object? value) {
  if (value is! Map) {
    throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
  }
  final Map<String, Object?> result = <String, Object?>{};
  for (final MapEntry<Object?, Object?> entry in value.entries) {
    if (entry.key is! String) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    result[entry.key! as String] = entry.value;
  }
  return result;
}

String _boundedString(Object? value, {required int max}) {
  if (value is! String || !_validText(value, max)) {
    throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
  }
  return value;
}

Uri _strictUri(String value) {
  final Uri? uri = Uri.tryParse(value);
  if (uri == null || !uri.isAbsolute) {
    throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
  }
  return uri;
}

bool _validText(String value, int maxLength) =>
    value.isNotEmpty &&
    value.length <= maxLength &&
    !_controlCharacters.hasMatch(value);

String? _directChildText(
  XmlElement parent,
  String localName, {
  bool required = false,
}) {
  final Iterable<XmlElement> matches = parent.childElements.where(
    (XmlElement element) => _isDavElement(element, localName),
  );
  if (matches.isEmpty) {
    if (required) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    return null;
  }
  if (matches.length != 1) {
    throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
  }
  return matches.first.innerText;
}

List<XmlElement> _successfulProperties(XmlElement response) {
  final List<XmlElement> properties = <XmlElement>[];
  for (final XmlElement propstat in response.childElements.where(
    (XmlElement element) => _isDavElement(element, 'propstat'),
  )) {
    final String? status = _directChildText(propstat, 'status');
    if (status == null || !_successfulPropstat.hasMatch(status.trim())) {
      continue;
    }
    final Iterable<XmlElement> matches = propstat.childElements.where(
      (XmlElement element) => _isDavElement(element, 'prop'),
    );
    if (matches.isEmpty) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    properties.add(matches.first);
  }
  if (properties.isEmpty) {
    throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
  }
  return properties;
}

bool _isDavElement(XmlElement element, String localName) =>
    element.name.local == localName &&
    element.name.namespaceUri == _davNamespace;

String? _propertyText(List<XmlElement> properties, String localName) {
  for (final XmlElement propertySet in properties) {
    final String? value = _directChildText(propertySet, localName);
    if (value != null) return value;
  }
  return null;
}

DateTime? _parseHttpDate(String? value) {
  if (value == null) return null;
  final String normalized = value.trim();
  if (normalized.isEmpty) {
    throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
  }
  try {
    return HttpDate.parse(normalized).toUtc();
  } catch (_) {
    final DateTime? parsed = DateTime.tryParse(normalized);
    if (parsed == null) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    return parsed.toUtc();
  }
}

bool _startsWith(List<String> value, List<String> prefix) {
  if (value.length < prefix.length) return false;
  for (var index = 0; index < prefix.length; index++) {
    if (value[index] != prefix[index]) return false;
  }
  return true;
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

const int _maxListingBytes = 4 * 1024 * 1024;
const int _maxJsonBytes = 1024 * 1024;
const int _maxDiscardedBytes = 64 * 1024;
const int _maxListingEntries = 10000;
const String _davNamespace = 'DAV:';
const String _ownCloudNamespace = 'http://owncloud.org/ns';

const String _ownershipPropfindBody = '''<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">
  <d:prop>
    <oc:owner-id/>
    <oc:permissions/>
  </d:prop>
</d:propfind>''';
final RegExp _controlCharacters = RegExp(r'[\x00-\x1f\x7f]');
final RegExp _unsafeXmlDeclaration = RegExp(
  r'<!\s*(?:DOCTYPE|ENTITY)\b',
  caseSensitive: false,
);
final RegExp _successfulPropstat = RegExp(
  r'^HTTP/\d(?:\.\d)?\s+200(?:\s|$)',
  caseSensitive: false,
);

const String _propfindBody = '''<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:">
  <d:prop>
    <d:displayname/>
    <d:resourcetype/>
    <d:getcontentlength/>
    <d:getcontenttype/>
    <d:getlastmodified/>
    <d:getetag/>
  </d:prop>
</d:propfind>''';

const String _etagPropfindBody = '''<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:">
  <d:prop>
    <d:getetag/>
  </d:prop>
</d:propfind>''';
