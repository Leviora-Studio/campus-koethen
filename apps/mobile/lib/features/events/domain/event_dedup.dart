// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'unified_event.dart';

/// Whether two start instants fall in the same minute, in UTC.
///
/// "minutengenau identischem Start-Instant": seconds and below never matter,
/// but the calendar day and hour must match exactly — this is an exact-time
/// comparison, never a same-day one.
bool sameStartMinute(DateTime a, DateTime b) =>
    a.millisecondsSinceEpoch ~/ 60000 == b.millisecondsSinceEpoch ~/ 60000;

/// Duplicates have the same channel, full UTC period and all-day flag — the
/// titles may differ: one channel does not hold two entries for one period.
bool isDuplicateCalendarEvent({
  required UnifiedEvent postEvent,
  required UnifiedEvent calendarEvent,
}) {
  final String? key = _dedupKey(calendarEvent);
  return key != null && key == _dedupKey(postEvent);
}

String? _dedupKey(UnifiedEvent event) {
  final String? channel = event.channelSlug;
  if (channel == null) return null;
  DateTime start = event.start.toUtc(),
      end = (event.end ?? event.start).toUtc();
  if (event.allDay) {
    start = DateTime.utc(start.year, start.month, start.day);
    end = DateTime.utc(end.year, end.month, end.day);
    if (!end.isAfter(start)) end = start.add(const Duration(days: 1));
  }
  return '$channel|${event.allDay}|${start.microsecondsSinceEpoch}|'
      '${end.microsecondsSinceEpoch}';
}

/// [isDuplicateCalendarEvent] as a lookup instead of a scan.
///
/// Both callers of the rule used to ask it once per pair: the event overview
/// checked every calendar event against every event post, and the calendar
/// checked every saved snapshot against every live entry. With the contract's
/// 10×50 ceiling on the post side alone that is a lot of comparisons, each
/// building two fresh [DateTime]s.
///
/// The rule itself is unchanged — this only states it once as a key and then
/// compares keys. It is symmetric on purpose: the overview indexes the posts
/// and asks about a calendar event, the calendar indexes the live entries and
/// asks about a saved post.
@immutable
class EventDedupIndex {
  EventDedupIndex(Iterable<UnifiedEvent> events)
    : _keys = <String>{
        for (final UnifiedEvent event in events)
          if (_dedupKey(event) case final String key) key,
      };

  final Set<String> _keys;

  /// Whether an indexed event is [isDuplicateCalendarEvent]-identical to
  /// [event] — the same answer `others.any(...)` gave.
  bool hasCounterpartOf(UnifiedEvent event) {
    final String? key = _dedupKey(event);
    return key != null && _keys.contains(key);
  }
}

/// One entry per channel and period: event post > editorial appointment >
/// Google occurrence, the winner kept whole. Entries without a channel are
/// never merged.
List<UnifiedEvent> mergeEventSources({
  required List<UnifiedEvent> postEvents,
  required List<UnifiedEvent> calendarEvents,
}) {
  final Set<String> taken = <String>{};
  bool first(UnifiedEvent event) {
    final String? key = _dedupKey(event);
    return key == null || taken.add(key);
  }

  return <UnifiedEvent>[
    ...postEvents.where(first),
    ...calendarEvents.where((UnifiedEvent e) => e.isEditorial).where(first),
    ...calendarEvents.where((UnifiedEvent e) => !e.isEditorial).where(first),
  ];
}

/// Applies the shared source selection before comparing equivalent entries.
List<UnifiedEvent> selectAndMergeEvents(
  Iterable<UnifiedEvent> events,
  Set<String>? sourceKeys,
) {
  final posts = <UnifiedEvent>[];
  final calendars = <UnifiedEvent>[];
  for (final event in events) {
    if (sourceKeys != null && !event.matchesSelectedSources(sourceKeys)) {
      continue;
    }
    (event.kind == UnifiedEventKind.postEvent ? posts : calendars).add(event);
  }
  return mergeEventSources(postEvents: posts, calendarEvents: calendars);
}
