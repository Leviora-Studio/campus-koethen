// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import '../../core/cache/encrypted_box.dart';
import '../nextcloud/domain/nextcloud_contact_image.dart';
import 'contact_card.dart';
import 'contact_image_service.dart';

typedef ContactProfile = ({ContactCard card, Uint8List? picture});
const maxContactCategoryLength = 40;

bool isContactCategory(String label) =>
    label.length <= maxContactCategoryLength &&
    !RegExp(r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]').hasMatch(label);

class SavedContact {
  const SavedContact({
    required this.id,
    required this.card,
    this.category,
    this.savedAt,
  });

  final String id;
  final ContactCard card;
  final String? category;

  /// When the card was first saved; `null` for cards saved before the app
  /// kept this.
  final DateTime? savedAt;

  bool matches(String query) {
    final terms = _searchText(query).trim().split(RegExp(r'\s+'));
    final text = _searchText([...card.fields.values, ?category].join(' '));
    return terms.every(text.contains);
  }
}

List<String> contactCategories(Iterable<SavedContact> contacts) {
  final labels = <String, String>{};
  for (final contact in contacts) {
    if (contact.category case final category?) {
      labels.putIfAbsent(category.toLowerCase(), () => category);
    }
  }
  return (labels.keys.toList()..sort()).map((key) => labels[key]!).toList();
}

/// The orders the saved cards can be shown in.
enum ContactSort {
  newest('newest'),
  oldest('oldest'),
  nameAscending('name'),
  nameDescending('name-desc');

  const ContactSort(this.storageValue);

  final String storageValue;

  static ContactSort fromStorage(String? value) {
    for (final sort in values) {
      if (sort.storageValue == value) return sort;
    }
    return newest;
  }
}

/// [contacts] in the order of [sort], as a new list. Names compare without
/// regard to case or umlauts; cards without a saved time follow the dated
/// ones, by name.
List<SavedContact> sortContacts(
  Iterable<SavedContact> contacts,
  ContactSort sort, {
  required String Function(SavedContact contact) label,
}) {
  final keys = {for (final c in contacts) c.id: _searchText(label(c))};
  int byName(SavedContact a, SavedContact b) {
    final order = keys[a.id]!.compareTo(keys[b.id]!);
    return order != 0 ? order : a.id.compareTo(b.id);
  }

  int byTime(SavedContact a, SavedContact b, {required bool newest}) {
    final (at, bt) = (a.savedAt, b.savedAt);
    if (at == null || bt == null) {
      if (at != bt) return at == null ? 1 : -1;
      return byName(a, b);
    }
    final order = newest ? bt.compareTo(at) : at.compareTo(bt);
    return order != 0 ? order : byName(a, b);
  }

  return contacts.toList()..sort(
    (a, b) => switch (sort) {
      ContactSort.newest => byTime(a, b, newest: true),
      ContactSort.oldest => byTime(a, b, newest: false),
      ContactSort.nameAscending => byName(a, b),
      ContactSort.nameDescending => byName(b, a),
    },
  );
}

String _searchText(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'\u0308'), '')
    .replaceAll('ä', 'a')
    .replaceAll('ö', 'o')
    .replaceAll('ü', 'u')
    .replaceAll('ß', 'ss');

class ContactCardStore implements ContactImageJournal {
  ContactCardStore(this._box);

  final EncryptedBox _box;
  Future<void> _contactWrites = Future.value();

  static const _profileKey = 'profile';
  static const _contactPrefix = 'contact/';
  static const _sharedImagePrefix = 'publication-v3/';
  static const _hiddenImagePrefix = 'publication-v2/';
  static const _legacyImagePrefix = 'publication/';

  String _imagePrefix(ContactImageFolder folder) => switch (folder) {
    ContactImageFolder.legacy => _legacyImagePrefix,
    ContactImageFolder.hidden => _hiddenImagePrefix,
    ContactImageFolder.shared => _sharedImagePrefix,
  };

  Future<ContactProfile> readProfile() async {
    final data = await _read(_profileKey);
    final Object? fields = data?['fields'];
    return (
      card: ContactCard(
        fields is Map<String, dynamic> ? ContactCard.parseFields(fields) : {},
      ),
      picture: _picture(data),
    );
  }

  Future<void> saveProfile(ContactProfile profile) => _write(_profileKey, {
    'fields': profile.card.fieldData,
    if (profile.picture case final picture?) 'picture': base64Encode(picture),
  });

