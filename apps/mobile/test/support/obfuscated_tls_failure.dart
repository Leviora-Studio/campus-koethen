// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

/// A TLS handshake failure as a release build sees it.
///
/// Release builds are obfuscated, so `runtimeType.toString()` no longer reads
/// `HandshakeException` there. The value is still one, which is what a
/// classification has to go by. The class name deliberately says neither
/// "Handshake" nor "Tls".
class ObfuscatedFailure implements HandshakeException {
  const ObfuscatedFailure();

  @override
  String get type => 'a';

  @override
  String get message => 'certificate rejected';

  @override
  OSError? get osError => null;

  @override
  String toString() => 'a: certificate rejected';
}
