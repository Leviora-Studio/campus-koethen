// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/images/bounded_image.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../../requests/presentation/feedback_form_screen.dart';
import '../application/community_controllers.dart';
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
    final TextStyle? style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: colors.onPrimaryContainer);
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
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: colors.textSecondary),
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

/// Up to two initials for a person's chat, e.g. "AB" for "Anna Beispiel".
String chatInitials(String name) {
  final List<String> words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((String w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  String first(String w) => String.fromCharCodes(w.runes.take(1)).toUpperCase();
  return words.length == 1
      ? first(words.first)
      : first(words.first) + first(words.last);
}

/// A person as a soft round plate with their initials. Decorative: the
/// text beside it names the person.
class ChatInitialsAvatar extends StatelessWidget {
  const ChatInitialsAvatar({
    super.key,
    required this.name,
    this.size = AppSizes.listAvatar,
    this.color,
  });

  final String name;
  final double size;

  /// The plate; the primary container colour by default.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final String initials = chatInitials(name);
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color ?? colors.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: initials.isNotEmpty
                ? Text(
                    initials,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : Icon(
                    AppIcons.person_outline,
                    size: AppSizes.iconSmall,
                    color: colors.onPrimaryContainer,
                  ),
          ),
        ),
      ),
    );
  }
}

/// The most pixels a person's or group's picture may decode from: four
/// megapixels, 2048 × 2048 — many times what a picture shown at a few dozen
/// pixels needs.
const int maxAvatarPixels = 1 << 22;

/// The chat's picture as a circle: a group's custom picture, or in a
/// direct chat the other person's Nextcloud profile picture (Talk serves it
/// as the room avatar). Without one — while it loads, when there is none,
/// or for emoji pictures (SVG is never rendered from the network) — a soft
/// round plate with the person's initials or an icon for the kind of chat.
/// Decorative: the row names the chat.
class TalkRoomAvatar extends ConsumerWidget {
  const TalkRoomAvatar({
    super.key,
    required this.room,
    this.size = AppSizes.listAvatar,
  });

  final TalkRoom room;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final bool person =
        room.type == TalkRoomType.oneToOne ||
        room.type == TalkRoomType.formerOneToOne;
    final String initials = person ? chatInitials(room.displayName) : '';
    final Widget fallback = ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: person ? colors.primaryContainer : colors.outline,
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: initials.isNotEmpty
                ? Text(
                    initials,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : Icon(
                    switch (room.type) {
                      TalkRoomType.noteToSelf => AppIcons.edit_note_outlined,
                      TalkRoomType.changelog => AppIcons.info_outline,
                      _ when person => AppIcons.person_outline,
                      _ => AppIcons.groups_outlined,
                    },
                    size: AppSizes.iconSmall,
                    color: colors.textSecondary,
                  ),
          ),
        ),
      ),
    );
    final bool direct = room.type == TalkRoomType.oneToOne;
    final String? version = room.avatarVersion ?? (direct ? '' : null);
    if (version == null || !(room.isCustomAvatar || direct)) return fallback;
    final Uint8List? bytes = ref
        .watch(talkAvatarProvider((token: room.token, version: version)))
        .value;
    if (bytes == null) return fallback;
    return ExcludeSemantics(
      child: ClipOval(
        child: Image(
          // Decoded at the size it is shown, from at most [maxAvatarPixels]:
          // anyone can set a group's picture, and every avatar in view is
          // held in memory as decoded.
          image: boundedMemoryImage(
            bytes,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
            maxPixels: maxAvatarPixels,
          ),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (BuildContext _, Object _, StackTrace? _) => fallback,
        ),
      ),
    );
  }
}
