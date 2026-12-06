// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_providers.dart';
import 'package:campus_koethen/features/contact_card/contact_card_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Demo data only.

SavedContact _card(String id, String name, int? day) => SavedContact(
  id: id,
  card: ContactCard({ContactField.name: name}),
  savedAt: day == null ? null : DateTime.utc(2026, 12, day),
);

String _name(SavedContact contact) => contact.card.fields[ContactField.name]!;

final List<SavedContact> _cards = [
  _card('a', 'Demo Bert', 2),
  _card('b', 'Demo Änne', 3),
  _card('c', 'Demo Carla', null),
  _card('d', 'demo anton', 1),
  _card('e', 'Demo Bruno', null),
];

List<String> _ids(ContactSort sort) =>
    sortContacts(_cards, sort, label: _name).map((c) => c.id).toList();

void main() {
  test('newest and oldest go by the time saved; undated cards go last', () {
    expect(_ids(ContactSort.newest), ['b', 'a', 'd', 'e', 'c']);
    expect(_ids(ContactSort.oldest), ['d', 'a', 'b', 'e', 'c']);
  });

  test('names sort without regard to case or umlauts', () {
    expect(_ids(ContactSort.nameAscending), ['b', 'd', 'a', 'e', 'c']);
    expect(_ids(ContactSort.nameDescending), ['c', 'e', 'a', 'd', 'b']);
  });

  test('sorting leaves the given list as it was', () {
    final List<SavedContact> given = List.of(_cards);
    sortContacts(given, ContactSort.nameAscending, label: _name);
    expect(given.map((c) => c.id), ['a', 'b', 'c', 'd', 'e']);
  });

  test('an unknown stored value falls back to newest first', () {
    expect(ContactSort.fromStorage(null), ContactSort.newest);
    expect(ContactSort.fromStorage('nonsense'), ContactSort.newest);
    for (final ContactSort sort in ContactSort.values) {
      expect(ContactSort.fromStorage(sort.storageValue), sort);
    }
  });

  test('the chosen order survives a restart', () async {
    final InMemoryKeyValueStore store = InMemoryKeyValueStore();
    ProviderContainer container() {
      final ProviderContainer c = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(c.dispose);
      return c;
    }

    final ProviderContainer first = container();
    expect(first.read(contactSortProvider), ContactSort.newest);
    await first
        .read(contactSortProvider.notifier)
        .choose(ContactSort.nameAscending);
    expect(store.getString(PreferenceKeys.contactsSort), 'name');
    expect(container().read(contactSortProvider), ContactSort.nameAscending);
  });
}
