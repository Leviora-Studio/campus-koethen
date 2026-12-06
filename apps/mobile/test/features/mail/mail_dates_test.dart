// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/mail/domain/mail_message.dart';
import 'package:campus_koethen/features/mail/presentation/mail_dates.dart';
import 'package:campus_koethen/l10n/generated/app_localizations_de.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  // Thursday, 10 December 2026, 15:00.
  final DateTime now = DateTime(2026, 12, 10, 15);

  setUpAll(() => initializeDateFormatting('de'));

  test('groups messages like Exchange', () {
    expect(
      MailListSection.of(DateTime(2026, 12, 10, 7), now),
      const MailSectionToday(),
    );
    expect(
      MailListSection.of(DateTime(2026, 12, 9, 23), now),
      const MailSectionYesterday(),
    );
    expect(
      MailListSection.of(DateTime(2026, 12, 7, 9), now),
      const MailSectionThisWeek(),
    );
    expect(
      MailListSection.of(DateTime(2026, 12, 6, 9), now),
      const MailSectionMonth(2026, 12),
    );
    expect(
      MailListSection.of(DateTime(2026, 11, 30), now),
      const MailSectionMonth(2026, 11),
    );
    expect(MailListSection.of(null, now), const MailSectionUndated());
  });

  test('inserts one heading per section, in list order', () {
    MailMessageHeader header(String id, DateTime? date) => MailMessageHeader(
      id: id,
      subject: 'Demo',
      from: const MailAddress(email: 'demo@example.test'),
      date: date,
      isSeen: true,
      hasAttachments: false,
    );

    final List<MailListEntry> entries = sectionMailHeaders(<MailMessageHeader>[
      header('a', DateTime(2026, 12, 10, 9)),
      header('b', DateTime(2026, 12, 10, 8)),
      header('c', DateTime(2026, 11, 2)),
    ], now);

    expect(
      entries.map((MailListEntry e) => e.section?.toString() ?? e.header!.id),
      <String>[
        const MailSectionToday().toString(),
        'a',
        'b',
        const MailSectionMonth(2026, 11).toString(),
        'c',
      ],
    );
    expect(entries.first.section!.label(AppLocalizationsDe(), 'de'), 'Heute');
    expect(
      entries[3].section!.label(AppLocalizationsDe(), 'de'),
      'November 2026',
    );
  });

  test('labels a row with the time today and the date earlier', () {
    final AppLocalizationsDe l10n = AppLocalizationsDe();
    String label(DateTime d) =>
        mailListTimeLabel(d, now: now, locale: 'de', l10n: l10n);

    expect(label(DateTime(2026, 12, 10, 8, 5)), '08:05');
    expect(label(DateTime(2026, 12, 9, 8)), 'Gestern');
    expect(label(DateTime(2026, 12, 8, 8)), 'Di');
    expect(label(DateTime(2026, 11, 2, 8)), '2.11.2026');
  });
}