  Future<List<SavedContact>> readContacts() async {
    final result = <SavedContact>[];
    for (final key in await _box.keysChecked()) {
      if (!key.startsWith(_contactPrefix)) continue;
      final data = await _read(key);
      if (data?['payload'] case final String payload) {
        final ContactCard card;
        try {
          card = ContactCard.decode(payload, allowEmptyLegacy: true);
        } on FormatException {
          // One card that no longer validates (stricter rules, a damaged
          // entry) must not take every other saved contact down with it.
          continue;
        }
        final category = data?['category'];
        final savedAt = data?['savedAt'];
        result.add(
          SavedContact(
            id: key.substring(_contactPrefix.length),
            card: card,
            category:
                category is String &&
                    category.isNotEmpty &&
                    isContactCategory(category)
                ? category
                : null,
            savedAt: savedAt is int && savedAt > 0
                ? DateTime.fromMillisecondsSinceEpoch(savedAt, isUtc: true)
                : null,
          ),
        );
      }
    }
    return result.reversed.toList();
  }

  Future<Uint8List?> readPicture(String id) async =>
      _picture(await _read('$_contactPrefix$id'));

  /// Saves [card] under [id]. The time of the first save is kept, so saving
  /// a card again does not move it in the "newest first" order.
  Future<void> saveContact(
    String id,
    ContactCard card,
    Uint8List? picture, {
    DateTime? now,
  }) => _writeContact(() async {
    final key = '$_contactPrefix$id';
    final current = await _read(key);
    final savedAt = current?['savedAt'];
    await _write(key, {
      'payload': card.encode(),
      if (picture != null) 'picture': base64Encode(picture),
      if (current?['category'] case final String category) 'category': category,
      'savedAt': savedAt is int && savedAt > 0
          ? savedAt
          : (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
    });
  });

  Future<void> setCategory(String id, String label) => _writeContact(() async {
    final category = label.trim();
    if (!isContactCategory(category)) throw const FormatException();
    final key = '$_contactPrefix$id';
    final data = await _read(key);
    if (data == null) throw const EncryptedBoxUnavailable();
    if (category.isEmpty) {
      data.remove('category');
    } else {
      data['category'] = category;
    }
    await _write(key, data);
  });

  Future<void> deleteContact(String id) =>
      _writeContact(() => _box.deleteChecked('$_contactPrefix$id'));

  Future<void> _writeContact(Future<void> Function() change) {
    final result = _contactWrites.then((_) => change());
    _contactWrites = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<List<ContactImageRecord>> readImages() async {
    final records = <ContactImageRecord>[];
    for (final key in await _box.keysChecked()) {
      final ContactImageFolder folder;
      if (key.startsWith(_sharedImagePrefix)) {
        folder = ContactImageFolder.shared;
      } else if (key.startsWith(_hiddenImagePrefix)) {
        folder = ContactImageFolder.hidden;
      } else if (key.startsWith(_legacyImagePrefix)) {
        folder = ContactImageFolder.legacy;
      } else {
        continue;
      }
      final filename = key.substring(_imagePrefix(folder).length);
      final data = await _read(key);
      final owner = data?['owner'];
      final expiry = data?['expiry'];
      final id = data?['shareId'];
      final parsedExpiry = expiry is String
          ? ContactImageExpiry.parse(expiry)
          : null;
      if (!isContactImageName(filename) ||
          owner is! String ||
          owner.isEmpty ||
          (expiry != null && parsedExpiry == null) ||
          (id != null && (id is! int || id <= 0))) {
        continue;
      }
      records.add(
        ContactImageRecord(
          owner: owner,
          filename: filename,
          folder: folder,
          expiry: parsedExpiry,
          shareId: id as int?,
          etag: contactImageEtag(data?['etag']),
        ),
      );
    }
    return records;
  }

  @override
  Future<void> putImage(ContactImageRecord record) =>
      _write('${_imagePrefix(record.folder)}${record.filename}', {
        'owner': record.owner,
        if (record.expiry case final expiry?) 'expiry': expiry.storageValue,
        'shareId': ?record.shareId,
        'etag': ?record.etag,
      });

  @override
  Future<void> deleteImage(ContactImageRecord record) =>
      _box.deleteChecked('${_imagePrefix(record.folder)}${record.filename}');

  Future<Map<String, Object?>?> _read(String key) async {
    final raw = await _box.readChecked(key);
    if (raw == null) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      throw const EncryptedBoxUnavailable();
    }
    throw const EncryptedBoxUnavailable();
  }

  Future<void> _write(String key, Map<String, Object?> value) async {
    if (!await _box.writeChecked(key, jsonEncode(value))) {
      throw const EncryptedBoxUnavailable();
    }
  }

  Uint8List? _picture(Map<String, Object?>? data) {
    final encoded = data?['picture'];
    if (encoded is! String ||
        encoded.length > ((maxContactImageBytes + 2) ~/ 3) * 4) {
      return null;
    }
    try {
      return base64Decode(encoded);
    } on FormatException {
      throw const EncryptedBoxUnavailable();
    }
  }
}
