// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Outcome of a link launch attempt.
enum LinkLaunchResult {
  /// The OS accepted the request.
  opened,

  /// The URL used a scheme the app refuses to hand to the OS.
  blocked,

  /// The scheme was allowed but the OS could not handle the URL.
  failed,
}

/// Opens external links through safe operating system actions.
///
/// Only `https`, `mailto` and `tel` are ever handed to the platform. Anything
/// else — `http`, `javascript`, `file`, custom app schemes — is refused, even
/// if the API were ever to deliver it.
class SafeLinkLauncher {
  const SafeLinkLauncher();

  static const Set<String> allowedSchemes = <String>{'https', 'mailto', 'tel'};

  /// Returns `true` when [rawUrl] would be handed to the OS.
  static bool isAllowed(String? rawUrl) => _parse(rawUrl) != null;

  Future<LinkLaunchResult> open(String? rawUrl) async {
    final Uri? uri = _parse(rawUrl);
    if (uri == null) return LinkLaunchResult.blocked;
    try {
      final bool launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      return launched ? LinkLaunchResult.opened : LinkLaunchResult.failed;
    } catch (_) {
      return LinkLaunchResult.failed;
    }
  }

  static const int _maxUrlLength = 4096;

  static const Set<String> _allowedMailtoParams = <String>{
    'subject',
    'body',
    'cc',
  };

  static final RegExp _unsafeChars = RegExp(
    r'[\x00-\x1F\x7F-\x9F\u200E\u200F\u061C\u2028-\u202E\u2066-\u2069]',
  );
  // Permits `\n` and `\t` in mailto body text while still blocking `\r`, NUL,
  // C1/line separators, other control characters, and Unicode BiDi overrides.
  static final RegExp _unsafeBodyChars = RegExp(
    r'[\x00-\x08\x0B-\x1F\x7F-\x9F\u200E\u200F\u061C\u2028-\u202E\u2066-\u2069]',
  );
  static final RegExp _safeTelPath = RegExp(r'^\+?[0-9(][0-9\s\-().]*$');
  static final RegExp _hasDigit = RegExp(r'[0-9]');
  static final RegExp _safeMailtoRecipient = RegExp(
    r'''^[^\s@,;<>%\\/"':?&=]+@[^\s@,;<>%\\/"':?&=]+\.[^\s@,;<>%\\/"':?&=]+$''',
  );

  static final RegExp _invalidPercentEscape = RegExp(r'%(?![0-9A-Fa-f]{2})');

  static bool _hasEncodedUnsafe(
    String raw,
    Uri uri, {
    bool allowBodyNewlines = false,
  }) {
    if (_invalidPercentEscape.hasMatch(raw)) return true;
    // `uri.toString()` is ASCII with percent-encoded UTF-8, so valid Unicode
    // hostnames (e.g. Cyrillic look-alikes) decode cleanly while encoded
    // controls (`%0D`, `%0A`, `%00`) and BiDi overrides (`%E2%80%AE`) surface.
    final String? decoded = _percentDecoded(uri.toString());
    if (decoded == null) return true;
    return allowBodyNewlines
        ? _unsafeBodyChars.hasMatch(decoded)
        : _unsafeChars.hasMatch(decoded);
  }

