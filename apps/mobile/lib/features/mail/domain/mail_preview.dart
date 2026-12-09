// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/text/truncate.dart';
import 'mail_text_history.dart';

/// The longest preview line kept per message, in characters.
const int kMailPreviewLength = 160;

/// The first words of a message for the message list: what the sender wrote,
/// without quoted history, signature or line breaks, cut at a word boundary.
/// Empty when the body holds no text.
String mailPreviewText(String body) {
  String text = splitPlainTextHistory(body.replaceAll('\r\n', '\n')).main;
  final int signature = text.startsWith('-- \n') ? 0 : text.indexOf('\n-- \n');
  if (signature >= 0) text = text.substring(0, signature);
  text = text
      .split('\n')
      .map((String line) => line.replaceFirst(RegExp(r'^\s*(?:>\s?)+'), ''))
      .join(' ')
      .replaceAll(RegExp(r'[\s ​]+'), ' ')
      .trim();
  if (text.length <= kMailPreviewLength) return text;
  final int space = text.lastIndexOf(' ', kMailPreviewLength);
  final int cut = space > kMailPreviewLength ~/ 2 ? space : kMailPreviewLength;
  return '${truncateText(text, cut).trimRight()}…';
}
