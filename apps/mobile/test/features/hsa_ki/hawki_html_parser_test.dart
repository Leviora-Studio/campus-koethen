// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/hsa_ki/data/hawki_html_parser.dart';
import 'package:campus_koethen/features/hsa_ki/domain/hsa_ki_chat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('loginFormToken', () {
    test('reads the value of hawkiLoginForm\'s hidden _token input', () {
      const String html = '''
        <html><body>
          <form id="hawkiLoginForm" method="POST" action="/req/login">
            <input type="hidden" name="_token" value="csrf-abc123">
            <input type="text" name="account">
          </form>
        </body></html>
      ''';
      expect(HawkiHtmlParser.loginFormToken(html), 'csrf-abc123');
    });

    test('returns null when the login form is missing', () {
      const String html = '<html><body><p>Maintenance</p></body></html>';
      expect(HawkiHtmlParser.loginFormToken(html), isNull);
    });

    test('returns null when the token input has no value', () {
      const String html = '''
        <form id="hawkiLoginForm">
          <input type="hidden" name="_token" value="">
        </form>
      ''';
      expect(HawkiHtmlParser.loginFormToken(html), isNull);
    });

    test('ignores an unrelated meta csrf-token tag', () {
      const String html = '''
        <html><head><meta name="csrf-token" content="meta-token"></head>
        <body><form id="hawkiLoginForm"></form></body></html>
      ''';
      expect(HawkiHtmlParser.loginFormToken(html), isNull);
    });
  });

  group('pageMetaToken', () {
    test('reads the page-wide meta csrf-token tag', () {
      const String html = '''
        <html><head><meta name="csrf-token" content="meta-token-xyz"></head>
        <body></body></html>
      ''';
      expect(HawkiHtmlParser.pageMetaToken(html), 'meta-token-xyz');
    });

    test('returns null when no meta tag is present', () {
      const String html = '<html><body><p>Profile</p></body></html>';
      expect(HawkiHtmlParser.pageMetaToken(html), isNull);
    });
  });

  group('modelCatalog', () {
    // Mirrors HAWKI 2.4's `layouts/home.blade.php`, which renders
    // `@json($models)` (Laravel's HEX_* escaping, escaped slashes) into an
    // inline script on every signed-in page, including `/profile`.
    const String profileHtml = r'''
      <html><head><meta name="csrf-token" content="t"></head><body>
      <script src="/js/model_functions.js"></script>
      <script>
        const modelsList = {"models":[{"active":true,"id":"gpt-4.1","label":"OpenAI GPT 4.1","capabilities":{"file_upload":true},"status":"online"},{"active":true,"id":"llama-3.3","label":"Meta Llama \u0022{3.3}\u0022","status":"offline"},{"id":"qwen3","label":"Qwen 3 \/ GWDG","status":"unknown"},{"active":false,"id":"o4-mini","label":"o4","status":"online"},{"label":"no id"}],"defaultModels":{"default_model":"qwen3","default_web_search_model":"gpt-4.1"},"systemModels":{"title_generator":"gpt-4.1"}}.models;
        const defaultModels = {"models":[],"defaultModels":{"default_model":"qwen3"}}.defaultModels;
        setModel();
      </script>
      </body></html>
    ''';

    test('reads the signed-in page\'s own model list, default model first', () {
      final List<HsaKiModel>? models = HawkiHtmlParser.modelCatalog(
        profileHtml,
      );

      expect(models, isNotNull);
      expect(models!.map((HsaKiModel m) => m.modelId).toList(), <String>[
        'qwen3',
        'gpt-4.1',
        'llama-3.3',
        'o4-mini',
      ]);
      expect(models[0].label, 'Qwen 3 / GWDG');
      expect(models[0].active, isTrue);
      expect(models[1].active, isTrue);
      // Braces and quotes inside a label never cut the JSON short.
      expect(models[2].label, 'Meta Llama "{3.3}"');
      // HAWKI reports it offline: listed, but never chosen by default.
      expect(models[2].active, isFalse);
      expect(models[3].active, isFalse);
    });

    test('returns null when the page embeds no model list', () {
      expect(
        HawkiHtmlParser.modelCatalog('<html><body><p>Profil</p></body></html>'),
        isNull,
      );
    });

    test('returns null for a truncated or non-JSON model list', () {
      const String broken = '''
        <script>const modelsList = {"models":[{"id":"gpt"''';
      expect(HawkiHtmlParser.modelCatalog(broken), isNull);
      const String notJson =
          '<script>const modelsList = window.x.models;</script>';
      expect(HawkiHtmlParser.modelCatalog(notJson), isNull);
    });

    test('returns null when the list holds no usable model', () {
      const String empty =
          '<script>const modelsList = {"models":[{"label":"x"}],'
          '"defaultModels":{}}.models;</script>';
      expect(HawkiHtmlParser.modelCatalog(empty), isNull);
    });
  });
}
