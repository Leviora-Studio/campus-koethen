// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_modules.dart';
import '../../../app/module_navigation.dart';
import '../../../core/locale/formatters.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/panel.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/section_header.dart';
import '../../../l10n/l10n.dart';
import '../../calendar/application/calendar_providers.dart';
import '../../calendar/domain/calendar_entry.dart';
import '../../canteen/application/canteen_filter_controller.dart';
import '../../canteen/data/canteen_models.dart';
import '../application/start_layout_controller.dart';
import '../application/start_providers.dart';
import '../domain/start_layout.dart';
import 'start_customize_sheet.dart';

/// "Start": the overview a new install opens on.
///
/// Four blocks the reader arranges — shortcuts into the areas, what is left
/// of today, today's meals and what is waiting unread — each read from the
/// data its own area already holds. Every block opens that area.
class StartScreen extends ConsumerWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).languageCode;
    final StartLayout layout = ref.watch(startLayoutProvider);
    final DateTime now = ref.watch(calendarClockProvider).now();

    return ScreenScaffold(
      title: l10n.startTitle,
      eyebrow: AppDateFormats.weekdayDayMonth(now, locale),
      actions: <Widget>[
        IconButton(
          tooltip: l10n.startCustomize,
          onPressed: () => showStartCustomizeSheet(context),
          icon: const Icon(AppIcons.tune),
        ),
      ],
      body: layout.blocks.isEmpty
          ? const _EmptyStart()
          : ListView(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
              children: <Widget>[
                for (final StartBlock block in layout.blocks)
                  if (block != StartBlock.unreadTodos ||
                      layout.counts.isNotEmpty) ...<Widget>[
                    SectionHeader(label: block.title(l10n)),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.metrics.screenPadding,
                      ),
                      child: switch (block) {
                        StartBlock.shortcuts => _Shortcuts(
                          modules: layout.shortcuts,
                        ),
                        StartBlock.today => const _Today(),
                        StartBlock.canteenToday => const _CanteenToday(),
                        StartBlock.unreadTodos => const _UnreadAndTodos(),
                      },
                    ),
                  ],
              ],
            ),
    );
  }
}

extension StartCountModule on StartCount {
  /// The area a count comes from, and opens.
  AppModule get module => switch (this) {
    StartCount.mail => AppModule.mail,
    StartCount.chats => AppModule.community,
    StartCount.todos => AppModule.todos,
  };
}

extension StartBlockTitle on StartBlock {
  String title(AppLocalizations l10n) => switch (this) {
    StartBlock.shortcuts => l10n.startBlockShortcuts,
    StartBlock.today => l10n.startBlockToday,
    StartBlock.canteenToday => l10n.startBlockCanteenToday,
    StartBlock.unreadTodos => l10n.startBlockUnreadTodos,
  };
}

class _EmptyStart extends StatelessWidget {
  const _EmptyStart();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(context.metrics.screenPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              l10n.startEmpty,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.tonalIcon(
              onPressed: () => showStartCustomizeSheet(context),
              icon: const Icon(AppIcons.tune),
              label: Text(l10n.startCustomize),
            ),
          ],
        ),
      ),
    );
  }
}

/// A quiet line for a block with nothing to list.
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: context.colors.textSecondary),
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      const SizedBox.square(
        dimension: AppSizes.iconSmall,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      const SizedBox(width: AppSpacing.sm),
      _Note(context.l10n.commonLoading),
    ],
  );
}

// --- Shortcuts --------------------------------------------------------------

class _Shortcuts extends ConsumerWidget {
  const _Shortcuts({required this.modules});

  final List<AppModule> modules;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    if (modules.isEmpty) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => showStartCustomizeSheet(context),
          icon: const Icon(AppIcons.add),
          label: Text(l10n.startCustomize),
        ),
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Four to a row on a phone, three where that leaves too little room
        // for a name under the glyph.
        final int columns = constraints.maxWidth < 320 ? 3 : 4;
        final double width =
            (constraints.maxWidth - (columns - 1) * AppSpacing.sm) / columns;
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: <Widget>[
            for (final AppModule module in modules)
              SizedBox(
                width: width,
                child: _ShortcutTile(module: module),
              ),
          ],
        );
      },
    );
  }
}

class _ShortcutTile extends ConsumerWidget {
  const _ShortcutTile({required this.module});

  final AppModule module;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    return Panel(
      onTap: () => openAppModule(context, ref, module),
      semanticLabel: module.title(l10n),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(module.icon, color: context.colors.primary),
          const SizedBox(height: AppSpacing.xs),
          // One line, made smaller where needed: a tile a quarter of the
          // width would otherwise break "Stundenplan" inside the word.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              module.shortTitle(l10n),
              maxLines: 1,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }
}

// --- Today ------------------------------------------------------------------

class _Today extends ConsumerWidget {
  const _Today();

  /// Entries listed below the lead one; the rest is counted.
  static const int _listed = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final StartToday today = ref.watch(startTodayProvider);
    final CalendarEntry? lead = today.lead;
    final List<CalendarEntry> upcoming = today.upcoming;

