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
  const SavedContact({required this.id, required this.card, this.category});

  final String id;
  final ContactCard card;
  final String? category;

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
  static const _sharedImagePrefix = 'publication-v2/';
  static const _legacyImagePrefix = 'publication/';

  String _imagePrefix(ContactImageFolder folder) => switch (folder) {
    ContactImageFolder.legacy => _legacyImagePrefix,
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
        final category = data?['category'];
        result.add(
          SavedContact(
            id: key.substring(_contactPrefix.length),
            card: ContactCard.decode(payload, allowEmptyLegacy: true),
            category:
                category is String &&
                    category.isNotEmpty &&
                    isContactCategory(category)
                ? category
                : null,
          ),
        );
      }
    }
    return result.reversed.toList();
  }

  Future<Uint8List?> readPicture(String id) async =>
      _picture(await _read('$_contactPrefix$id'));

  Future<void> saveContact(String id, ContactCard card, Uint8List? picture) =>
      _writeContact(() async {
        final key = '$_contactPrefix$id';
        final current = await _read(key);
        await _write(key, {
          'payload': card.encode(),
          if (picture != null) 'picture': base64Encode(picture),
          if (current?['category'] case final String category)
            'category': category,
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
