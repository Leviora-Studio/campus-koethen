// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:enough_mail/enough_mail.dart';

/// A `Content-ID` in the form the HTML references it: without the angle
/// brackets of the header and in lower case (`cid:` URLs are matched without
/// regard to case by every common mail client). Null for a blank value.
String? normalizeContentId(String? value) {
  if (value == null) return null;
  String id = value.trim();
  if (id.startsWith('<')) id = id.substring(1);
  if (id.endsWith('>')) id = id.substring(0, id.length - 1);
  id = id.trim().toLowerCase();
  return id.isEmpty ? null : id;
}

/// The part of [message] whose `Content-ID` is [id] (already normalised, see
/// [normalizeContentId]), or null.
///
/// `MimeMessage.getPartWithContentId` of enough_mail 2.1.7 compares the
/// bracketed header value with the bare id and therefore never matches an
/// ordinary `Content-ID: <…>` header — which is why embedded pictures such as
/// signature logos never appeared in the text. This lookup covers both ways
/// a message arrives here: downloaded whole (`BODY[]`, the part headers are
/// present) and assembled from individually fetched parts, where only the
/// `BODYSTRUCTURE` knows each part's id.
MimePart? findMimePartByContentId(MimeMessage message, String id) {
  for (final MimePart part in message.allPartsFlat) {
    if (normalizeContentId(part.getHeaderValue('content-id')) == id) {
      return part;
    }
  }
  final BodyPart? structure = message.body;
  if (structure == null) return null;
  final String? fetchId = _fetchIdWithContentId(structure, id);
  return fetchId == null ? null : message.getPart(fetchId);
}

String? _fetchIdWithContentId(BodyPart part, String id) {
  if (normalizeContentId(part.cid) == id) return part.fetchId;
  for (final BodyPart child in part.parts ?? const <BodyPart>[]) {
    final String? match = _fetchIdWithContentId(child, id);
    if (match != null) return match;
  }
  return null;
}
