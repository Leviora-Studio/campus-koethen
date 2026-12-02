// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import '../domain/hsa_ki_chat.dart';

/// Pure HTML extraction for HAWKI pages — no network code, same split as
/// every other direct-integration parser in this app.
abstract final class HawkiHtmlParser {
  /// The login form's own CSRF token, confirmed 2026-10-04 from the real
  /// page's own login script: it reads
  /// `#hawkiLoginForm input[name="_token"]`, never the `<meta
  /// name="csrf-token">` tag, for this specific request.
  static String? loginFormToken(String htmlSource) {
    final Document doc = html.parse(htmlSource);
    final Element? form = doc.querySelector('#hawkiLoginForm');
    final Element? input = form?.querySelector('input[name="_token"]');
    final String? value = input?.attributes['value'];
    return (value == null || value.isEmpty) ? null : value;
  }

  /// The page-wide CSRF token Laravel's default layout embeds in every page
  /// as `<meta name="csrf-token" content="…">`, used for authenticated
  /// requests made from pages with no login form of their own (e.g.
  /// `/profile`).
  static String? pageMetaToken(String htmlSource) {
    final Document doc = html.parse(htmlSource);
    final Element? meta = doc.querySelector('meta[name="csrf-token"]');
    final String? value = meta?.attributes['content'];
    return (value == null || value.isEmpty) ? null : value;
  }

  static final RegExp _modelsListStart = RegExp(r'const\s+modelsList\s*=\s*');

  /// The instance's own model list, which HAWKI 2.4's home layout renders on
  /// every signed-in page (`/profile` included) as
  /// `const modelsList = @json($models).models;` — the exact set
  /// `POST /api/ai-req` accepts as `payload.model`. The configured default
  /// model comes first; models HAWKI flags `active: false` or reports
  /// `offline` stay listed but inactive. Anything else than that one JSON
  /// object yields `null`: the structure is never guessed.
  static List<HsaKiModel>? modelCatalog(String htmlSource) {
    final Match? start = _modelsListStart.firstMatch(htmlSource);
    if (start == null) return null;
    final String? literal = _jsonObjectAt(htmlSource, start.end);
    if (literal == null) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(literal);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final Object? rawModels = decoded['models'];
    if (rawModels is! List) return null;

    final List<HsaKiModel> models = <HsaKiModel>[];
    for (final Object? entry in rawModels) {
      if (entry is! Map<String, dynamic>) continue;
      final Object? id = entry['id'];
      if (id is! String || id.isEmpty) continue;
      if (models.any((HsaKiModel m) => m.modelId == id)) continue;
      final Object? label = entry['label'];
      models.add(
        HsaKiModel(
          modelId: id,
          label: label is String && label.trim().isNotEmpty ? label : id,
          active: entry['active'] != false && entry['status'] != 'offline',
        ),
      );
    }
    if (models.isEmpty) return null;

    final Object? defaults = decoded['defaultModels'];
    final Object? defaultId = defaults is Map<String, dynamic>
        ? defaults['default_model']
        : null;
    final int defaultIndex = models.indexWhere(
      (HsaKiModel m) => m.modelId == defaultId,
    );
    if (defaultIndex > 0) models.insert(0, models.removeAt(defaultIndex));
    return List<HsaKiModel>.unmodifiable(models);
  }

  /// The balanced JSON object starting at [offset], respecting string
  /// literals and escapes, or `null` when it is not one / never closes.
  static String? _jsonObjectAt(String source, int offset) {
    if (offset >= source.length || source[offset] != '{') return null;
    int depth = 0;
    bool inString = false;
    bool escaped = false;
    for (int i = offset; i < source.length; i++) {
      final String c = source[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == r'\') {
          escaped = true;
        } else if (c == '"') {
          inString = false;
        }
        continue;
      }
      if (c == '"') {
        inString = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) return source.substring(offset, i + 1);
      }
    }
    return null;
  }
}
