// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import '../../../core/links/safe_link_launcher.dart';
import '../../../core/text/unbroken_runs.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../l10n/l10n.dart';

/// Asks before a link from a received message leaves the app, and shows
/// where it really leads.
///
/// Anyone can send a message, and the visible text of a link is theirs to
/// choose: "moodle.hs-anhalt.de" or "Hier anmelden" can lead anywhere, and so
/// can `https://moodle.hs-anhalt.de@attacker.example/`. The dialog names the
/// address the launcher would open, its host set apart. Both are read from
/// the parsed address, so a look-alike letter from another script or a
/// direction override shows up percent-encoded instead of passing for the
/// real thing.
///
/// Returns whether the reader chose to open it. An address that does not
/// parse is never confirmed.
Future<bool> confirmMailLink(BuildContext context, String url) async {
  // Parsed as `SafeLinkLauncher` parses it, so what is shown is what opens.
  if (!SafeLinkLauncher.isAllowed(url)) return false;
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  // The host of a web address; the address or number of mailto: and tel:.
  final String target = uri.host.isNotEmpty ? uri.host : uri.path;
  final AppLocalizations l10n = context.l10n;
  final TextTheme text = Theme.of(context).textTheme;
  final AppColors colors = context.colors;
  final bool? open = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(l10n.mailLinkConfirmTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.mailLinkConfirmLeadsTo),
            const SizedBox(height: AppSpacing.xs),
            Text(
              breakUnbrokenRuns(target),
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.xxs),
            // The whole address, for the path; the host above is what counts.
            Text(
              breakUnbrokenRuns(uri.toString()),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(l10n.mailLinkConfirmHint),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.mailCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.mailLinkConfirmOpen),
        ),
      ],
    ),
  );
  return open ?? false;
}