    final Widget content;
    if (lead == null && upcoming.isEmpty) {
      content = today.loading
          ? const _Loading()
          : _Note(
              today.failed ? l10n.startTodayFailed : l10n.startTodayNothing,
            );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (lead != null) ...<Widget>[
            Text(
              today.leadIsNow ? l10n.startTodayNow : l10n.startTodayNext,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: context.colors.primary),
            ),
            const SizedBox(height: AppSpacing.xxs),
            _EntryLine(entry: lead, lead: true),
          ],
          for (final CalendarEntry entry in upcoming.take(_listed)) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            _EntryLine(entry: entry),
          ],
          if (upcoming.length > _listed) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            _Note(l10n.startTodayMore(upcoming.length - _listed)),
          ],
        ],
      );
    }
    return Panel(
      live: lead != null && today.leadIsNow,
      onTap: () => openAppModule(context, ref, AppModule.calendar),
      child: content,
    );
  }
}

class _EntryLine extends StatelessWidget {
  const _EntryLine({required this.entry, this.lead = false});

  final CalendarEntry entry;
  final bool lead;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).languageCode;
    final TextTheme text = Theme.of(context).textTheme;
    final DateTime? end = entry.end;
    final String when = entry.allDay
        ? l10n.calendarWeekAllDay
        : end == null
        ? AppDateFormats.time(entry.start, locale)
        : '${AppDateFormats.time(entry.start, locale)}–'
              '${AppDateFormats.time(end, locale)}';
    final String? location = entry.location;
    final String details = <String>[
      when,
      if (location != null && location.isNotEmpty) location,
      if (entry.isCancelled) l10n.eventCancelledBadge,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          entry.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: lead ? text.titleMedium : text.bodyLarge,
        ),
        Text(
          details,
          style: text.bodySmall?.copyWith(color: context.colors.textSecondary),
        ),
      ],
    );
  }
}

// --- Canteen ----------------------------------------------------------------

class _CanteenToday extends ConsumerWidget {
  const _CanteenToday();

  static const int _listed = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<StartCanteenToday?> canteen = ref.watch(
      startCanteenTodayProvider,
    );
    final Widget content = switch (canteen) {
      AsyncData<StartCanteenToday?>(value: final StartCanteenToday today) =>
        _Meals(today: today, listed: _listed),
      AsyncLoading<StartCanteenToday?>() => const _Loading(),
      _ => _Note(l10n.startCanteenUnavailable),
    };
    return Panel(
      onTap: () => openAppModule(context, ref, AppModule.canteen),
      child: content,
    );
  }
}

class _Meals extends ConsumerWidget {
  const _Meals({required this.today, required this.listed});

  final StartCanteenToday today;
  final int listed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).languageCode;
    final TextTheme text = Theme.of(context).textTheme;
    final String group = ref.watch(
      canteenFilterProvider.select((filter) => filter.priceGroup),
    );
    final List<Meal> meals = today.meals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          today.canteenName,
          style: text.labelMedium?.copyWith(color: context.colors.primary),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (today.offered == 0)
          _Note(l10n.startCanteenClosed)
        else if (meals.isEmpty)
          _Note(l10n.startCanteenFiltered)
        else ...<Widget>[
          for (final Meal meal in meals.take(listed))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      meal.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyLarge,
                    ),
                  ),
                  if (meal.priceFor(group) case final MealPrice price)
                    if (MoneyFormatter.format(
                          amount: price.amount,
                          currencyCode: price.currency,
                          locale: locale,
                        )
                        case final String formatted) ...<Widget>[
                      const SizedBox(width: AppSpacing.sm),
                      Text(formatted, style: text.bodyMedium),
                    ],
                ],
              ),
            ),
          if (meals.length > listed)
            _Note(l10n.startCanteenMore(meals.length - listed)),
        ],
      ],
    );
  }
}

// --- Unread and to-dos ------------------------------------------------------

class _UnreadAndTodos extends ConsumerWidget {
  const _UnreadAndTodos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    String status<T>(AsyncValue<T?> value, String Function(T) count) =>
        switch (value) {
          AsyncData<T?>(value: final T found) => count(found),
          AsyncData<T?>() => l10n.startNotConnected,
          AsyncLoading<T?>() => l10n.commonLoading,
          _ => l10n.startUnavailable,
        };
    final List<StartCount> counts = ref.watch(
      startLayoutProvider.select((StartLayout layout) => layout.counts),
    );
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        children: <Widget>[
          // Only what is chosen is watched, so a hidden count loads nothing.
          for (final StartCount count in counts)
            switch (count) {
              StartCount.mail => _CountRow(
                module: count.module,
                status: status<int>(
                  ref.watch(startUnreadMailProvider),
                  l10n.startUnreadMail,
                ),
              ),
              StartCount.chats => _CountRow(
                module: count.module,
                status: status<int>(
                  ref.watch(startUnreadChatsProvider),
                  l10n.startUnreadChats,
                ),
              ),
              StartCount.todos => _CountRow(
                module: count.module,
                status: status<int>(
                  ref.watch(startOpenTodosProvider),
                  l10n.startOpenTodos,
                ),
              ),
            },
        ],
      ),
    );
  }
}

class _CountRow extends ConsumerWidget {
  const _CountRow({required this.module, required this.status});

  final AppModule module;
  final String status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    return ListTile(
      leading: Icon(module.icon, color: context.colors.primary),
      title: Text(module.title(l10n)),
      subtitle: Text(status),
      trailing: const Icon(AppIcons.chevron_right),
      onTap: () => openAppModule(context, ref, module),
    );
  }
}
