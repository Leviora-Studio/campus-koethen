// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../application/talk_status_controller.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_user_status.dart';
import 'talk_status_screen.dart';
import 'talk_status_widgets.dart';

/// The own status, one tap away beside the chat search: a round mark in
/// the state's shape and colour. A tap opens [showQuickStatusSheet].
/// Nothing while the instance has no status app or it is still loading.
class OwnStatusButton extends ConsumerStatefulWidget {
  const OwnStatusButton({this.gap = 0, super.key});

  /// Space before the button, left out with it.
  final double gap;

  @override
  ConsumerState<OwnStatusButton> createState() => _OwnStatusButtonState();
}

class _OwnStatusButtonState extends ConsumerState<OwnStatusButton> {
  @override
  void initState() {
    super.initState();
    // The status may have changed elsewhere since it was read.
    Future<void>.microtask(() {
      if (mounted) ref.read(talkOwnStatusProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final double gap = widget.gap;
    final TalkCapabilities? caps = ref.watch(talkCapabilitiesProvider).value;
    if (!(caps?.hasUserStatus ?? false)) return const SizedBox.shrink();
    final TalkUserStatus? status = ref.watch(talkOwnStatusProvider).value;
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TalkPresence presence = status?.presence ?? TalkPresence.offline;
    final String? emoji = status?.icon;
    final String label = l10n.chatStatusOwn(
      status == null ? l10n.chatStatus : statusSummary(l10n, status),
    );
    final bool hasEmoji =
        emoji != null && emoji.isNotEmpty && PresenceBadge.shows(presence);
    final Widget face = Material(
      color: colors.surface,
      shape: CircleBorder(
        side: BorderSide(color: colors.textSecondary, width: AppSizes.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showQuickStatusSheet(context),
        child: SizedBox.square(
          dimension: AppSizes.minTouchTarget,
          child: Center(
            child: emoji != null && emoji.isNotEmpty
                ? Text(emoji, style: Theme.of(context).textTheme.titleMedium)
                : Icon(
                    presenceIcon(presence),
                    color: presenceColour(context, presence),
                  ),
          ),
        ),
      ),
    );
    final Widget button = Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: hasEmoji
            // The mark sits on the button's rim, as on an avatar, so the
            // emoji keeps the middle to itself and both stay readable.
            ? Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  face,
                  PositionedDirectional(
                    end: -AppSpacing.xs,
                    bottom: -AppSpacing.xs,
                    child: IgnorePointer(
                      child: PresenceBadge(
                        presence: presence,
                        size: _presenceMarkSize,
                      ),
                    ),
                  ),
                ],
              )
            : face,
      ),
    );
    return gap == 0
        ? button
        : Padding(
            padding: EdgeInsetsDirectional.only(start: gap),
            child: button,
          );
  }
}

/// Every state and Nextcloud's ready-made messages, each set with one
/// tap; an own message and its expiry stay on the full status screen.
Future<void> showQuickStatusSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) => _QuickStatusSheet(outer: context),
    );

class _QuickStatusSheet extends ConsumerWidget {
  const _QuickStatusSheet({required this.outer});

  /// Where the full screen opens and failures are told: the sheet is gone
  /// by then.
  final BuildContext outer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final TalkCapabilities? caps = ref.watch(talkCapabilitiesProvider).value;
    final TalkUserStatus? status = ref.watch(talkOwnStatusProvider).value;
    final List<TalkPredefinedStatus> suggestions =
        ref.watch(talkPredefinedStatusesProvider).value ??
        const <TalkPredefinedStatus>[];
    final TalkOwnStatusController controller = ref.read(
      talkOwnStatusProvider.notifier,
    );
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(outer);

    /// Closes the sheet first: the choice is made, the network may take
    /// its time, and a failure is told where the person is.
    void apply(Future<void> Function() change) {
      Navigator.of(context).pop();
      change().catchError((Object _) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.chatStatusFailed)));
      });
    }

    const EdgeInsets rowPadding = EdgeInsets.symmetric(
      horizontal: AppSpacing.xl,
    );
    final String? message = status == null || !status.hasMessage
        ? null
        : <String>[?status.icon, ?status.message].join(' ');

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                0,
                AppSpacing.xl,
                AppSpacing.sm,
              ),
              child: Semantics(
                header: true,
                child: Text(l10n.chatStatus, style: text.titleLarge),
              ),
            ),
            for (final TalkPresence p in TalkPresence.values)
              if (p.isChoosable &&
                  (p != TalkPresence.busy || (caps?.userStatusBusy ?? false)))
                ListTile(
                  contentPadding: rowPadding,
                  leading: ExcludeSemantics(
                    child: Icon(
                      presenceIcon(p),
                      color: presenceColour(context, p),
                    ),
                  ),
                  title: Text(presenceLabel(l10n, p)),
                  selected: status?.presence == p,
                  trailing: status?.presence == p
                      ? const Icon(AppIcons.check)
                      : null,
                  onTap: () => status?.presence == p
                      ? Navigator.of(context).pop()
                      : apply(() => controller.setPresence(p)),
                ),
            const Padding(padding: rowPadding, child: Divider()),
            if (message != null)
              ListTile(
                contentPadding: rowPadding,
                leading: const Icon(AppIcons.message_2),
                title: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(l10n.chatStatusMessage),
                trailing: IconButton(
                  tooltip: l10n.chatStatusRemove,
                  icon: const Icon(AppIcons.close),
                  onPressed: () => apply(controller.clearMessage),
                ),
              ),
            for (final TalkPredefinedStatus s in suggestions)
              ListTile(
                contentPadding: rowPadding,
                leading: ExcludeSemantics(
                  child: SizedBox(
                    width: AppSizes.icon,
                    child: Center(child: Text(s.icon, style: text.titleMedium)),
                  ),
                ),
                title: Text(s.message),
                subtitle: Text(
                  statusClearLabel(l10n, s.clear),
                  style: text.bodySmall?.copyWith(color: colors.textSecondary),
                ),
                onTap: () =>
                    apply(() => controller.setPredefined(s, clear: s.clear)),
              ),
            ListTile(
              contentPadding: rowPadding,
              leading: const Icon(AppIcons.edit_outlined),
              title: Text(l10n.chatStatusEditMessage),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(outer).push<void>(
                  MaterialPageRoute<void>(
                    builder: (BuildContext _) => const TalkStatusScreen(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The own state's mark on the status button: large enough to tell its
/// shape at a glance, a little under a full icon.
const double _presenceMarkSize = AppSizes.icon - AppSpacing.xxs;
