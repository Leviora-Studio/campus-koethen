// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/dev/tap_streak.dart';
import '../../../core/links/safe_link_launcher.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../../settings/domain/direct_service.dart';
import '../../university_account/application/university_service_connector.dart';
import '../application/grades_providers.dart';

/// Existing HIS-QIS accounts are kept solely so the user can delete their
/// encrypted local state. This screen never reads the cache or sends a request
/// to the legacy host.
class LegacyQisUnavailableScreen extends ConsumerStatefulWidget {
  const LegacyQisUnavailableScreen({super.key});

  /// The notice itself; ten quick taps on it are the hidden developer option.
  static const Key unlockArea = ValueKey<String>('legacyQisUnlockArea');

  @override
  ConsumerState<LegacyQisUnavailableScreen> createState() =>
      _LegacyQisUnavailableScreenState();
}

class _LegacyQisUnavailableScreenState
    extends ConsumerState<LegacyQisUnavailableScreen> {
  /// Ten quick taps on the notice switch HIS-QIS back on (developer option).
  final TapStreak _unlockTaps = TapStreak();

  void _countUnlockTap() {
    if (!_unlockTaps.tap()) return;
    unawaited(
      ref.read(gradesLegacyQisDeveloperUnlockProvider.notifier).unlock(),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.gradesLegacyQisDeveloperOptionUnlocked),
      ),
    );
  }

  Future<void> _openBrowser(BuildContext context, WidgetRef ref) async {
    final LinkLaunchResult result = await ref
        .read(linkLauncherProvider)
        .open(ref.read(legacyQisProfileProvider).portalUrl);
    if (result != LinkLaunchResult.opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.errorLinkNotOpened)));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    try {
      await ref
          .read(universityServiceConnectorProvider)
          .disconnect(DirectService.grades);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.gradesDeleteIncomplete)),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final AppLocalizations l10n = context.l10n;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l10n.gradesDeleteConfirmTitle),
        content: Text(l10n.gradesDeleteConfirmBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.gradesCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.gradesDeleteConfirm),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !context.mounted) return;
    await _delete(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ScreenScaffold(
      title: l10n.gradesTitle,
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(context.metrics.screenPadding),
          // Taps on the buttons stay with the buttons; only the notice
          // itself counts towards the developer option.
          child: GestureDetector(
            key: LegacyQisUnavailableScreen.unlockArea,
            behavior: HitTestBehavior.translucent,
            onTap: _countUnlockTap,
            child: EmptyView(
              icon: AppIcons.error_outline,
              title: l10n.gradesLegacyQisUnavailableTitle,
              message: l10n.gradesLegacyQisUnavailableBody,
              action: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: () => _openBrowser(context, ref),
                    icon: const Icon(AppIcons.open_in_new),
                    label: Text(l10n.gradesLegacyQisOpenBrowser),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: () => _confirmDelete(context, ref),
                    child: Text(l10n.gradesDeleteAction),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
