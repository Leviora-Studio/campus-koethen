// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/appearance_preferences.dart';
import '../../../l10n/l10n.dart';
import '../domain/talk_user_status.dart';

String presenceLabel(AppLocalizations l10n, TalkPresence presence) =>
    switch (presence) {
      TalkPresence.online => l10n.chatPresenceOnline,
      TalkPresence.away => l10n.chatPresenceAway,
      TalkPresence.busy => l10n.chatPresenceBusy,
      TalkPresence.dnd => l10n.chatPresenceDnd,
      TalkPresence.invisible => l10n.chatPresenceInvisible,
      TalkPresence.offline => l10n.chatPresenceOffline,
    };

String statusClearLabel(AppLocalizations l10n, TalkStatusClear clear) =>
    switch (clear) {
      TalkStatusClear.never => l10n.chatStatusClearNever,
      TalkStatusClear.thirtyMinutes => l10n.chatStatusClearThirtyMinutes,
      TalkStatusClear.oneHour => l10n.chatStatusClearOneHour,
      TalkStatusClear.fourHours => l10n.chatStatusClearFourHours,
      TalkStatusClear.today => l10n.chatStatusClearToday,
      TalkStatusClear.thisWeek => l10n.chatStatusClearThisWeek,
    };

/// Every state has a shape of its own, so the colour never tells alone.
IconData presenceIcon(TalkPresence presence) => switch (presence) {
  TalkPresence.online => AppIcons.check_circle_outline,
  TalkPresence.away => AppIcons.schedule_outlined,
  TalkPresence.busy => AppIcons.event_busy_outlined,
  TalkPresence.dnd => AppIcons.remove_circle_outline,
  TalkPresence.invisible => AppIcons.visibility_off_outlined,
  TalkPresence.offline => AppIcons.circle_outlined,
};

Color presenceColour(BuildContext context, TalkPresence presence) {
  final AppColors colors = context.colors;
  return switch (presence) {
    TalkPresence.online => colors.success,
    TalkPresence.away => AppColors.forScheme(
      AccentScheme.amber,
      colors.brightness,
      highContrast: colors.highContrast,
    ).primary,
    TalkPresence.busy || TalkPresence.dnd => colors.error,
    TalkPresence.invisible || TalkPresence.offline => colors.textSecondary,
  };
}

/// "📚 Lerngruppe · Nicht stören": message first, the state after it.
String statusSummary(AppLocalizations l10n, TalkUserStatus status) {
  final String message = <String>[?status.icon, ?status.message].join(' ');
  final String presence = presenceLabel(l10n, status.presence);
  return message.isEmpty ? presence : '$message · $presence';
}

/// A small state mark on an avatar's corner: online, away, busy or do not
/// disturb. Invisible and offline people get none, as in Nextcloud.
class PresenceBadge extends StatelessWidget {
  const PresenceBadge({super.key, required this.presence, this.size});

  final TalkPresence presence;

  /// Defaults to a third of a list avatar.
  final double? size;

  static bool shows(TalkPresence? presence) =>
      presence != null &&
      presence != TalkPresence.invisible &&
      presence != TalkPresence.offline;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double extent = size ?? AppSizes.listAvatar / 3;
    return Semantics(
      label: presenceLabel(context.l10n, presence),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxs / 2),
          child: Icon(
            presenceIcon(presence),
            size: extent - AppSpacing.xxs,
            color: presenceColour(context, presence),
          ),
        ),
      ),
    );
  }
}

/// [child] with the [presence] mark on its lower right corner.
class WithPresence extends StatelessWidget {
  const WithPresence({
    super.key,
    required this.presence,
    required this.child,
    this.size,
  });

  final TalkPresence? presence;
  final Widget child;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final TalkPresence? p = presence;
    if (p == null || !PresenceBadge.shows(p)) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        child,
        Positioned(
          right: -AppSpacing.xxs,
          bottom: -AppSpacing.xxs,
          child: PresenceBadge(presence: p, size: size),
        ),
      ],
    );
  }
}
