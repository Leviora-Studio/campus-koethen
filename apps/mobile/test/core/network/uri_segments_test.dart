// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/network/uri_segments.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decodes path and query of an ordinary address', () {
    final Uri uri = Uri.parse(
      'https://example.org/a%20b/c?room=K%C3%B6then&x=1&x=2',
    );

    expect(decodedPathSegments(uri), <String>['a b', 'c']);
    expect(decodedQueryParameters(uri), containsPair('room', 'Köthen'));
    expect(decodedQueryParametersAll(uri)!['x'], <String>['1', '2']);
  });

  test('an escape that is not UTF-8 yields null instead of throwing', () {
    // `Uri.parse` accepts both; the decoding getters throw on first use.
    final Uri path = Uri.parse('https://example.org/a%FFb');
    final Uri query = Uri.parse('https://example.org/?room=%FF');

    expect(decodedPathSegments(path), isNull);
    expect(decodedQueryParameters(query), isNull);
    expect(decodedQueryParametersAll(query), isNull);
  });
}
