// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart' show immutable;

import '../../events/domain/event_visibility.dart';
import '../../events/domain/unified_event.dart';
import '../data/news_models.dart';

/// Whether [article] is an event post that has already ended at [now].
///
/// Delegates to the event overview's own visibility rule
/// ([isEventVisibleInOverview] via [postToUnifiedEvent]) so the feed and the
/// event screen can never disagree about whether an event is over. A normal
/// post is never "ended".
bool isEndedEventPost(NewsArticle article, {required DateTime now}) {
  if (!article.isEventPost) return false;
  return !isEventVisibleInOverview(postToUnifiedEvent(article), now: now);
}

/// The next instant strictly after [now] at which one of the loaded event
/// posts ends — the one moment the feed has to be re-evaluated — or `null`.
DateTime? nextNewsFeedBoundary(
  List<NewsArticle> loaded, {
  required DateTime now,
}) => nextVisibilityBoundary(<UnifiedEvent>[
  for (final NewsArticle article in loaded)
    if (article.isEventPost) postToUnifiedEvent(article),
], now: now);

/// The loaded articles as the feed renders them.
@immutable
class NewsFeedArrangement {
  const NewsFeedArrangement({
    required this.articles,
    required this.endedSlugs,
    required this.hiddenEndedCount,
  });

  final List<NewsArticle> articles;
  final Set<String> endedSlugs;
  final int hiddenEndedCount;

  int get endedCount => endedSlugs.length;

  bool isEnded(NewsArticle article) => endedSlugs.contains(article.slug);
}

/// Keeps the editorial order while optionally hiding ended event posts.
NewsFeedArrangement arrangeNewsFeed(
  List<NewsArticle> loaded, {
  required DateTime now,
  required bool showEnded,
}) {
  final Set<String> ended = <String>{
    for (final NewsArticle article in loaded)
      if (isEndedEventPost(article, now: now)) article.slug,
  };
  return NewsFeedArrangement(
    articles: loaded
        .where((article) => showEnded || !ended.contains(article.slug))
        .toList(growable: false),
    endedSlugs: Set<String>.unmodifiable(ended),
    hiddenEndedCount: showEnded ? 0 : ended.length,
  );
}
