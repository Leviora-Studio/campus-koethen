// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../../requests/presentation/feedback_form_screen.dart';
import '../domain/community_flags.dart';
import '../domain/community_tags.dart';
import '../domain/talk_room.dart';

/// The name shown for a category: Strapi's English name in English when it
/// has one, the German name otherwise. Locations are place names.
String communityCategoryLabel(BuildContext context, CommunityTagOption o) {
  final bool english = Localizations.localeOf(context).languageCode == 'en';
  return english && o.otherNames.isNotEmpty ? o.otherNames.first : o.germanName;
}

/// "Köthen, Bernburg · Freizeit" for a directory entry.
String communityTagSummary(
  BuildContext context,
  CommunityTags tags,
  CommunityVocabulary vocabulary,
) {
  final String locations = tags.allLocations
      ? context.l10n.campusAllLocations
      : <String>[
          for (final String slug in tags.orderedLocationSlugs(vocabulary))
            vocabulary.locationBySlug(slug)!.germanName,
        ].join(', ');
  final String categories = <String>[
    for (final String slug in tags.orderedCategorySlugs(vocabulary))
      communityCategoryLabel(context, vocabulary.categoryBySlug(slug)!),
  ].join(', ');
  return <String>[
    if (locations.isNotEmpty) locations,
    if (categories.isNotEmpty) categories,
  ].join(' · ');
}

/// "Empfohlen" with icon **and** text, never colour alone. Never says
/// certified or official (AGENTS.md § 1).
class CommunityRecommendedBadge extends StatelessWidget {
  const CommunityRecommendedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextStyle? style = Theme.of(
      context,
    ).textTheme.labelMedium?.copyWith(color: colors.onPrimaryContainer);
    return Semantics(
      label: context.l10n.communityRecommendedSemantics,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(AppRadius.badge),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              AppIcons.bookmark,
              size: AppSizes.iconSmall,
              color: colors.onPrimaryContainer,
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(context.l10n.communityRecommended, style: style),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Bereits Mitglied" as icon and text.
class CommunityMemberLabel extends StatelessWidget {
  const CommunityMemberLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(
          AppIcons.check_circle_outline,
          size: AppSizes.iconSmall,
          color: colors.textSecondary,
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            context.l10n.communityAlreadyMember,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// § 7.5: a hint and a button to the app's own feedback form with name and
/// join link prefilled. The area "Gruppe melden" is chosen by the person;
/// the app never selects an area itself.
Future<void> showCommunityReportDialog(BuildContext context, TalkRoom room) {
  final AppLocalizations l10n = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(l10n.communityReport),
      content: Text(l10n.communityReportBody),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.communityCancel),
        ),
        FilledButton.icon(
          icon: const Icon(AppIcons.rate_review_outlined),
          label: Text(l10n.communityReportOpenFeedback),
          onPressed: () {
            final NavigatorState navigator = Navigator.of(context);
            Navigator.of(dialogContext).pop();
            navigator.push(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => FeedbackFormScreen(
                  initialText: l10n.communityReportPrefill(
                    room.displayName,
                    joinUrlForToken(room.token),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    ),
  );
}
