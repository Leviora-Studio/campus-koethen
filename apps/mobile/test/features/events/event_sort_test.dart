// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/events/domain/event_sort.dart';
import 'package:campus_koethen/features/events/domain/unified_event.dart';
import 'package:flutter_test/flutter_test.dart';

UnifiedEvent ev(
  String ref, {
  required DateTime start,
  DateTime? publishedAt,
  bool allDay = false,
  String title = 'Event',
  UnifiedEventKind kind = UnifiedEventKind.postEvent,
}) => UnifiedEvent(
  eventRef: ref,
  kind: kind,
  title: title,
  start: start,
  allDay: allDay,
  publishedAt: publishedAt,
);

List<String> refs(List<UnifiedEvent> events) =>
    events.map((UnifiedEvent e) => e.eventRef).toList();

void main() {
  test('orders by start regardless of when an event was announced', () {
    final events = [
      ev(
        'late',
        start: DateTime(2026, 11, 12),
        publishedAt: DateTime(2026, 11, 1),
      ),
      ev(
        'early',
        start: DateTime(2026, 11, 10),
        publishedAt: DateTime(2026, 11, 5),
      ),
    ];
    expect(sortedUnifiedEvents(events).map((event) => event.eventRef), [
      'early',
      'late',
    ]);
    expect(events.first.eventRef, 'late');
  });
}
