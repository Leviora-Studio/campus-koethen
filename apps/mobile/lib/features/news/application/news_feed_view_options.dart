// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';

/// The clock the feed's "has this event ended?" rule reads. Overridden in
/// tests for deterministic boundaries — same convention as
/// `eventsClockProvider`.
final Provider<Clock> newsFeedClockProvider = Provider<Clock>(
  (Ref ref) => const SystemClock(),
);

/// Keys for [newsShowEndedEventsProvider]: the main feed and each channel
/// screen remember their own "show older events" toggle.
abstract final class NewsFeedScopeKey {
  static const String mainFeed = 'feed';

  static String channel(String slug) => 'channel:$slug';
}

/// Whether ended event posts are currently revealed in one feed.
///
/// Deliberately not persisted: it is a glance into the past for this
/// session, and a feed that silently stayed full of old events after the
/// next launch would defeat the point of hiding them.
class NewsShowEndedEventsController extends Notifier<bool> {
  NewsShowEndedEventsController(this.scope);

  final String scope;

  @override
  bool build() => false;

  void toggle() => state = !state;
}

final newsShowEndedEventsProvider =
    NotifierProvider.family<NewsShowEndedEventsController, bool, String>(
      NewsShowEndedEventsController.new,
    );
