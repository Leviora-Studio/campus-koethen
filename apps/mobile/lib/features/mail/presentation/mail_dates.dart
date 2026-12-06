// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../../core/locale/formatters.dart';
import '../../../l10n/l10n.dart';
import '../domain/mail_message.dart';

/// The group a message falls into in the message list, as in Exchange:
/// today, yesterday, earlier this week, then one group per month.
sealed class MailListSection {
  const MailListSection();

  /// The section of a message dated [date] (local time) on the day of [now].
  factory MailListSection.of(DateTime? date, DateTime now) {
    if (date == null) return const MailSectionUndated();
    final DateTime local = date.toLocal();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime day = DateTime(local.year, local.month, local.day);
    final int daysAgo = today.difference(day).inDays;
    if (daysAgo <= 0) return const MailSectionToday();
    if (daysAgo == 1) return const MailSectionYesterday();
    final DateTime monday = today.subtract(Duration(days: today.weekday - 1));
    if (!day.isBefore(monday)) return const MailSectionThisWeek();
    return MailSectionMonth(local.year, local.month);
  }

  String label(AppLocalizations l10n, String locale) => switch (this) {
    MailSectionToday() => l10n.mailSectionToday,
    MailSectionYesterday() => l10n.mailSectionYesterday,
    MailSectionThisWeek() => l10n.mailSectionThisWeek,
    MailSectionMonth(:final int year, :final int month) =>
      AppDateFormats.monthAndYear(DateTime(year, month), locale),
    MailSectionUndated() => l10n.mailSectionUndated,
  };
}

final class MailSectionToday extends MailListSection {
  const MailSectionToday();

  @override
  bool operator ==(Object other) => other is MailSectionToday;

  @override
  int get hashCode => 1;
}

final class MailSectionYesterday extends MailListSection {
  const MailSectionYesterday();

  @override
  bool operator ==(Object other) => other is MailSectionYesterday;

  @override
  int get hashCode => 2;
}

final class MailSectionThisWeek extends MailListSection {
  const MailSectionThisWeek();

  @override
  bool operator ==(Object other) => other is MailSectionThisWeek;

  @override
  int get hashCode => 3;
}

final class MailSectionMonth extends MailListSection {
  const MailSectionMonth(this.year, this.month);

  final int year;
  final int month;

  @override
  bool operator ==(Object other) =>
      other is MailSectionMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);
}

final class MailSectionUndated extends MailListSection {
  const MailSectionUndated();

  @override
  bool operator ==(Object other) => other is MailSectionUndated;

  @override
  int get hashCode => 5;
}

/// One entry of a sectioned message list: a section heading or a message.
typedef MailListEntry = ({MailListSection? section, MailMessageHeader? header});

/// [headers] (newest first) with a heading wherever the section changes.
List<MailListEntry> sectionMailHeaders(
  List<MailMessageHeader> headers,
  DateTime now,
) {
  final List<MailListEntry> entries = <MailListEntry>[];
  MailListSection? current;
  for (final MailMessageHeader header in headers) {
    final MailListSection section = MailListSection.of(header.date, now);
    if (section != current) {
      entries.add((section: section, header: null));
      current = section;
    }
    entries.add((section: null, header: header));
  }
  return entries;
}

/// The compact time of a message in a list row: the time today, "Gestern",
/// the weekday within this week, the date before that.
String mailListTimeLabel(
  DateTime date, {
  required DateTime now,
  required String locale,
  required AppLocalizations l10n,
}) {
  final DateTime local = date.toLocal();
  return switch (MailListSection.of(local, now)) {
    MailSectionToday() ||
    MailSectionUndated() => AppDateFormats.time(local, locale),
    MailSectionYesterday() => l10n.mailSectionYesterday,
    MailSectionThisWeek() => AppDateFormats.shortWeekday(local, locale),
    MailSectionMonth() => AppDateFormats.shortDate(local, locale),
  };
}
