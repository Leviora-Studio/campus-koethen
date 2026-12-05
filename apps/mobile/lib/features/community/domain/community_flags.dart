// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// The one shape of a join link the app accepts (AGENTS.md §7).
final RegExp _joinUrl = RegExp(
  r'^https://cloud\.hs-anhalt\.de/call/([A-Za-z0-9]{4,64})$',
);
final RegExp _token = RegExp(r'^[A-Za-z0-9]{4,64}$');

/// The Talk token of an exact `https://cloud.hs-anhalt.de/call/<token>`.
String? talkTokenFromJoinUrl(String value) =>
    _joinUrl.firstMatch(value)?.group(1);

/// The shareable join link of a conversation.
String joinUrlForToken(String token) {
  if (!_token.hasMatch(token)) throw ArgumentError.value(token, 'token');
  return 'https://cloud.hs-anhalt.de/call/$token';
}

bool isValidTalkToken(String token) => _token.hasMatch(token);

/// Recommended and hidden groups, keyed by Talk token.
@immutable
class CommunityGroupFlags {
  const CommunityGroupFlags({
    this.recommendedOrder = const <String, int>{},
    this.hidden = const <String>{},
  });

  /// Maps API join links to tokens, dropping anything not a university Talk
  /// link. A group that is both recommended and hidden counts as hidden.
  factory CommunityGroupFlags.fromJoinUrls({
    required List<(String, int)> recommended,
    required List<String> hidden,
  }) {
    final Set<String> hiddenTokens = <String>{
      for (final String url in hidden) ?talkTokenFromJoinUrl(url),
    };
    final Map<String, int> order = <String, int>{};
    for (final (String url, int sortOrder) in recommended) {
      final String? token = talkTokenFromJoinUrl(url);
      if (token == null || hiddenTokens.contains(token)) continue;
      order.putIfAbsent(token, () => sortOrder);
    }
    return CommunityGroupFlags(
      recommendedOrder: Map<String, int>.unmodifiable(order),
      hidden: Set<String>.unmodifiable(hiddenTokens),
    );
  }

  static const CommunityGroupFlags none = CommunityGroupFlags();

  final Map<String, int> recommendedOrder;
  final Set<String> hidden;

  bool isHidden(String token) => hidden.contains(token);
  bool isRecommended(String token) =>
      !isHidden(token) && recommendedOrder.containsKey(token);

  @override
  bool operator ==(Object other) =>
      other is CommunityGroupFlags &&
      other.hidden.length == hidden.length &&
      other.hidden.containsAll(hidden) &&
      other.recommendedOrder.length == recommendedOrder.length &&
      recommendedOrder.entries.every(
        (MapEntry<String, int> e) => other.recommendedOrder[e.key] == e.value,
      );

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(hidden),
    Object.hashAllUnordered(
      recommendedOrder.entries.map(
        (MapEntry<String, int> e) => Object.hash(e.key, e.value),
      ),
    ),
  );
}
