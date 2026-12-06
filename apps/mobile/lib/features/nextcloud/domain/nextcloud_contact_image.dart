// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'nextcloud_account.dart';
import 'nextcloud_profile.dart';

/// The app's own folder in the account's files; "ZZ" keeps it at the end
/// of the alphabetical list, out of the way of the person's own folders.
const contactImageParent = '/ZZ-Campus App';
const contactImageDirectory = '$contactImageParent/Freigegebene Bilder';

/// Where a shared copy lives. Copies stay where they were made: revoking
/// and deleting them uses the folder recorded with them.
enum ContactImageFolder {
  /// The first versions' folder.
  legacy('/Campus Koethen Kontaktbilder'),

  /// The hidden folder of the version before "ZZ-Campus App".
  hidden('/.Campus App/Freigegebene Bilder'),
  shared(contactImageDirectory);

  const ContactImageFolder(this.path);

  final String path;
}

const maxContactImageBytes = 2 * 1024 * 1024;

String? contactImageEtag(Object? value) =>
    value is String && RegExp(r'^"[\x21\x23-\x7e]{1,128}"$').hasMatch(value)
    ? value
    : null;

bool isContactImageName(String name) =>
    name.length == 49 &&
    RegExp(r'^contact-card-[a-f0-9]{32}\.png$').hasMatch(name);

Uri? publicContactImageUri(String value) {
  if (!RegExp(
    r'^https://cloud\.hs-anhalt\.de(?::443)?/(?:index\.php/)?s/[a-zA-Z0-9]{4,64}$',
  ).hasMatch(value)) {
    return null;
  }
  final uri = Uri.tryParse(value);
  return uri != null && const NextcloudProfile().allowsPublicShareUri(uri)
      ? uri
      : null;
}

class ContactImageExpiry {
  const ContactImageExpiry._(this.date);

  factory ContactImageExpiry.afterCreation(DateTime date) =>
      ContactImageExpiry._(DateTime(date.year, date.month, date.day + 3));

  static final _format = RegExp(
    r'^(\d{4}-\d{2}-\d{2})(?: (?:00:00:00|23:59:59))?$',
  );

  static ContactImageExpiry? parse(String value) {
    final day = _format.firstMatch(value)?.group(1);
    if (day == null) return null;
    final date = DateTime.tryParse(value);
    if (date == null || !date.toIso8601String().startsWith('${day}T')) {
      return null;
    }
    return ContactImageExpiry._(date);
  }

  final DateTime date;

  /// The OCS request takes a calendar date, without a time.
  String get value => date.toIso8601String().substring(0, 10);

  /// Keep the server-confirmed time for cleanup after a restart.
  String get storageValue =>
      date.toIso8601String().substring(0, 19).replaceFirst('T', ' ');

  bool isDue(DateTime now) => !now.isBefore(date);

  ContactImageExpiry? confirmedBy(Object? expiration) {
    final confirmed = expiration is String ? parse(expiration) : null;
    return confirmed?.value == value ? confirmed : null;
  }

  @override
  bool operator ==(Object other) =>
      other is ContactImageExpiry && date == other.date;

  @override
  int get hashCode => date.hashCode;
}

class NextcloudContactShare {
  const NextcloudContactShare({
    required this.link,
    required this.expiry,
    required this.shareId,
  });

  final Uri link;
  final ContactImageExpiry expiry;
  final int shareId;
}

abstract interface class NextcloudContactImages {
  Future<String?> uploadContactImage(
    NextcloudCredential account,
    String filename,
    Uint8List bytes,
  );

  Future<NextcloudContactShare> shareContactImage(
    NextcloudCredential account,
    String filename,
    ContactImageExpiry expiry,
  );

  Future<void> revokeContactImageShare(
    NextcloudCredential account,
    int shareId,
  );
  Future<void> deleteContactImage(
    NextcloudCredential account,
    String filename, {
    String? expectedEtag,
    ContactImageFolder folder = ContactImageFolder.shared,
  });
  Future<Uint8List> downloadContactImage(Uri link);
}

// Validate dimensions before handing untrusted PNG data to the image codec.
bool isBoundedContactPng(Uint8List bytes) {
  const header = [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82];
  if (bytes.length < 45 || bytes.length > maxContactImageBytes) return false;
  for (var index = 0; index < header.length; index++) {
    if (bytes[index] != header[index]) return false;
  }
  final data = ByteData.sublistView(bytes);
  final width = data.getUint32(16);
  final height = data.getUint32(20);
  return width >= 1 && width <= 512 && height == width;
}
