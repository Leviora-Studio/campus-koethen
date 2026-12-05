// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'nextcloud_account.dart';
import 'nextcloud_profile.dart';

const contactImageDirectory = '/Campus Koethen Kontaktbilder';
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
  const ContactImageExpiry._(this.value, this.date);

  factory ContactImageExpiry.afterCreation(DateTime date) {
    final expiry = DateTime(date.year, date.month, date.day + 3);
    return ContactImageExpiry._(
      expiry.toIso8601String().substring(0, 10),
      expiry,
    );
  }

  static ContactImageExpiry? parse(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
    final date = DateTime.tryParse(value);
    if (date == null || !date.toIso8601String().startsWith('${value}T')) {
      return null;
    }
    return ContactImageExpiry._(value, date);
  }

  final String value;
  final DateTime date;

  bool isDue(DateTime now) =>
      !DateTime(now.year, now.month, now.day).isBefore(date);

  bool matchesServer(Object? expiration) =>
      expiration == value || expiration == '$value 00:00:00';

  @override
  bool operator ==(Object other) =>
      other is ContactImageExpiry && value == other.value;

  @override
  int get hashCode => value.hashCode;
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
