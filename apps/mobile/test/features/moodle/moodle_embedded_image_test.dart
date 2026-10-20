// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/moodle/domain/moodle_embedded_image.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('resolves safe book chapter images within the chapter file area', () {
    final base = Uri.parse(
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_book/chapter/13/index.html',
    );
    expect(
      resolveMoodleEmbeddedImageUri('images/demo.png', base: base)?.toString(),
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_book/chapter/13/images/demo.png',
    );
    expect(
      resolveMoodleEmbeddedImageUri('../14/secret.png', base: base),
      isNull,
    );
    expect(
      resolveMoodleEmbeddedImageUri('//example.org/demo.png', base: base),
      isNull,
    );
  });
  test('accepts only Moodle plugin files and maps to the webservice route', () {
    expect(
      parseMoodleEmbeddedImageUri(
        '/pluginfile.php/42/mod_page/content/1/demo.png',
      )?.toString(),
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_page/content/1/demo.png',
    );
    expect(
      parseMoodleEmbeddedImageUri(
        'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_page/content/1/demo.jpg',
      ),
      isNotNull,
    );
    expect(
      parseMoodleEmbeddedImageUri(
        '/pluginfile.php/42/mod_page/content/1/demo%20bild.png',
      )?.toString(),
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_page/content/1/demo%20bild.png',
    );
  });

  test(
    'rejects foreign hosts, credentials, query strings and unsafe paths',
    () {
      for (final input in [
        'https://example.org/pluginfile.php/42/mod_page/content/a.png',
        '//moodle.hs-anhalt.de/pluginfile.php/42/a.png',
        'https://user@moodle.hs-anhalt.de/pluginfile.php/42/a.png',
        'https://moodle.hs-anhalt.de:444/pluginfile.php/42/a.png',
        '/pluginfile.php/42/a.png?token=secret',
        '/pluginfile.php/42/a.png#secret',
        '/tokenpluginfile.php/secret/42/a.png',
        '/pluginfile.php/42/%2e%2e/a.png',
        '/pluginfile.php/42/mod_page/content/../a.png',
        '/pluginfile.php/42/mod_page/content/%252e%252e/a.png',
        '/pluginfile.php/42/a.svg',
        '/mod/page/view.php?id=42',
      ]) {
        expect(parseMoodleEmbeddedImageUri(input), isNull, reason: input);
      }
    },
  );
}
