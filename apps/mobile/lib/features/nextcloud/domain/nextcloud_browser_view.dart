// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'nextcloud_entry.dart';

enum NextcloudSort {
  name,
  modified,
  size;

  /// The direction an order starts in when chosen: names A to Z, the
  /// newest and the largest first.
  bool get descendingByDefault => this != name;
}

/// Applies presentation-only filters to one already validated DAV listing.
///
/// The returned list is new and deterministic. Directories always stay before
/// files so changing the file sort cannot make basic navigation jump around.
List<NextcloudEntry> nextcloudVisibleEntries(
  Iterable<NextcloudEntry> entries, {
  required String query,
  required NextcloudSort sort,
  bool descending = false,
  required Set<String> favouritePaths,
  bool favouritesOnly = false,
}) {
  final String needle = query.trim().toLowerCase();
  final List<NextcloudEntry> result = entries
      .where(
        (NextcloudEntry entry) =>
            (!favouritesOnly || favouritePaths.contains(entry.path)) &&
            (needle.isEmpty || entry.name.toLowerCase().contains(needle)),
      )
      .toList(growable: false);
  result.sort((NextcloudEntry a, NextcloudEntry b) {
    if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
    final int ordered = switch (sort) {
      NextcloudSort.name => _compareName(a, b),
      NextcloudSort.modified => _compareNullableLast(
        a.modifiedAt,
        b.modifiedAt,
      ),
      NextcloudSort.size => _compareNullableLast(a.sizeBytes, b.sizeBytes),
    };
    // Entries without a date or size stay at the end either way.
    final bool unknown = switch (sort) {
      NextcloudSort.name => false,
      NextcloudSort.modified => a.modifiedAt == null || b.modifiedAt == null,
      NextcloudSort.size => a.sizeBytes == null || b.sizeBytes == null,
    };
    if (ordered != 0) return descending && !unknown ? -ordered : ordered;
    return _compareName(a, b);
  });
  return List<NextcloudEntry>.unmodifiable(result);
}

int _compareName(NextcloudEntry a, NextcloudEntry b) {
  final int byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return byName != 0 ? byName : a.path.compareTo(b.path);
}

/// Ascending, with a missing value after every known one.
int _compareNullableLast<T extends Comparable<Object>>(T? a, T? b) {
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return a.compareTo(b);
}
