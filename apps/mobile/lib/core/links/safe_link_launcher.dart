// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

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

  static const Set<String> _allowedMailtoParams = <String>{
    'subject',
    'body',
    'cc',
  };

  static final RegExp _unsafeChars = RegExp(
    r'[\x00-\x1F\x7F\u200E\u200F\u061C\u202A-\u202E\u2066-\u2069]',
  );
  static final RegExp _safeTelPath = RegExp(r'^\+?[0-9(][0-9\s\-().]*$');
  static final RegExp _hasDigit = RegExp(r'[0-9]');
  static final RegExp _safeMailtoRecipient = RegExp(
    r'^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$',
  );

  static Uri? _parse(String? rawUrl) {
    if (rawUrl == null) return null;
    final String trimmed = rawUrl.trim();
    if (trimmed.isEmpty || _unsafeChars.hasMatch(trimmed)) return null;
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    final String scheme = uri.scheme.toLowerCase();
    if (!allowedSchemes.contains(scheme)) return null;
    switch (scheme) {
      case 'https':
        if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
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
        final String recipient = uri.path.trim();
        if (!_safeMailtoRecipient.hasMatch(recipient)) return null;
        for (final String key in uri.queryParametersAll.keys) {
          if (!_allowedMailtoParams.contains(key.toLowerCase())) return null;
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
