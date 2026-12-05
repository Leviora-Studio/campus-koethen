// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import '../nextcloud/domain/nextcloud_contact_image.dart';

enum ContactField {
  name(96),
  study(120),
  email(160),
  phone(40),
  profile(320),
  webex(320);

  const ContactField(this.maxLength);

  final int maxLength;

  bool accepts(String value) {
    if (!_cleanText(value, maxLength)) return false;
    return switch (this) {
      name || study => true,
      email => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value),
      phone => RegExp(r'^\+?[0-9][0-9 ()/.-]*$').hasMatch(value),
      profile => _httpsUri(value) != null,
      webex => _isWebex(_httpsUri(value)),
    };
  }
}

class ContactCard {
  ContactCard(Map<ContactField, String> fields, {this.imageLink, this.talkId})
    : fields = Map.unmodifiable(fields) {
    if (fields.entries.any((entry) => !entry.key.accepts(entry.value)) ||
        (imageLink != null && publicContactImageUri(imageLink!) == null) ||
        (talkId != null && !isContactTalkId(talkId!))) {
      throw const FormatException('Invalid contact card');
    }
  }

  static const _prefix = 'CKC:1:';
  static const _maxBytes = 1250;
  static const _keys = {
    'name',
    'study',
    'email',
    'phone',
    'profile',
    'webex',
    'image',
    'talk',
  };

  final Map<ContactField, String> fields;
  final String? imageLink;
  final String? talkId;

  Map<String, String> get fieldData => {
    for (final entry in fields.entries) entry.key.name: entry.value,
  };

  ContactCard select(
    Set<ContactField> selected, {
    String? imageLink,
    String? talkId,
  }) => ContactCard(
    {
      for (final field in ContactField.values)
        if (selected.contains(field) && fields.containsKey(field))
          field: fields[field]!,
    },
    imageLink: imageLink,
    talkId: talkId,
  );

  String encode() {
    final values = <String, String>{
      ...fieldData,
      'image': ?imageLink,
      'talk': ?talkId,
    };
    final payload = '$_prefix${jsonEncode(values)}';
    if (values.isEmpty || utf8.encode(payload).length > _maxBytes) {
      throw const FormatException('Invalid contact card size');
    }
    return payload;
  }

  static ContactCard decode(String payload) {
    if (!payload.startsWith(_prefix) ||
        payload.length > _maxBytes ||
        utf8.encode(payload).length > _maxBytes) {
      throw const FormatException('Invalid contact card envelope');
    }
    // Avoid propagating a JSON exception containing the original contact data.
    try {
      final Object? values = jsonDecode(payload.substring(_prefix.length));
      if (values is! Map<String, dynamic> ||
          values.isEmpty ||
          values.entries.any(
            (entry) => !_keys.contains(entry.key) || entry.value is! String,
          )) {
        throw const FormatException();
      }
      return ContactCard(
        parseFields(values),
        imageLink: values['image'] as String?,
        talkId: values['talk'] as String?,
      );
    } on FormatException {
      throw const FormatException('Invalid contact card');
    }
  }

  static Map<ContactField, String> parseFields(Map<String, Object?> values) => {
    for (final field in ContactField.values)
      if (values[field.name] case final String value) field: value,
  };
}

bool isContactTalkId(String id) =>
    _cleanText(id, 128) &&
    id != '.' &&
    id != '..' &&
    RegExp(r'^[\p{L}\p{M}\p{N}_.@+-]+$', unicode: true).hasMatch(id);

bool _cleanText(String value, int maxLength) =>
    value.isNotEmpty &&
    value.length <= maxLength &&
    value.trim() == value &&
    !RegExp(r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]').hasMatch(value);

Uri? _httpsUri(String value) {
  if (!_cleanText(value, 320) || RegExp(r'[\s\\]').hasMatch(value)) return null;
  final authority = RegExp(r'^https://([^/?#]+)').firstMatch(value)?.group(1);
  if (authority == null || authority.contains('@')) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.port != 443 ||
      !RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(uri.host)) {
    return null;
  }
  return uri;
}

bool _isWebex(Uri? uri) =>
    uri != null &&
    (uri.host == 'webex.com' || uri.host.endsWith('.webex.com')) &&
    uri.pathSegments.isNotEmpty &&
    uri.pathSegments.first.isNotEmpty;
