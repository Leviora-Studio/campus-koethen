// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/content/content_block.dart';
import '../../../core/links/linkified_text.dart';
import '../../../core/locale/formatters.dart';
import '../../calendar/domain/calendar_entry.dart' show calendarDayOf;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/content_blocks_view.dart';
import '../../../core/widgets/panel.dart';
import '../../../l10n/l10n.dart';
import '../../news/data/news_models.dart';
import '../../news/presentation/post_image_preview.dart';
import '../application/event_ui_providers.dart';
import '../domain/event_source_label.dart';
import '../domain/unified_event.dart';
import 'event_save_button.dart';

/// One event, compact by default: date/time, source, title and the
/// merken/entmerken action are always visible; the description, if there is
/// one, opens on tap.
///
/// [content] carries the event post's real content blocks (only known for
/// [UnifiedEventKind.postEvent], via the matching `NewsArticle`) — everything
/// else, including a calendar event, falls back to [UnifiedEvent.description]
/// as plain text. Without either, the card never offers to expand: "ohne
/// Beschreibung gibt es weder Aktion noch vermeintlich aufklappbare Karte".
class EventCard extends ConsumerWidget {
  const EventCard({
    required this.event,
    this.content,
    this.image,
    this.isPast = false,
    this.isOrphaned = false,
    super.key,
  });

  final UnifiedEvent event;
  final List<ContentBlock>? content;

  /// The event post's flyer, shown with its content as in the news feed.
  final NewsImage? image;
  final bool isPast;
  final bool isOrphaned;

  bool get _hasDescription =>
      image != null ||
      (content != null && content!.isNotEmpty) ||
      (event.description != null && event.description!.trim().isNotEmpty);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final AppTypography type = context.type;
    final TextTheme text = Theme.of(context).textTheme;
    final String locale = Localizations.localeOf(context).languageCode;

    final bool expanded =
        _hasDescription &&
        ref.watch(
          eventExpansionProvider.select(
            (Set<String> refs) => refs.contains(event.eventRef),
          ),
        );
    void onToggle() {
      if (!_hasDescription) return;
      ref.read(eventExpansionProvider.notifier).toggle(event.eventRef);
    }

    return Semantics(
      toggled: _hasDescription ? expanded : null,
      container: true,
      child: Panel(
        // A card that ends in the show-more button gives up the part of its
        // bottom padding the button's own touch area already leaves blank, so
        // the label sits as far from the edge as the date does from the top.
        padding: EdgeInsets.fromLTRB(
          context.metrics.cardPadding,
          context.metrics.cardPadding,
          context.metrics.cardPadding,
          _hasDescription
              ? context.metrics.cardPadding - _toggleSlack
              : context.metrics.cardPadding,
        ),
        onTap: _hasDescription ? onToggle : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Centred against the save button: a one-line title is shorter
            // than its 48 dp target, and top-aligned the slack all landed
            // under the title.
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      _WhenAndSource(event: event, locale: locale, l10n: l10n),
                      const SizedBox(height: AppSpacing.xxs),
                      Semantics(
                        header: true,
                        // The strike-through mirrors the calendar screen, but
                        // it is never the only signal — the badge below spells
                        // the state out, per AGENTS.md §9.
                        child: Text(
                          event.title,
                          style: event.isCancelled
                              ? text.titleMedium?.copyWith(
                                  decoration: TextDecoration.lineThrough,
                                  color: colors.textSecondary,
                                )
                              : text.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                EventSaveButton(event: event),
              ],
            ),
            if (isPast || isOrphaned || event.isCancelled) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: <Widget>[
                  if (event.isCancelled)
                    _Badge(
                      label: l10n.eventCancelledBadge,
                      icon: AppIcons.cancel_outlined,
                      colour: colors.error,
                    ),
                  if (isPast) _Badge(label: l10n.eventPastBadge),
                  if (isOrphaned)
                    _Badge(
                      label: l10n.eventOrphanedBadge,
                      icon: AppIcons.cloud_off_outlined,
                      colour: colors.error,
                    ),
                ],
              ),
            ],
            if (event.location != null &&
                event.location!.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    AppIcons.place_outlined,
                    size: AppSizes.iconSmall,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  Expanded(child: Text(event.location!, style: type.dataSmall)),
                ],
              ),
            ],
            if (_hasDescription) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              _Description(
                content: content,
                image: image,
                description: event.description,
                expanded: expanded,
                onToggle: onToggle,
                l10n: l10n,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Date/time (or "Ganztägig") on the left, the unique source on the right.
class _WhenAndSource extends StatelessWidget {
  const _WhenAndSource({
    required this.event,
    required this.locale,
    required this.l10n,
  });

  final UnifiedEvent event;
  final String locale;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final AppTypography type = context.type;
    // EVT-1: "Ganztägig" on its own told the reader nothing about WHICH day,
    // and this list aggregates weeks of events. The date is read through
    // `calendarDayOf`, which for an all-day value keeps the UTC-midnight
    // encoding the worker chose precisely so no device zone can shift it —
    // `toLocal()` here would move the date a day west of UTC (EVT-1/CAL-8).
    final DateTime startDay = calendarDayOf(event.start, allDay: event.allDay);
    final DateTime? end = event.end;
    final DateTime? endDay = end == null
        ? null
        : event.allDay
        ? (end.isAfter(event.start)
              ? calendarDayOf(
                  end.subtract(const Duration(microseconds: 1)),
                  allDay: true,
                )
              : startDay)
        : calendarDayOf(end, allDay: false);

    final String when;
    if (event.allDay) {
      final String date = AppDateFormats.weekdayDate(startDay, locale);
      // EVT-2: a range, wherever the source gives one.
      when = endDay != null && endDay.isAfter(startDay)
          ? '$date – ${AppDateFormats.weekdayDate(endDay, locale)}, '
                '${l10n.todayAllDayLabel}'
          : '$date, ${l10n.todayAllDayLabel}';
    } else {
      final String startText = AppDateFormats.dateTime(event.start, locale);
      when = end == null
          ? startText
          : (endDay != null && endDay.isAfter(startDay)
                // Across midnight the end needs its own date, not just a time.
                ? '$startText – ${AppDateFormats.dateTime(end, locale)}'
                : '$startText – ${AppDateFormats.time(end, locale)}');
    }
    final String? source = event.sourceLabel;
    final String? displaySource = source == null
        ? null
        : eventSourceDisplayLabel(
            source,
            isChannelSource: event.kind == UnifiedEventKind.postEvent,
          );

    // Side by side while both fit, the source on the right. Once they do not,
    // the source drops whole to the line below rather than splitting the time
    // range in two next to it.
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xxs,
        children: <Widget>[
          Text(when, style: type.dataSmall),
          if (source != null && source.trim().isNotEmpty)
            Semantics(
              label: l10n.eventSourceSemanticLabel(source),
              excludeSemantics: true,
              child: Text(displaySource!, style: type.dataSmall),
            ),
        ],
      ),
    );
  }
}