  /// [text] with its percent escapes resolved, or `null` when it is not the
  /// plain ASCII a parsed [Uri] prints.
  ///
  /// Deliberately not [Uri.decodeComponent]: that throws a [FormatException]
  /// for escapes that are not UTF-8, and older sites still link with Latin-1
  /// ones (`k%F6then`). The link sits in a mail, a chat message or an
  /// editorial contact, so the exception surfaced in whoever rendered it. Here
  /// a stray byte becomes U+FFFD and everything around it is still decoded,
  /// so it cannot hide an encoded control or direction override either.
  static String? _percentDecoded(String text) {
    final List<int> bytes = <int>[];
    for (int i = 0; i < text.length; i++) {
      final int unit = text.codeUnitAt(i);
      if (unit > 0x7F) return null;
      if (unit != 0x25) {
        bytes.add(unit);
        continue;
      }
      final int? byte = i + 2 < text.length
          ? int.tryParse(text.substring(i + 1, i + 3), radix: 16)
          : null;
      if (byte == null) return null;
      bytes.add(byte);
      i += 2;
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static Uri? _parse(String? rawUrl) {
    if (rawUrl == null) return null;
    final String trimmed = rawUrl.trim();
    if (trimmed.isEmpty ||
        trimmed.length > _maxUrlLength ||
        _unsafeChars.hasMatch(trimmed)) {
      return null;
    }
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    final String scheme = uri.scheme.toLowerCase();
    if (!allowedSchemes.contains(scheme)) return null;
    switch (scheme) {
      case 'https':
        if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
        if (!trimmed.toLowerCase().startsWith('https://')) return null;
        final String afterScheme = trimmed.substring('https://'.length);
        final int authorityEnd = afterScheme.indexOf(RegExp(r'[/?#]'));
        final String authority = authorityEnd < 0
            ? afterScheme
            : afterScheme.substring(0, authorityEnd);
        if (authority.isEmpty ||
            authority.contains('@') ||
            authority.contains('\\')) {
          return null;
        }
        final String beforeQueryOrFragment = trimmed
            .split(RegExp(r'[?#]'))
            .first;
        if (beforeQueryOrFragment.contains('\\')) return null;
        if (_hasEncodedUnsafe(trimmed, uri)) return null;
        return uri;
      case 'tel':
        if (uri.hasAuthority || uri.hasQuery || uri.hasFragment) return null;
        // Validate the raw dial string (after `tel:`) so neither literal nor
        // percent-encoded MMI/USSD/DTMF characters (`*`, `#`, `,`, `;`) pass.
        final String number = trimmed.substring(4).trim();
        if (!_safeTelPath.hasMatch(number) || !_hasDigit.hasMatch(number)) {
          return null;
        }
        return uri;
      case 'mailto':
        if (uri.hasAuthority || uri.hasFragment) return null;
        final String rawAfterScheme = trimmed.substring(7);
        final int queryStart = rawAfterScheme.indexOf('?');
        final String rawRecipient =
            (queryStart >= 0
                    ? rawAfterScheme.substring(0, queryStart)
                    : rawAfterScheme)
                .trim();
        if (rawRecipient.contains('%') ||
            !_safeMailtoRecipient.hasMatch(rawRecipient)) {
          return null;
        }
        final Map<String, List<String>> params;
        try {
          params = uri.queryParametersAll;
        } on FormatException {
          return null;
        } on ArgumentError {
          return null;
        }
        for (final MapEntry<String, List<String>> entry in params.entries) {
          final String key = entry.key.toLowerCase();
          if (!_allowedMailtoParams.contains(key)) return null;
          for (final String value in entry.value) {
            if (key == 'body') {
              if (_unsafeBodyChars.hasMatch(value)) return null;
            } else if (_unsafeChars.hasMatch(value)) {
              return null;
            }
            if (key == 'cc') {
              final List<String> addresses = value.split(',');
              if (addresses.isEmpty) return null;
              for (final String address in addresses) {
                final String candidate = address.trim();
                if (!_safeMailtoRecipient.hasMatch(candidate)) return null;
              }
            }
          }
        }
        return uri;
      default:
        return null;
    }
  }
}

/// Builds a `mailto:` URI from a plain address.
Uri? mailtoUri(String? address) {
  final String? value = address?.trim();
  if (value == null || value.isEmpty || !value.contains('@')) return null;
  final Uri uri = Uri(scheme: 'mailto', path: value);
  return SafeLinkLauncher.isAllowed(uri.toString()) ? uri : null;
}

final RegExp _nonDigits = RegExp(r'[^0-9]');

/// Builds a `tel:` URI from a phone number, keeping only an optional leading
/// `+` and digits.
Uri? telUri(String? number) {
  final String? value = number?.trim();
  if (value == null || value.isEmpty) return null;
  if (value.contains('*') || value.contains('#')) return null;
  final bool leadingPlus = value.startsWith('+');
  final String digits = value.replaceAll(_nonDigits, '');
  if (digits.isEmpty) return null;
  return Uri(scheme: 'tel', path: leadingPlus ? '+$digits' : digits);
}

final Provider<SafeLinkLauncher> linkLauncherProvider =
    Provider<SafeLinkLauncher>((Ref ref) => const SafeLinkLauncher());
