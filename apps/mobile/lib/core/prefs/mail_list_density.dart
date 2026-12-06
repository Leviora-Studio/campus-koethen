// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// How much of each mail the message list shows below its subject.
enum MailListDensity {
  /// Sender and subject only, closely set.
  compact('compact', previewLines: 0),
  standard('standard', previewLines: 2),

  /// More of the text and more room around each mail.
  comfortable('comfortable', previewLines: 4);

  const MailListDensity(this.storageValue, {required this.previewLines});

  final String storageValue;

  /// Lines of the message's first words, where its body is on the device.
  final int previewLines;

  static MailListDensity fromStorage(String? value) {
    for (final MailListDensity d in values) {
      if (d.storageValue == value) return d;
    }
    return standard;
  }
}