/// The blank band above and below the toggle's label inside its 48 dp touch
/// area. The card's padding gives this much back so the label, not the
/// invisible target, sets the visible margin.
const double _toggleSlack = AppSpacing.md;

/// The toggle starts on the text edge: no inset before the chevron.
final ButtonStyle _toggleStyle = TextButton.styleFrom(
  padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
);

class _Badge extends StatelessWidget {
  const _Badge({required this.label, this.icon, this.colour});

  final String label;
  final IconData? icon;
  final Color? colour;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color effective = colour ?? colors.textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: AppSizes.iconSmall, color: effective),
          const SizedBox(width: AppSpacing.xxs),
        ],
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: effective),
        ),
      ],
    );
  }
}

/// The description: the post's real content blocks, or a calendar event's
/// plain-text description — collapsed to nothing until expanded.
class _Description extends StatelessWidget {
  const _Description({
    required this.content,
    required this.image,
    required this.description,
    required this.expanded,
    required this.onToggle,
    required this.l10n,
  });

  final List<ContentBlock>? content;
  final NewsImage? image;
  final String? description;
  final bool expanded;
  final VoidCallback onToggle;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    if (!expanded) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: onToggle,
          icon: const Icon(
            AppIcons.keyboard_arrow_down,
            size: AppSizes.iconSmall,
          ),
          label: Text(l10n.newsShowMore),
          style: _toggleStyle,
        ),
      );
    }

    // A calendar description is plain text, so links have to be found rather
    // than parsed from markup — same reason `LinkifiedText` exists for mail
    // bodies. It only ever activates the three schemes `SafeLinkLauncher`
    // allows; anything else stays inert but selectable text.
    final String? plain = description;
    final Widget? body = content != null && content!.isNotEmpty
        ? ContentBlocksView(blocks: content!)
        : plain != null && plain.trim().isNotEmpty
        ? LinkifiedText(plain, style: Theme.of(context).textTheme.bodyMedium)
        : null;
    final NewsImage? flyer = image;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // The flyer first, as the feed shows a post's banner above its text.
        if (flyer != null) ...<Widget>[
          PostImagePreview(image: flyer),
          if (body != null) const SizedBox(height: AppSpacing.md),
        ],
        ?body,
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: TextButton.icon(
              onPressed: onToggle,
              icon: const Icon(
                AppIcons.keyboard_arrow_up,
                size: AppSizes.iconSmall,
              ),
              label: Text(l10n.newsShowLess),
              style: _toggleStyle,
            ),
          ),
        ),
      ],
    );
  }
}
