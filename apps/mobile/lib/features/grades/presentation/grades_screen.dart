// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/widgets/state_views.dart';
import '../../../core/links/safe_link_launcher.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../l10n/l10n.dart';
import '../application/grade_account_controller.dart';
import '../application/grades_providers.dart';
import '../domain/grade_portal.dart';
import '../../settings/domain/direct_service.dart';
import '../../university_account/application/university_service_connector.dart';
import 'grade_messages.dart';
import 'grade_setup_screen.dart';
import 'grades_overview_screen.dart';

/// Entry point of the grades area at `/more/grades`.
///
/// A pure gate: the setup screen while no account is stored, the overview once
/// one exists. Signing in and deleting the account both flow through
/// [gradeAccountControllerProvider], so the switch is automatic.
class GradesScreen extends ConsumerWidget {
  const GradesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<GradeAccountState> account = ref.watch(
      gradeAccountControllerProvider,
    );
    return account.when(
      loading: () => const Scaffold(body: LoadingView()),
      // A keystore that failed to open — after an OS update, say — is not the
      // same as "no account". Falling back to the sign-in form makes a stored
      // account look deleted and sends people to re-enter a password that was
      // never the problem.
      error: (Object error, _) => Scaffold(
        body: EmptyView(
          icon: AppIcons.error_outline,
          title: l10n.gradesAccountLoadFailedTitle,
          message:
              '${l10n.gradesAccountLoadFailedBody} '
              '${gradeFailureMessage(l10n, error)}',
          action: FilledButton.icon(
            onPressed: () => ref.invalidate(gradeAccountControllerProvider),
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.gradesRetry),
          ),
        ),
      ),
      data: (GradeAccountState state) {
        final bool legacyQisIsBlocked =
            state.activePortal?.isTemporarilyUnavailable ?? false;
        if (legacyQisIsBlocked) return const _LegacyQisUnavailableScreen();
        return state.isSignedIn
            ? const GradesOverviewScreen()
            : const GradeSetupScreen();
      },
    );
  }
}

/// Existing HIS-QIS accounts are kept solely so the user can delete their
/// encrypted local state. This screen never reads the cache or sends a request
/// to the legacy host.
class _LegacyQisUnavailableScreen extends ConsumerWidget {
  const _LegacyQisUnavailableScreen();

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
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    return ScreenScaffold(
      title: l10n.gradesTitle,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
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
    );
  }
}
