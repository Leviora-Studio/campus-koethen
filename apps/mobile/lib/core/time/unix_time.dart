// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The largest distance from the epoch a [DateTime] can hold, in seconds
/// (8.64e15 ms, the ECMAScript limit Dart shares).
const int _maxEpochSeconds = 8640000000000;

/// The instant [seconds] after the Unix epoch, or `null` when no [DateTime]
/// can hold it.
///
/// Servers send these numbers, and `DateTime.fromMillisecondsSinceEpoch`
/// throws a `RangeError` for one out of range. One absurd timestamp would
/// then take the whole answer with it instead of only its own field.
DateTime? dateTimeFromUnixSeconds(int seconds, {bool isUtc = false}) {
  if (seconds > _maxEpochSeconds || seconds < -_maxEpochSeconds) return null;
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: isUtc);
}
