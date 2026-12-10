// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io' show TlsException;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import '../../../core/network/bounded_response.dart';

/// One fetched page: its final URL and HTML body.
class HisInOnePage {
  const HisInOnePage(this.url, this.html);
  final String url;
  final String html;
}

/// What [HisInOneSession.postFormStoppingAt] reached: either a final [page],
/// or the [redirect] target it deliberately did not follow.
class HisInOneFormOutcome {
  const HisInOneFormOutcome.page(HisInOnePage this.page) : redirect = null;
  const HisInOneFormOutcome.redirect(Uri this.redirect) : page = null;
  final HisInOnePage? page;
  final Uri? redirect;
}

enum HisInOneSessionFailureKind {
  /// A request or redirect target was not the pinned HTTPS host.
  hostRejected,

  /// A non-redirect, non-2xx response, or a 5xx.
  unavailable,

  /// The portal positively told [login] this login did not work — the
  /// response matched [HisInOneSession.login]'s own `failureSignal`, or the
  /// landing page failed the positive `isAuthenticated` check. Distinct from
  /// [structureChanged]: this is a recognized "no" from the portal, which a
  /// caller maps onto its own "wrong credentials"-flavoured failure.
  loginRejected,

  /// A required signal (a `Location` header, a form) was missing or matched
  /// neither the expected success nor failure shape — the portal answered
  /// something this flow does not recognize at all.
  structureChanged,
  timeout,
  networkUnavailable,
  unknown,
}

class HisInOneSessionFailure implements Exception {
  const HisInOneSessionFailure(this.kind);
  final HisInOneSessionFailureKind kind;

  @override
  String toString() => 'HisInOneSessionFailure(${kind.name})';
}

/// One short-lived HISinOne session: login, zero or more page fetches/form
/// posts, then [close]. Portal-agnostic — a caller supplies the pinned origin
/// and the exact login/positive-authentication contract; this class owns only
/// the HTTP mechanics every HISinOne flow repeats:
///
///  - Every request and redirect target is validated against [allows] BEFORE
///    its response is inspected for a success/failure signal, so a malicious
///    redirect always surfaces as [HisInOneSessionFailureKind.hostRejected],
///    never reclassified as an ordinary portal failure.
///  - Certificate validation is never disabled; no [Dio] `LogInterceptor` —
///    credentials, cookies, tokens and HTML are never logged.
///  - The cookie jar is in-memory and lives only as long as this session.
class HisInOneSession {
  HisInOneSession({
    required this.baseUrl,
    required this.allows,
    HttpClientAdapter? adapter,
  }) {
    _jar = CookieJar();
    _dio = Dio(
      BaseOptions(
        connectTimeout: _timeout,
        receiveTimeout: _timeout,
        sendTimeout: _timeout,
        responseType: ResponseType.stream,
        followRedirects: false, // redirects are validated by hand
        validateStatus: (_) => true, // status handled explicitly below
        headers: const <String, String>{'User-Agent': 'CampiAnhalt/grades'},
      ),
    );
    _dio.interceptors.add(CookieManager(_jar));
    // Default IO adapter when none is injected — NO onBadCertificate override.
    _dio.httpClientAdapter = adapter ?? IOHttpClientAdapter();
  }

  /// The portal origin every request and redirect is validated against, e.g.
  /// `https://sscportal.ssc.hs-anhalt.de`.
  final String baseUrl;
  final bool Function(Uri uri) allows;

  late final CookieJar _jar;
  late final Dio _dio;

  static const Duration _timeout = Duration(seconds: 20);
  static const int _maxHops = 10;
  static const int _maxHtmlBytes = 4 * 1024 * 1024;

