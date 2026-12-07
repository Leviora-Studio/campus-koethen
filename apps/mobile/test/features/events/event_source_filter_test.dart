// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/events/application/event_source_filter.dart';
import 'package:flutter_test/flutter_test.dart';

EventSourceOption option(String key) => EventSourceOption(key: key, label: key);

void main() {
  group('EventSourceFilterRules.reconcile', () {
    test('selects every available source on first use', () {
      final EventSourceFilterState state = EventSourceFilterRules.reconcile(
        EventSourceFilterState.empty,
        <EventSourceOption>[option('campus'), option('calendar:sport')],
      );

      expect(state.selectedKeys, <String>{'campus', 'calendar:sport'});
    });

    test('keeps a vanished source selected until it comes back', () {
      EventSourceFilterState state = EventSourceFilterRules.reconcile(
        EventSourceFilterState.empty,
        <EventSourceOption>[option('campus'), option('calendar:sport')],
      );

      // The calendar is missing for a while (a refused feed, an editor
      // switching it off for a day) …
      final List<EventSourceOption> offered = <EventSourceOption>[
        option('campus'),
      ];
      state = EventSourceFilterRules.reconcile(state, offered);
      expect(state.selectedKeys, <String>{'campus', 'calendar:sport'});
      expect(
        EventSourceFilterRules.effectiveSelection(
          available: offered,
          selected: state.selectedKeys,
        ),
        <String>{'campus'},
      );

      // … and returns selected, as the reader left it.
      state = EventSourceFilterRules.reconcile(state, <EventSourceOption>[
        option('campus'),
        option('calendar:sport'),
      ]);
      expect(state.selectedKeys, <String>{'campus', 'calendar:sport'});
    });

    test('a deselected source stays off when it comes back', () {
      EventSourceFilterState state = EventSourceFilterRules.reconcile(
        EventSourceFilterState.empty,
        <EventSourceOption>[option('campus'), option('calendar:sport')],
      );
      state = state.copyWith(selectedKeys: const <String>{'campus'});
      state = EventSourceFilterRules.reconcile(state, <EventSourceOption>[
        option('campus'),
      ]);
      state = EventSourceFilterRules.reconcile(state, <EventSourceOption>[
        option('campus'),
        option('calendar:sport'),
      ]);

      expect(state.selectedKeys, <String>{'campus'});
    });

    test('an empty catalogue leaves the state untouched', () {
      final EventSourceFilterState current = EventSourceFilterState(
        seenKeys: const <String>{'campus'},
        selectedKeys: const <String>{'campus'},
      );

      expect(
        EventSourceFilterRules.reconcile(current, const <EventSourceOption>[]),
        current,
      );
    });
  });
}
