// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:enough_mail/enough_mail.dart';

import '../domain/mail_credentials.dart' as domain;
import '../domain/mail_message.dart' as model;

/// Builds the MIME message for an outgoing message, including attachments.
///
/// Pure and network-free — the single place both the SMTP send and the
/// best-effort Sent-folder copy get their bytes from, so the two are always
/// built from exactly the same [model.OutgoingMessage] the same way. From is
/// ALWAYS the account address; [domain.MailCredentials.displayName], if
/// given, becomes only the friendly label (`"Name" <address>`).
///
/// Mirrors `MessageBuilder.buildSimpleTextMessage`'s exact defaults
/// (`CharacterSet.utf8`, `TransferEncoding.quotedPrintable` for the text
/// part) so switching from the simple builder to the imperative one changes
/// nothing about the plain-text case. Binary attachments are added with
/// `addBinary`, which defaults to `TransferEncoding.base64` — the standard,
/// expected encoding for arbitrary binary content.
MimeMessage buildOutgoingMime(
  domain.MailCredentials credentials,
  model.OutgoingMessage message,
) {
  final model.MailAttachmentBudgetIssue? budgetIssue = model
      .mailAttachmentBudgetIssue(message.attachments);
  if (budgetIssue != null) {
    throw model.MailAttachmentLimitException(budgetIssue);
  }
  final String safeSenderAddress = _validatedAddress(credentials.emailAddress);
  final String safeDisplayName =
      sanitizeDisplayName(credentials.displayName) ?? '';
  final MessageBuilder builder = MessageBuilder()
    ..from = <MailAddress>[MailAddress(safeDisplayName, safeSenderAddress)]
    ..to = message.to
        .map((String address) => MailAddress('', _validatedAddress(address)))
        .toList(growable: false)
    ..cc = message.cc
        .map((String address) => MailAddress('', _validatedAddress(address)))
        .toList(growable: false)
    ..subject = headerSafe(message.subject);

  final String? html = message.html;
  if (html == null) {
    builder
      ..text = message.text
      ..characterSet = CharacterSet.utf8
      ..transferEncoding = TransferEncoding.quotedPrintable;
  } else {
    _addFormattedBody(builder, message, html);
  }

  for (final model.OutgoingAttachment attachment in message.attachments) {
    builder.addBinary(
      attachment.bytes,
      _safeMediaType(attachment.mediaType),
      filename: _safeFilename(attachment.filename),
    );
  }

  return builder.buildMimeMessage();
}

/// [value] without the control characters that would end a header line.
///
/// A reply or forward carries text from the received message into headers:
/// the subject, and the name and type of a forwarded file. An encoded word
/// may decode to CR LF, and enough_mail writes a plain-ASCII value into the
/// header unchanged, so a received subject could otherwise add a `Reply-To`
/// (or a whole body) to the mail sent from the student's own account. Each
/// run of control characters becomes one space; nothing else changes.
String headerSafe(String value) =>
    value.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ');

final RegExp _controlChars = RegExp(r'[\x00-\x1f\x7f]');

String _validatedAddress(String address) {
  final String trimmed = address.trim();
  if (trimmed.isEmpty ||
      _controlChars.hasMatch(trimmed) ||
      !domain.isValidEmailAddress(trimmed)) {
    throw const FormatException('Invalid mail address');
  }
  return trimmed;
}

/// Sanitizes an optional sender display name for safe use inside a MIME `From`
/// header (no control characters, quotes, backslashes, or angle brackets).
String? sanitizeDisplayName(String? value) {
  if (value == null) return null;
  final String cleaned = headerSafe(value)
      .replaceAll(RegExp(r'["\\<>]'), '')
      .trim();
  if (cleaned.isEmpty) return null;
  return cleaned.length <= 128 ? cleaned : cleaned.substring(0, 128).trim();
}

final RegExp _bareMediaTypePattern = RegExp(
  r'^[A-Za-z0-9!#$&^_.+-]+/[A-Za-z0-9!#$&^_.+-]+$',
);

MediaType _safeMediaType(String value) {
  final String cleaned = headerSafe(value).trim();
  if (_bareMediaTypePattern.hasMatch(cleaned)) {
    return MediaType.fromText(cleaned);
  }
  return MediaType.fromSubtype(MediaSubtype.applicationOctetStream);
}

String _safeFilename(String value) {
  final String cleaned = headerSafe(value)
      .replaceAll(RegExp(r'["\\]'), '_')
      .trim();
  return cleaned.isEmpty ? 'attachment' : cleaned;
}

String _safeContentId(String value) =>
    headerSafe(value).replaceAll(RegExp(r'[<>"\\\s]+'), '');

/// The text and the HTML as alternatives of one another; the HTML together
/// with its pictures (`multipart/related`) when it shows any. Without files
/// the alternatives are the message itself, otherwise its first part, ahead
/// of the files.
void _addFormattedBody(
  MessageBuilder builder,
  model.OutgoingMessage message,
  String html,
) {
  final PartBuilder alternatives;
  if (message.attachments.isEmpty) {
    builder.setContentType(MediaSubtype.multipartAlternative.mediaType);
    alternatives = builder;
  } else {
    alternatives = builder.addMultipartAlternative();
  }
  alternatives.addTextPlain(
    message.text,
    transferEncoding: TransferEncoding.quotedPrintable,
  );
  if (message.inlineImages.isEmpty) {
    alternatives.addTextHtml(
      html,
      transferEncoding: TransferEncoding.quotedPrintable,
    );
    return;
  }
  final PartBuilder related = alternatives.addPart(
    mediaSubtype: MediaSubtype.multipartRelated,
  );
  related.addTextHtml(html, transferEncoding: TransferEncoding.quotedPrintable);
  for (final model.OutgoingInlineImage image in message.inlineImages) {
    related
        .addBinary(
          image.bytes,
          _safeMediaType(image.mediaType),
          disposition: ContentDispositionHeader.from(ContentDisposition.inline),
        )
        // The id comes from the quoted message's `cid:` reference.
        .setHeader('Content-ID', '<${_safeContentId(image.contentId)}>');
  }
}
