// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/mail/domain/mail_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('is the start of the text on one line', () {
    expect(
      mailPreviewText('Hallo zusammen,\n\nanbei   die Demo-Unterlagen.\n'),
      'Hallo zusammen, anbei die Demo-Unterlagen.',
    );
  });

  test('leaves out quoted history and the signature', () {
    expect(
      mailPreviewText(
        'Passt, danke!\n-- \nDemo Person\n\n'
        'Am 01.06.2026 um 08:00 schrieb Demo:\n> Frage',
      ),
      'Passt, danke!',
    );
    expect(
      mailPreviewText(
        'Gerne.\n\nVon: Demo Zwei <demo2@example.test>\n'
        'Gesendet: Montag, 30. November 2026 09:12\nBetreff: Demo',
      ),
      'Gerne.',
    );
  });

  test('is limited in length without cutting a word', () {
    final String preview = mailPreviewText('Demo ' * 100);

    expect(preview.length, lessThanOrEqualTo(kMailPreviewLength + 1));
    expect(preview, endsWith('Demo…'));
  });

  test('is empty for a body without text', () {
    expect(mailPreviewText(' \n \n'), isEmpty);
    expect(mailPreviewText('> nur Zitat'), 'nur Zitat');
  });

  test('never ends on half an emoji', () {
    // No space to cut at, and an emoji whose two code units straddle the
    // limit: the preview would otherwise end on a lone surrogate.
    final String preview = mailPreviewText(
      '${'a' * (kMailPreviewLength - 1)}😀${'b' * 40}',
    );

    expect(preview, '${'a' * (kMailPreviewLength - 1)}…');
  });
}
