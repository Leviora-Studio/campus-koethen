// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The longest the app lets a server tell it to wait.
///
/// The header is untrusted input. Without a ceiling one answer could lock the
/// status check for years, and a number large enough made adding it to the
/// current time throw.
const Duration kMaxRetryAfter = Duration(hours: 1);

/// What a `Retry-After` header given in seconds asks for, at most
/// [kMaxRetryAfter]. `null` when the header is absent, negative or not a
/// number of seconds.
Duration? parseRetryAfterSeconds(String? header) {
  final int? seconds = int.tryParse(header?.trim() ?? '');
  if (seconds == null || seconds < 0) return null;
  return seconds >= kMaxRetryAfter.inSeconds
      ? kMaxRetryAfter
      : Duration(seconds: seconds);
}
