// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/section_header.dart';
import '../../../l10n/l10n.dart';

/// "Rechtliches": about the app, imprint and privacy — the same block at the
/// end of the settings and of "Mehr".
class LegalSection extends StatelessWidget {
  const LegalSection({super.key});

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    Widget link(IconData icon, String title, String route) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(AppIcons.chevron_right),
      onTap: () => context.push(route),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(label: l10n.settingsSectionLegal),
        link(AppIcons.info_outline, l10n.settingsAbout, AppRoutes.about),
        link(AppIcons.gavel_outlined, l10n.settingsImprint, AppRoutes.imprint),
        link(
          AppIcons.privacy_tip_outlined,
          l10n.settingsPrivacy,
          AppRoutes.privacy,
        ),
      ],
    );
  }
}
