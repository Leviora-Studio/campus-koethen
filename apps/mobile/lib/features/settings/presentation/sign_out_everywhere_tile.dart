// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/theme/app_dimensions.dart';
import '../../../l10n/l10n.dart';
import '../../community/application/talk_account_controller.dart';
import '../application/sign_out_everywhere_controller.dart';
import '../domain/direct_service.dart';
import '../../university_account/application/university_account_controller.dart';

extension on DirectService {
  /// Reuses each feature's own screen title so the name never drifts out of
  /// sync with what the user sees when actually signing in.
  String label(AppLocalizations l10n) => switch (this) {
    DirectService.mail => l10n.settingsSectionMail,
    DirectService.moodle => l10n.moodleTitle,
    DirectService.grades => l10n.gradesTitle,
    DirectService.nextcloud => l10n.nextcloudTitle,
  };
}

/// Completely removes the central identity after every connected direct
/// service has completed its own canonical logout/wipe.
class SignOutEverywhereTile extends ConsumerStatefulWidget {
  const SignOutEverywhereTile({super.key});

  @override
  ConsumerState<SignOutEverywhereTile> createState() =>
      _SignOutEverywhereTileState();
}

class _SignOutEverywhereTileState extends ConsumerState<SignOutEverywhereTile> {
  /// True while the sign-outs are running.
  ///
  /// Signing out of several services means several network round trips, and
  /// tile used to look completely idle throughout — so a second tap was easy
  /// and the wait was unexplained.
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<DirectService> connected = ref.watch(
      connectedDirectServicesProvider,
    );
    final bool talkConnected = ref.watch(
      talkAccountControllerProvider.select(
        (AsyncValue<Object?> value) => value.value != null,
      ),
    );
    final bool hasIdentity = ref.watch(
      universityAccountControllerProvider.select(
        (AsyncValue<UniversityAccountState> value) =>
            value.value?.hasIdentity ?? false,
      ),
    );
    final ColorScheme colors = Theme.of(context).colorScheme;

    return ListTile(
      leading: _busy
          ? const SizedBox(
              width: AppSizes.icon,
              height: AppSizes.icon,
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.xs),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : Icon(AppIcons.delete_outline, color: colors.error),
      title: Text(
        l10n.settingsSignOutEverywhere,
        style: !_busy ? TextStyle(color: colors.error) : null,
      ),
      subtitle: Text(
        hasIdentity
            ? l10n.universityAccountDeleteSubtitle
            : l10n.settingsSignOutEverywhereSubtitle(
                connected.length + (talkConnected ? 1 : 0),
              ),
      ),
      enabled: !_busy,
      onTap: !_busy
          ? () => _confirmAndSignOut(context, ref, connected, talkConnected)
          : null,
    );
  }

  Future<void> _confirmAndSignOut(
    BuildContext context,
    WidgetRef ref,
    List<DirectService> connected,
    bool talkConnected,
  ) async {
    final AppLocalizations l10n = context.l10n;
    final String serviceNames = <String>[
      for (final DirectService s in connected) s.label(l10n),
      if (talkConnected) l10n.communityTitle,
    ].join(', ');

    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            icon: Icon(
              AppIcons.delete_outline,
              color: Theme.of(dialogContext).colorScheme.error,
            ),
            title: Text(l10n.settingsSignOutEverywhereConfirmTitle),
            content: Text(
              serviceNames.isEmpty
                  ? l10n.universityAccountDeleteConfirmNoServices
                  : l10n.settingsSignOutEverywhereConfirmMessage(serviceNames),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(
                  MaterialLocalizations.of(dialogContext).cancelButtonLabel,
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.universityAccountDeleteConfirmAction),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !context.mounted) return;

    await _runSignOut(context, ref);
  }

  /// Runs the actual sign-out and reports the outcome. On a partial failure it
  /// offers a retry. The service layer deliberately re-runs every idempotent
  /// canonical wipe because controller error states are not proof that no
  /// credentials remain.
  Future<void> _runSignOut(BuildContext context, WidgetRef ref) async {
    final AppLocalizations l10n = context.l10n;
    setState(() => _busy = true);
    final SignOutEverywhereResult result;
    try {
      result = await ref.read(signOutEverywhereServiceProvider).signOutAll();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!context.mounted) return;

    if (result.isFullSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsSignOutEverywhereSuccess)),
      );
      return;
    }

    if (result.failedServices.isEmpty &&
        result.talkSignedOut &&
        !result.identityDeleted) {
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          icon: Icon(
            AppIcons.error_outline,
            color: Theme.of(dialogContext).colorScheme.error,
          ),
          title: Text(l10n.universityAccountDeleteIncompleteTitle),
          content: Text(l10n.universityAccountDeleteIncompleteMessage),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                MaterialLocalizations.of(dialogContext).okButtonLabel,
              ),
            ),
          ],
        ),
      );
      return;
    }

    final String failedNames = <String>[
      for (final DirectService s in result.failedServices) s.label(l10n),
      if (!result.talkSignedOut) l10n.communityTitle,
    ].join(', ');
    final bool retry =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            icon: Icon(
              AppIcons.error_outline,
              color: Theme.of(dialogContext).colorScheme.error,
            ),
            title: Text(l10n.settingsSignOutEverywherePartialTitle),
            content: Text(
              l10n.settingsSignOutEverywherePartialMessage(failedNames),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(
                  MaterialLocalizations.of(dialogContext).okButtonLabel,
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.settingsSignOutEverywhereRetry),
              ),
            ],
          ),
        ) ??
        false;
    if (!retry || !context.mounted) return;

    await _runSignOut(context, ref);
  }
}
