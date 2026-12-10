// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/features/mail/data/mail_mime_builder.dart';
import 'package:campus_koethen/features/mail/domain/mail_credentials.dart';
import 'package:campus_koethen/features/mail/domain/mail_message.dart'
    show
        MailAttachmentLimitException,
        MailAttachmentLimits,
        OutgoingAttachment,
        OutgoingInlineImage,
        OutgoingMessage;
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter_test/flutter_test.dart';

const MailCredentials _creds = MailCredentials(
  emailAddress: 'stud@hs-anhalt.de',
  password: 'irrelevant',
);

void main() {
  group('buildOutgoingMime', () {
    test('builds a plain-text message with no attachments', () {
      const OutgoingMessage message = OutgoingMessage(
        to: <String>['x@y.de'],
        subject: 'Hi',
        text: 'Body',
      );

      final MimeMessage mime = buildOutgoingMime(_creds, message);

      expect(mime.decodeSubject(), 'Hi');
      expect(mime.decodeTextPlainPart()?.trim(), 'Body');
      expect(mime.findContentInfo(), isEmpty);
    });

    test(
      'attaches a single file with exact bytes, filename and media type',
      () {
        final Uint8List bytes = Uint8List.fromList(
          List<int>.generate(300, (int i) => i % 256),
        );
        final OutgoingMessage message = OutgoingMessage(
          to: const <String>['x@y.de'],
          subject: 'Hi',
          text: 'Body',
          attachments: <OutgoingAttachment>[
            OutgoingAttachment(
              filename: 'bild.png',
              mediaType: 'image/png',
              bytes: bytes,
            ),
          ],
        );

        final MimeMessage mime = buildOutgoingMime(_creds, message);

        final List<ContentInfo> infos = mime.findContentInfo();
        expect(infos, hasLength(1));
        expect(infos.single.fileName, 'bild.png');
        expect(infos.single.mediaType?.text, 'image/png');
        final Uint8List? decoded = mime
            .getPart(infos.single.fetchId)
            ?.decodeContentBinary();
        expect(decoded, bytes);
        // The body text must still be there alongside the attachment.
        expect(mime.decodeTextPlainPart()?.trim(), 'Body');
      },
    );

    test('attaches multiple files, each byte-for-byte intact', () {
      final Uint8List a = Uint8List.fromList(<int>[10, 20, 30]);
      final Uint8List b = Uint8List.fromList(
        List<int>.generate(1000, (int i) => (i * 7) % 256),
      );
      final OutgoingMessage message = OutgoingMessage(
        to: const <String>['x@y.de'],
        subject: 'Hi',
        text: 'Body',
        attachments: <OutgoingAttachment>[
          OutgoingAttachment(
            filename: 'a.txt',
            mediaType: 'text/plain',
            bytes: a,
          ),
          OutgoingAttachment(
            filename: 'b.bin',
            mediaType: 'application/octet-stream',
            bytes: b,
          ),
        ],
      );

      final MimeMessage mime = buildOutgoingMime(_creds, message);

      final List<ContentInfo> infos = mime.findContentInfo();
      expect(infos, hasLength(2));
      final Map<String, ContentInfo> byName = <String, ContentInfo>{
        for (final ContentInfo info in infos) info.fileName!: info,
      };
      expect(mime.getPart(byName['a.txt']!.fetchId)?.decodeContentBinary(), a);
      expect(mime.getPart(byName['b.bin']!.fetchId)?.decodeContentBinary(), b);
      expect(byName['a.txt']!.mediaType?.text, 'text/plain');
      expect(byName['b.bin']!.mediaType?.text, 'application/octet-stream');
    });

    test(
      'the sender is always the account address, never an attacker input',
      () {
        const MailCredentials named = MailCredentials(
          emailAddress: 'stud@hs-anhalt.de',
          password: 'irrelevant',
          displayName: 'Max Mustermensch',
        );
        const OutgoingMessage message = OutgoingMessage(
          to: <String>['x@y.de'],
          subject: 'Hi',
          text: 'Body',
        );

        final MimeMessage mime = buildOutgoingMime(named, message);

        final MailAddress? from = mime.from?.firstOrNull;
        expect(from?.email, 'stud@hs-anhalt.de');
        expect(from?.personalName, 'Max Mustermensch');
      },
    );

    test(
      'building twice from the same message yields identical attachment bytes',
      () {
        final Uint8List bytes = Uint8List.fromList(<int>[9, 8, 7, 6, 5]);
        final OutgoingMessage message = OutgoingMessage(
          to: const <String>['x@y.de'],
          subject: 'Hi',
          text: 'Body',
          attachments: <OutgoingAttachment>[
            OutgoingAttachment(
              filename: 'a.bin',
              mediaType: 'application/octet-stream',
              bytes: bytes,
            ),
          ],
        );

        // This is exactly what send() and appendToSent() each do: build fresh
        // from the same OutgoingMessage, so the SMTP send and the Sent copy
        // carry identical attachment content.
        final MimeMessage first = buildOutgoingMime(_creds, message);
        final MimeMessage second = buildOutgoingMime(_creds, message);

        final Uint8List? firstBytes = first
            .getPart(first.findContentInfo().single.fetchId)
            ?.decodeContentBinary();
        final Uint8List? secondBytes = second
            .getPart(second.findContentInfo().single.fetchId)
            ?.decodeContentBinary();
        expect(firstBytes, bytes);
        expect(secondBytes, bytes);
      },
    );
  });

  group('buildOutgoingMime header safety', () {
    // A reply or forward pre-fills the subject from the received message and
    // forwards attachment names as they arrived. Both are attacker-controlled:
    // an encoded word can decode to CR LF, and enough_mail writes an ASCII
    // value into the header as it is.
    List<String> headerLines(MimeMessage mime) =>
        mime.renderMessage().split('\r\n\r\n').first.split('\r\n');

    test('a line break in the subject cannot add a header', () {
      const OutgoingMessage message = OutgoingMessage(
        to: <String>['x@y.de'],
        subject: 'Re: Hallo\r\nReply-To: evil@example.test',
        text: 'Body',
      );

      final MimeMessage mime = buildOutgoingMime(_creds, message);

      expect(
        headerLines(mime).where((String l) => l.startsWith('Reply-To')),
        isEmpty,
      );
      expect(mime.decodeSubject(), 'Re: Hallo Reply-To: evil@example.test');
    });

    test('a line break in a forwarded file name cannot add a header', () {
      final OutgoingMessage message = OutgoingMessage(
        to: const <String>['x@y.de'],
        subject: 'Fwd',
        text: 'Body',
        attachments: <OutgoingAttachment>[
          OutgoingAttachment(
            filename: 'a.pdf"\r\nX-Evil: 1',
            mediaType: 'application/pdf\r\nX-Evil-Type: 1',
            bytes: Uint8List.fromList(<int>[1, 2, 3]),
          ),
        ],
      );

      final String rendered = buildOutgoingMime(
        _creds,
        message,
      ).renderMessage();

      expect(rendered, isNot(contains('\r\nX-Evil: 1')));
      expect(rendered, isNot(contains('\r\nX-Evil-Type: 1')));
    });

    test('a line break in a quoted picture cannot add a header', () {
      final OutgoingMessage message = OutgoingMessage(
        to: const <String>['x@y.de'],
        subject: 'Re',
        text: 'Body',
        html: '<p>Body</p><img src="cid:demo">',
        inlineImages: <OutgoingInlineImage>[
          OutgoingInlineImage(
            contentId: 'demo\nX-Evil-Cid: 1',
            mediaType: 'image/png\rX-Evil-Media: 1',
            bytes: Uint8List.fromList(<int>[1, 2, 3]),
          ),
        ],
      );

      final String rendered = buildOutgoingMime(
        _creds,
        message,
      ).renderMessage();

      expect(rendered, isNot(contains('\nX-Evil-Cid: 1')));
      expect(rendered, isNot(contains('\rX-Evil-Media: 1')));
    });

    test('quotes, backslashes and MIME parameters in attachment or inline metadata '
        'cannot inject extra header parameters', () {
      final OutgoingMessage message = OutgoingMessage(
        to: const <String>['x@y.de'],
        subject: 'Fwd',
        text: 'Body',
        html: '<p>Body</p><img src="cid:demo">',
        inlineImages: <OutgoingInlineImage>[
          OutgoingInlineImage(
            contentId: 'demo><evil"\\',
            mediaType: 'image/png; name="evil.exe"',
            bytes: Uint8List.fromList(<int>[1, 2, 3]),
          ),
        ],
        attachments: <OutgoingAttachment>[
          OutgoingAttachment(
            filename: 'a"; filename="evil.exe',
            mediaType: 'application/pdf; name="evil.exe"',
            bytes: Uint8List.fromList(<int>[1, 2, 3]),
          ),
        ],
      );

      final String rendered = buildOutgoingMime(
        _creds,
        message,
      ).renderMessage();

      expect(rendered, isNot(contains('name="evil.exe"')));
      expect(rendered, isNot(contains('filename="evil.exe')));
      expect(rendered, isNot(contains('<demo><evil')));
      expect(isValidEmailAddress('user<bad>@example.test'), isFalse);
      expect(isValidEmailAddress('user;bad@example.test'), isFalse);
      expect(isValidEmailAddress('user,bad@example.test'), isFalse);
      expect(isValidEmailAddress('user"bad"@example.test'), isFalse);
      expect(isValidEmailAddress('user\\bad@example.test'), isFalse);
      expect(isValidEmailAddress('user\r\n@example.test'), isFalse);
      expect(isValidEmailAddress('valid.user+1@hs-anhalt.de'), isTrue);
    });

    test('sanitizes control characters and quotes in sender displayName', () {
      const MailCredentials injected = MailCredentials(
        emailAddress: 'stud@hs-anhalt.de',
        password: 'irrelevant',
        displayName: 'Max"\r\nBcc: victim@example.test\r\nX-Injected: 1',
      );
      const OutgoingMessage message = OutgoingMessage(
        to: <String>['x@y.de'],
        subject: 'Hi',
        text: 'Body',
      );

      final MimeMessage mime = buildOutgoingMime(injected, message);
      final List<String> headers = headerLines(mime);

      expect(headers.where((String l) => l.startsWith('Bcc:')), isEmpty);
      expect(headers.where((String l) => l.startsWith('X-Injected:')), isEmpty);
      expect(mime.from?.single.email, 'stud@hs-anhalt.de');
    });

    test('refuses invalid header addresses in buildOutgoingMime', () {
      const OutgoingMessage badTo = OutgoingMessage(
        to: <String>['x@y.de\r\nBcc: evil@example.test'],
        subject: 'Hi',
        text: 'Body',
      );
      expect(() => buildOutgoingMime(_creds, badTo), throwsFormatException);
    });
  });

  group('buildOutgoingMime with a formatted reply', () {
    final Uint8List banner = Uint8List.fromList(<int>[0x89, 0x50, 0x4E, 0x47]);
    OutgoingMessage reply({List<OutgoingAttachment> files = const []}) =>
        OutgoingMessage(
          to: const <String>['x@y.de'],
          subject: 'Re: Hi',
          text: 'Danke\n\nAm X schrieb Y:\n> Original',
          html:
              '<body><div>Danke</div><blockquote type="cite">'
              '<img src="cid:banner@demo"><p>Original</p></blockquote></body>',
          inlineImages: <OutgoingInlineImage>[
            OutgoingInlineImage(
              contentId: 'banner@demo',
              mediaType: 'image/png',
              bytes: banner,
            ),
          ],
          attachments: files,
        );

    MimeMessage sentAndReceived(OutgoingMessage message) =>
        MimeMessage.parseFromText(
          buildOutgoingMime(_creds, message).renderMessage(),
        );

    MimePart? partWithId(MimeMessage mime, String id) => mime.allPartsFlat
        .where((MimePart p) => p.getHeaderValue('content-id') == '<$id>')
        .firstOrNull;

    test('offers the reply as text and as HTML with its picture', () {
      final MimeMessage mime = sentAndReceived(reply());

      expect(mime.mediaType.sub, MediaSubtype.multipartAlternative);
      expect(mime.decodeTextPlainPart(), contains('> Original'));
      expect(mime.decodeTextHtmlPart(), contains('<blockquote type="cite">'));
      final MimePart? picture = partWithId(mime, 'banner@demo');
      expect(picture?.decodeContentBinary(), banner);
      expect(picture?.mediaType.text, 'image/png');
      expect(
        picture?.getHeaderContentDisposition()?.disposition,
        ContentDisposition.inline,
      );
      expect(
        mime.findContentInfo(),
        isEmpty,
        reason: 'a picture in the text is not an attachment',
      );
    });

    test('keeps files attached next to the formatted reply', () {
      final Uint8List file = Uint8List.fromList(<int>[1, 2, 3]);
      final MimeMessage mime = sentAndReceived(
        reply(
          files: <OutgoingAttachment>[
            OutgoingAttachment(
              filename: 'plan.pdf',
              mediaType: 'application/pdf',
              bytes: file,
            ),
          ],
        ),
      );

      expect(mime.mediaType.sub, MediaSubtype.multipartMixed);
      final ContentInfo info = mime.findContentInfo().single;
      expect(info.fileName, 'plan.pdf');
      expect(mime.getPart(info.fetchId)?.decodeContentBinary(), file);
      expect(mime.decodeTextHtmlPart(), contains('<p>Original</p>'));
      expect(partWithId(mime, 'banner@demo')?.decodeContentBinary(), banner);
    });
  });

  test('refuses a message outside the attachment budget', () {
    final OutgoingMessage message = OutgoingMessage(
      to: const <String>['target@example.test'],
      subject: 'Budget',
      text: 'Text',
      attachments: <OutgoingAttachment>[
        OutgoingAttachment(
          filename: 'large.bin',
          mediaType: 'application/octet-stream',
          bytes: Uint8List(MailAttachmentLimits.maxFileBytes + 1),
        ),
      ],
    );

    expect(
      () => buildOutgoingMime(_creds, message),
      throwsA(isA<MailAttachmentLimitException>()),
    );
  });

  test('sanitizes control characters in displayName and rejects CR/LF in recipient addresses', () {
    const MailCredentials dirtyCreds = MailCredentials(
      emailAddress: 'stud@hs-anhalt.de',
      password: 'irrelevant',
      displayName: 'Max\r\nBcc: spy@evil.example',
    );
    const OutgoingMessage message = OutgoingMessage(
      to: <String>['target@example.test'],
      subject: 'Hi',
      text: 'Body',
    );

    final MimeMessage mime = buildOutgoingMime(dirtyCreds, message);
    final String raw = mime.renderMessage();
    expect(raw, isNot(contains('\r\nBcc: spy@evil.example')));
    expect(mime.decodeHeaderValue('bcc'), isNull);

    expect(
      () => buildOutgoingMime(
        _creds,
        const OutgoingMessage(
          to: <String>['target@example.test\r\nBcc: spy@evil.example'],
          subject: 'Hi',
          text: 'Body',
        ),
      ),
      throwsFormatException,
    );
  });
}
