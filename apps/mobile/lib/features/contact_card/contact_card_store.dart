// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import '../../core/cache/encrypted_box.dart';
import '../nextcloud/domain/nextcloud_contact_image.dart';
import 'contact_card.dart';
import 'contact_image_service.dart';

typedef ContactProfile = ({ContactCard card, Uint8List? picture});
typedef SavedContact = ({String id, ContactCard card});

class ContactCardStore implements ContactImageJournal {
  ContactCardStore(this._box);

  final EncryptedBox _box;

  static const _profileKey = 'profile';
  static const _contactPrefix = 'contact/';
  static const _imagePrefix = 'publication/';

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
        result.add((
          id: key.substring(_contactPrefix.length),
          card: ContactCard.decode(payload, allowEmptyLegacy: true),
        ));
      }
    }
    return result.reversed.toList();
  }

  Future<Uint8List?> readPicture(String id) async =>
      _picture(await _read('$_contactPrefix$id'));

  Future<void> saveContact(String id, ContactCard card, Uint8List? picture) =>
      _write('$_contactPrefix$id', {
        'payload': card.encode(),
        if (picture != null) 'picture': base64Encode(picture),
      });

  Future<void> deleteContact(String id) =>
      _box.deleteChecked('$_contactPrefix$id');

  @override
  Future<List<ContactImageRecord>> readImages() async {
    final records = <ContactImageRecord>[];
    for (final key in await _box.keysChecked()) {
      if (!key.startsWith(_imagePrefix)) continue;
      final filename = key.substring(_imagePrefix.length);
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
      _write('$_imagePrefix${record.filename}', {
        'owner': record.owner,
        if (record.expiry case final expiry?) 'expiry': expiry.storageValue,
        'shareId': ?record.shareId,
        'etag': ?record.etag,
      });

  @override
  Future<void> deleteImage(ContactImageRecord record) =>
      _box.deleteChecked('$_imagePrefix${record.filename}');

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
