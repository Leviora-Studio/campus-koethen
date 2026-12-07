// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/prefs/mail_list_density.dart';
import '../../../core/prefs/settings_controller.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/segment_choice.dart';
import '../../../l10n/l10n.dart';

/// How much of each mail the message list shows, chosen in three steps.
class MailListDensityChoice extends ConsumerWidget {
  const MailListDensityChoice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final MailListDensity value = ref.watch(
      settingsProvider.select((AppSettings s) => s.mailListDensity),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ListTile(
          leading: const Icon(AppIcons.view_agenda_outlined),
          title: Text(l10n.settingsMailListDensity),
          subtitle: Text(l10n.settingsMailListDensitySubtitle),
        ),
        SegmentChoice<MailListDensity>(
          value: value,
          onChanged: ref.read(settingsProvider.notifier).setMailListDensity,
          segments: <(MailListDensity, String)>[
            (MailListDensity.compact, l10n.chatDensityCompact),
            (MailListDensity.standard, l10n.chatDensityStandard),
            (MailListDensity.comfortable, l10n.chatDensityComfortable),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }
}
