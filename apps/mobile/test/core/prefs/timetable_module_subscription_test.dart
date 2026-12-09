// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('round-trips ids that need escaping', () {
    const TimetableModuleSubscription subscription =
        TimetableModuleSubscription(groupId: 'a|b', moduleKey: 'Mathe 1 %');

    expect(
      TimetableModuleSubscription.fromStorage(subscription.storageValue),
      subscription,
    );
  });

  test('a stored value that cannot be decoded is dropped, not thrown', () {
    // `%zz` is no escape at all (ArgumentError), `%FF` no UTF-8
    // (FormatException). Either would otherwise fail every start of the
    // settings.
    expect(TimetableModuleSubscription.fromStorage('%zz|modul'), isNull);
    expect(TimetableModuleSubscription.fromStorage('gruppe|%zz'), isNull);
    expect(TimetableModuleSubscription.fromStorage('%FF|modul'), isNull);
  });
}
