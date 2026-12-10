// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/moodle/domain/moodle_embedded_image.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'embedded audio is restricted to Moodle file endpoints and safe paths',
    () {
      expect(
        resolveMoodleEmbeddedAudioUri(
          '/pluginfile.php/42/mod_page/content/1/demo.mp3',
        )?.toString(),
        'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_page/content/1/demo.mp3',
      );
      expect(
        resolveMoodleEmbeddedAudioUri(
          'https://example.org/pluginfile.php/42/mod_page/content/1/demo.mp3',
        ),
        isNull,
      );
      expect(
        resolveMoodleEmbeddedAudioUri(
          '/pluginfile.php/42/mod_page/content/1/demo.mp3?token=secret',
        ),
        isNull,
      );
      expect(
        resolveMoodleEmbeddedAudioUri(
          '/pluginfile.php/42/mod_page/content/1/demo.html',
        ),
        isNull,
      );
    },
  );
  test('accepts only self-contained, passive SVG graphics', () {
    expect(
      isSafeMoodleSvg(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><path d="M0 0 L10 10" stroke="black"/></svg>',
      ),
      isTrue,
    );
    // Editors write a plain XML declaration; it is inert and must not make an
    // otherwise passive graphic unusable.
    expect(
      isSafeMoodleSvg(
        '<?xml version="1.0" encoding="UTF-8" standalone="no"?>\n<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0"/></svg>',
      ),
      isTrue,
    );
    for (final svg in [
      '<?xml version="1.0"?><?xml-stylesheet href="https://example.org/x.css"?><svg xmlns="http://www.w3.org/2000/svg"/>',
      '<?xml version="1.0"?><!DOCTYPE svg [<!ENTITY a "b">]><svg xmlns="http://www.w3.org/2000/svg"/>',
      '<!DOCTYPE svg [<!ENTITY xxe SYSTEM "https://example.org/x">]><svg>&xxe;</svg>',
      '<svg xmlns="http://www.w3.org/2000/svg"><image href="https://example.org/x"/></svg>',
      '<svg xmlns="http://www.w3.org/2000/svg"><path onload="alert(1)" d="M0 0"/></svg>',
      '<svg xmlns="http://www.w3.org/2000/svg"><path fill="url(https://example.org/x)" d="M0 0"/></svg>',
      // The renderer cuts a dashed stroke into its dashes itself, with no
      // limit: a dash of a thousandth along a scaled-up path is millions of
      // pieces, a negative or zero one never ends.
      '<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0 L10 10" stroke="black" stroke-dasharray="0.001"/></svg>',
      '<svg xmlns="http://www.w3.org/2000/svg"><line x2="10" stroke="black" stroke-dasharray="-1"/></svg>',
      '<svg xmlns="http://www.w3.org/2000/svg"><line x2="10" stroke="black" stroke-dashoffset="5"/></svg>',
      '<svg xmlns="http://www.w3.org/2000/svg">${'<g>' * 5000}${'</g>' * 5000}</svg>',
    ]) {
      expect(isSafeMoodleSvg(svg), isFalse, reason: svg);
    }
    expect(
      parseMoodleEmbeddedImageUri(
        '/pluginfile.php/42/mod_page/content/1/demo.svg',
      ),
      isNotNull,
    );
    expect(
      parseMoodleEmbeddedImageUri(
        '/pluginfile.php/42/mod_page/content/1/demo.bmp',
      ),
      isNotNull,
    );
  });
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
  test('a path whose escapes are not UTF-8 names no Moodle file', () {
    // Uri.pathSegments decodes lazily and throws for these, after
    // Uri.tryParse has accepted the address; any course author can write one.
    for (final input in [
      'https://moodle.hs-anhalt.de/pluginfile.php/123/mod_forum/post/456/Gr%FC%DFe.png',
      '/pluginfile.php/1/mod_forum/post/2/a%FF.png',
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/1/mod_page/content/2/%C3.png',
    ]) {
      expect(parseMoodleEmbeddedImageUri(input), isNull, reason: input);
      expect(resolveMoodleEmbeddedImageUri(input), isNull, reason: input);
      expect(
        resolveMoodleEmbeddedAudioUri(input.replaceAll('.png', '.mp3')),
        isNull,
        reason: input,
      );
    }
    final base = Uri.parse(
      'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_book/chapter/13/index.html',
    );
    expect(
      resolveMoodleEmbeddedImageUri('images/a%FF.png', base: base),
      isNull,
    );
    expect(
      resolveMoodleEmbeddedImageUri(
        'images/demo.png',
        base: Uri.parse(
          'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_book/chapter/%FF/index.html',
        ),
      ),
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
