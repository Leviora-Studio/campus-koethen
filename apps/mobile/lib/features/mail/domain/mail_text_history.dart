// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// A plain-text body divided into what the sender wrote and the quoted
/// history below it: [history] is null when none was found or nothing would
/// remain above it.
typedef MailTextSplit = ({String main, String? history});

final RegExp _textHistoryStart = RegExp(
  // "-----Original Message-----", "-----Ursprüngliche Nachricht-----".
  r'^\s*-{2,}\s*(?:original message|ursprüngliche nachricht|'
  r'forwarded message|weitergeleitete nachricht)\s*-{2,}\s*$'
  // "Am 1. Juni 2026 um 08:00 schrieb Demo <demo@example.test>:".
  r'|^\s*(?:am|on)\s.{4,200}\s(?:schrieb|wrote)(?:\s.{0,200})?:\s*$'
  // Outlook's plain-text reply header: "Von: …" directly followed by
  // "Gesendet: …".
  r'|^\s*(?:von|from):\s.*\n\s*(?:gesendet|sent|datum|date):\s',
  caseSensitive: false,
  multiLine: true,
);

/// Splits a plain-text [body] at the first history marker line, or else at
/// a trailing block of `>` quoted lines.
MailTextSplit splitPlainTextHistory(String body) {
  int? start = _textHistoryStart.firstMatch(body)?.start;
  if (start == null) {
    final List<String> lines = body.split('\n');
    int first = lines.length;
    for (int i = lines.length - 1; i >= 0; i--) {
      final String line = lines[i].trimLeft();
      if (line.startsWith('>')) {
        first = i;
      } else if (line.isNotEmpty) {
        break;
      }
    }
    if (first < lines.length) {
      start = lines
          .take(first)
          .fold<int>(0, (int n, String l) => n + l.length + 1);
    }
  }
  if (start == null) return (main: body, history: null);
  final String main = body.substring(0, start).trimRight();
  if (main.trim().isEmpty) return (main: body, history: null);
  return (main: main, history: body.substring(start).trim());
}
