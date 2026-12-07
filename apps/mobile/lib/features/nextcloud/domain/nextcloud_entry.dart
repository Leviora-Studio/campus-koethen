// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

@immutable
class NextcloudEntry {
  const NextcloudEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    this.sizeBytes,
    this.mediaType,
    this.modifiedAt,
    this.etag,
  });

  /// Normalized path relative to the account's DAV root, starting with `/`.
  final String path;
  final String name;
  final bool isDirectory;
  final int? sizeBytes;
  final String? mediaType;
  final DateTime? modifiedAt;

  /// The version the listing showed, as a strong ETag; a delete is bound to
  /// it so nothing that changed after the confirmation is removed.
  final String? etag;
}

/// A strong ETag as WebDAV sends it, or null: weak or malformed values are
/// never used to bind a change.
String? strongEtag(Object? value) =>
    value is String && RegExp(r'^"[\x21\x23-\x7e]{1,128}"$').hasMatch(value)
    ? value
    : null;