  /// Logs in with a form-urlencoded `asdf`/`fdsa` POST, then validates the
  /// resulting page positively via [isAuthenticated] — never by checking for
  /// the ABSENCE of a login form, since HISinOne renders a hidden
  /// `sessionTimeoutLoginForm` on every page regardless of session state.
  ///
  /// [successSignal]/[failureSignal] are substrings of the login response's
  /// `Location` header that identify a successful versus a rejected login,
  /// e.g. `category=menu.browse` / `hisinoneStartPage.faces`. A `Location`
  /// matching neither is [HisInOneSessionFailureKind.structureChanged]: this
  /// flow does not know what the portal just told it, so it never guesses.
  Future<HisInOnePage> login({
    required String loginUrl,
    required String username,
    required String password,
    required String successSignal,
    required String failureSignal,
    required Future<bool> Function(String html) isAuthenticated,
  }) async {
    final CancelToken loginCancel = CancelToken();
    final Response<ResponseBody> loginResponse = await _dio
        .postUri<ResponseBody>(
          _validated(loginUrl),
          data: <String, String>{'asdf': username, 'fdsa': password},
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            responseType: ResponseType.stream,
          ),
          cancelToken: loginCancel,
        );
    // Login only inspects status + Location header; stop any unread body.
    loginCancel.cancel('headers-read');
    final int loginStatus = loginResponse.statusCode ?? 0;
    if (loginStatus < 300 || loginStatus >= 400) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.unavailable,
      );
    }
    final String location = loginResponse.headers.value('location') ?? '';
    if (location.isEmpty) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.structureChanged,
      );
    }
    // Validate the redirect target BEFORE inspecting it for the
    // success/fail signal: a malicious redirect to another host or to HTTP
    // must always surface as hostRejected, never be reclassified as an
    // ordinary login failure just because it lacks the expected marker.
    final Uri target = _validated(
      location,
      relativeTo: loginResponse.requestOptions.uri,
    );
    if (location.contains(failureSignal)) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.loginRejected,
      );
    }
    if (!location.contains(successSignal)) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.structureChanged,
      );
    }
    final HisInOnePage landing = await _follow(
      (CancelToken token) => _dio.getUri<ResponseBody>(
        target,
        options: Options(responseType: ResponseType.stream),
        cancelToken: token,
      ),
    );
    if (!await isAuthenticated(landing.html)) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.loginRejected,
      );
    }
    return landing;
  }

  /// Fetches one page, following redirects, each hop re-validated.
  Future<HisInOnePage> fetchPage(String url) {
    final Uri target = _validated(url);
    return _follow(
      (CancelToken token) => _dio.getUri<ResponseBody>(
        target,
        options: Options(responseType: ResponseType.stream),
        cancelToken: token,
      ),
    );
  }

  /// Posts a form (every field taken from an already-loaded page — nothing
  /// hard-coded) to its own action URL.
  Future<HisInOnePage> postForm(String url, Map<String, String> formData) {
    final Uri target = _validated(url);
    return _follow(
      (CancelToken token) => _dio.postUri<ResponseBody>(
        target,
        data: formData,
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.stream,
        ),
        cancelToken: token,
      ),
    );
  }

  /// Posts a form like [postForm], but does NOT follow a redirect whose
  /// (already [allows]-validated) target matches [stopAt] — that target is
  /// handed back instead, for the caller to fetch through its own, narrower
  /// route check (e.g. a one-time document download whose next hop leaves
  /// the session host). Every other hop is followed exactly as [postForm]
  /// does.
  Future<HisInOneFormOutcome> postFormStoppingAt(
    String url,
    Map<String, String> formData, {
    required bool Function(Uri uri) stopAt,
  }) {
    final Uri target = _validated(url);
    return _followOutcome(
      (CancelToken token) => _dio.postUri<ResponseBody>(
        target,
        data: formData,
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.stream,
        ),
        cancelToken: token,
      ),
      stopAt: stopAt,
    );
  }

  /// Fetches one binary response through this session's in-memory cookie jar.
  ///
  /// Certificate links may use a deliberately separate, narrowly allowlisted
  /// host. The caller supplies that second allowlist; every redirect is still
  /// validated before it is followed. Keeping this on the session is
  /// important: opening a second [Dio] instance would silently drop the
  /// authenticated session cookies used by a real HISinOne download.
  Future<Response<ResponseBody>> fetchStream(
    String url, {
    required bool Function(Uri uri) allowsTarget,
    CancelToken? cancelToken,
  }) async {
    final Uri target = _validatedWith(url, allowsTarget: allowsTarget);
    final CancelToken hopToken = _linkedCancelToken(cancelToken);
    final Response<ResponseBody> current = await _dio.getUri<ResponseBody>(
      target,
      options: Options(responseType: ResponseType.stream),
      cancelToken: hopToken,
    );
    return _followStream(
      current,
      hopToken,
      allowsTarget: allowsTarget,
      callerCancelToken: cancelToken,
    );
  }

  /// Submits a form and streams the binary result through every redirect
  /// hop — the real printable-report buttons (confirmed 2026-10-04) are a
  /// classic full, non-AJAX form POST whose result is itself a same-host
  /// redirect chain ending at the document, never the document bytes
  /// directly.
  ///
  /// Unlike [fetchStream], [url] itself is an ordinary page the session is
  /// already allowed to reach (the form's own `action`, validated against
  /// [allows] like [postForm]) — [allowsTarget] narrows only the REDIRECTS
  /// that POST may answer with, never the page being posted to.
  Future<Response<ResponseBody>> postFormStream(
    String url,
    Map<String, String> formData, {
    required bool Function(Uri uri) allowsTarget,
    CancelToken? cancelToken,
  }) async {
    final Uri target = _validated(url);
    final CancelToken hopToken = _linkedCancelToken(cancelToken);
    final Response<ResponseBody> current = await _dio.postUri<ResponseBody>(
      target,
      data: formData,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.stream,
      ),
      cancelToken: hopToken,
    );
    return _followStream(
      current,
      hopToken,
      allowsTarget: allowsTarget,
      callerCancelToken: cancelToken,
    );
  }

  static CancelToken _linkedCancelToken(CancelToken? caller) {
    final CancelToken hop = CancelToken();
    if (caller != null) {
      if (caller.isCancelled) {
        hop.cancel(caller.cancelError?.error);
      } else {
        unawaited(
          caller.whenCancel.then((_) {
            if (!hop.isCancelled) hop.cancel('caller-cancelled');
          }),
        );
      }
    }
    return hop;
  }

  /// Follows every further redirect hop of an already-started streamed
  /// response — shared by [fetchStream] (GET-initiated) and
  /// [postFormStream] (POST-initiated): once the initial request redirects,
  /// every following hop is itself a plain GET regardless of how the chain
  /// started.
  Future<Response<ResponseBody>> _followStream(
    Response<ResponseBody> initial,
    CancelToken initialToken, {
    required bool Function(Uri uri) allowsTarget,
    CancelToken? callerCancelToken,
  }) async {
    Response<ResponseBody> current = initial;
    CancelToken hopToken = initialToken;
    for (int hop = 0; hop < _maxHops; hop++) {
      final int code = current.statusCode ?? 0;
      if (code < 300 || code >= 400) return current;
      final String? location = current.headers.value('location');
      hopToken.cancel('redirect');
      if (location == null) {
        throw const HisInOneSessionFailure(
          HisInOneSessionFailureKind.structureChanged,
        );
      }
      final Uri target = _validatedWith(
        location,
        allowsTarget: allowsTarget,
        relativeTo: current.requestOptions.uri,
      );
      hopToken = _linkedCancelToken(callerCancelToken);
      current = await _dio.getUri<ResponseBody>(
        target,
        options: Options(responseType: ResponseType.stream),
        cancelToken: hopToken,
      );
    }
    hopToken.cancel('too-many-redirects');
    throw const HisInOneSessionFailure(HisInOneSessionFailureKind.unavailable);
  }

  /// Best effort: calls [logoutUrl], then wipes every session trace. Safe to
  /// call even when the session never fully logged in.
  Future<void> close(String logoutUrl) async {
    final CancelToken logoutCancel = CancelToken();
    try {
      await _dio.getUri<ResponseBody>(
        _validated(logoutUrl),
        options: Options(responseType: ResponseType.stream),
        cancelToken: logoutCancel,
      );
    } catch (_) {
    } finally {
      if (!logoutCancel.isCancelled) logoutCancel.cancel('logout-done');
    }
    try {
      await _jar.deleteAll();
    } catch (_) {}
    _dio.close(force: true);
  }

  /// Validates a URL is HTTPS on the pinned host, resolving relative links
  /// against [baseUrl]. Refuses anything else.
  Uri _validated(String raw, {Uri? relativeTo}) =>
      _validatedWith(raw, allowsTarget: allows, relativeTo: relativeTo);

  Uri _validatedWith(
    String raw, {
    required bool Function(Uri uri) allowsTarget,
    Uri? relativeTo,
  }) {
    if (raw.contains('\\')) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.hostRejected,
      );
    }
    Uri? uri = Uri.tryParse(raw);
    if (uri == null) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.hostRejected,
      );
    }
    if (!uri.hasScheme) {
      try {
        uri = (relativeTo ?? Uri.parse(baseUrl)).resolveUri(uri);
      } on FormatException {
        throw const HisInOneSessionFailure(
          HisInOneSessionFailureKind.hostRejected,
        );
      }
    }
    if (!allowsTarget(uri)) {
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.hostRejected,
      );
    }
    return uri;
  }

  /// Follows redirects from an initial response to a 2xx HTML page,
  /// validating every hop's target.
  Future<HisInOnePage> _follow(
    Future<Response<ResponseBody>> Function(CancelToken token) initial,
  ) async => (await _followOutcome(initial)).page!;

  /// [_follow], optionally stopping before a validated redirect target that
  /// matches [stopAt].
  Future<HisInOneFormOutcome> _followOutcome(
    Future<Response<ResponseBody>> Function(CancelToken token) initial, {
    bool Function(Uri uri)? stopAt,
  }) async {
    CancelToken hopToken = CancelToken();
    Response<ResponseBody> current = await initial(hopToken);
    for (int hop = 0; hop < _maxHops; hop++) {
      final int code = current.statusCode ?? 0;
      if (code >= 200 && code < 300) {
        try {
          final String body = await readBoundedTextResponse(
            current,
            hopToken,
            maxBytes: _maxHtmlBytes,
          );
          return HisInOneFormOutcome.page(
            HisInOnePage(current.requestOptions.uri.toString(), body),
          );
        } on ResponseTooLargeException {
          throw const HisInOneSessionFailure(
            HisInOneSessionFailureKind.unavailable,
          );
        }
      }
      if (code >= 300 && code < 400) {
        final String? location = current.headers.value('location');
        hopToken.cancel('redirect');
        if (location == null) {
          throw const HisInOneSessionFailure(
            HisInOneSessionFailureKind.structureChanged,
          );
        }
        final Uri target = _validated(
          location,
          relativeTo: current.requestOptions.uri,
        );
        if (stopAt != null && stopAt(target)) {
          return HisInOneFormOutcome.redirect(target);
        }
        hopToken = CancelToken();
        current = await _dio.getUri<ResponseBody>(
          target,
          options: Options(responseType: ResponseType.stream),
          cancelToken: hopToken,
        );
        continue;
      }
      hopToken.cancel('refused');
      throw const HisInOneSessionFailure(
        HisInOneSessionFailureKind.unavailable,
      );
    }
    hopToken.cancel('too-many-redirects');
    throw const HisInOneSessionFailure(HisInOneSessionFailureKind.unavailable);
  }

  /// Maps a transport-level [DioException] onto the same classification the
  /// hand-written checks above use.
  static HisInOneSessionFailure mapDioException(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const HisInOneSessionFailure(HisInOneSessionFailureKind.timeout);
      case DioExceptionType.connectionError:
        return const HisInOneSessionFailure(
          HisInOneSessionFailureKind.networkUnavailable,
        );
      case DioExceptionType.badCertificate:
        return const HisInOneSessionFailure(
          HisInOneSessionFailureKind.hostRejected,
        );
      case DioExceptionType.badResponse:
        return const HisInOneSessionFailure(
          HisInOneSessionFailureKind.unavailable,
        );
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        final Object? inner = e.error;
        // By type: an obfuscated release build renames the class.
        if (inner is TlsException) {
          return const HisInOneSessionFailure(
            HisInOneSessionFailureKind.hostRejected,
          );
        }
        return const HisInOneSessionFailure(
          HisInOneSessionFailureKind.networkUnavailable,
        );
    }
  }
}
