// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../l10n/l10n.dart';
import '../../notifications/application/notification_settings_controller.dart';
import '../../notifications/domain/notification_category.dart';
import '../../notifications/domain/notification_preferences.dart';

/// § 8: the opt-in "Benachrichtigungen für Gruppen-Chats", off by default,
/// with an honest note about delays and the official Talk app.
Future<void> showCommunityNotificationSettings(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext _) => const CommunityNotificationToggle(),
    );

class CommunityNotificationToggle extends ConsumerWidget {
  const CommunityNotificationToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final NotificationPreferences preferences = ref.watch(
      notificationSettingsProvider,
    );
    final bool enabled = preferences.isCategoryEnabled(
      NotificationCategory.talkMessage,
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          context.metrics.screenPadding,
          0,
          context.metrics.screenPadding,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(AppIcons.notifications_outlined),
              title: Text(l10n.communityNotificationsSetting),
              value: enabled,
              onChanged: preferences.optedIn
                  ? (bool value) => ref
                        .read(notificationSettingsProvider.notifier)
                        .setCategoryEnabled(
                          NotificationCategory.talkMessage,
                          value,
                        )
                  : null,
            ),
            Text(l10n.communityNotificationsNote),
            if (!preferences.optedIn) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(l10n.communityNotificationsNeedOptIn),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: () {
                  final GoRouter router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  router.push(AppRoutes.settingsNotifications);
                },
                icon: const Icon(AppIcons.settings_outlined),
                label: Text(l10n.communityNotificationsOpenSettings),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
