// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/text/bounded_xml.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accepts shallow, normal XML with attributes, comments and CDATA', () {
    const String xml = '''
<?xml version="1.0" encoding="utf-8"?>
<!-- <a/><b/> deeply fake comment -->
<root attr="a > b / c">
  <item><![CDATA[<a><b><c><d><e>]]></item>
  <empty/>
</root>
''';
    expect(isBoundedXml(xml, maxDepth: 4, maxElements: 10), isTrue);
  });

  test('rejects XML exceeding maxDepth in linear time', () {
    final String deep = '${'<a>' * 100}${'</a>' * 100}';
    expect(isBoundedXml(deep, maxDepth: 32), isFalse);
  });

  test('rejects XML exceeding maxElements', () {
    final String wide = '<root>${'<x/>' * 100}</root>';
    expect(isBoundedXml(wide, maxDepth: 8, maxElements: 50), isFalse);
  });
}
