// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../app/app_routes.dart';
import '../../../core/locale/formatters.dart';
import '../../../core/prefs/mail_list_density.dart';
import '../../../core/prefs/settings_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../l10n/l10n.dart';
import '../../community/presentation/community_widgets.dart'
    show ChatInitialsAvatar;
import '../domain/mail_message.dart';
import 'mail_dates.dart';
import 'mail_delete_flow.dart';
import 'mail_message_actions.dart';

/// One row in a message list (inbox or search results), laid out like a
/// modern mail client: the correspondent's initials, name and time on the
/// first line, the subject below. An unread message is marked three ways —
/// the accent beam at the row's edge, bold type and the accent time — so
/// the state never rests on colour alone.
class MailHeaderTile extends ConsumerWidget {
  const MailHeaderTile({
    required this.header,
    required this.locale,
    this.showRecipients = false,
    this.now,
    this.preview,
    super.key,
  });

  final MailMessageHeader header;
  final String locale;
  final bool showRecipients;

  /// The moment the time labels are relative to; the current time if null.
  final DateTime? now;

  /// The first words of the message, when its body is on the device.
  final String? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool unread = !header.isSeen;
    final MailListDensity density = ref.watch(
      settingsProvider.select((AppSettings s) => s.mailListDensity),
    );
    final String correspondent = showRecipients
        ? header.to
              .map((address) => address.display)
              .where((name) => name.trim().isNotEmpty)
              .join(', ')
        : header.from.display;
    final String sender = correspondent.trim().isEmpty
        ? (showRecipients ? l10n.mailUnknownRecipients : l10n.mailUnknownSender)
        : correspondent;
    final String subject = header.subject.trim().isEmpty
        ? l10n.mailNoSubject
        : header.subject;
    final String? shownPreview =
        density.previewLines == 0 || (preview?.trim().isEmpty ?? true)
        ? null
        : preview!.trim();
    final double rowPadding = switch (density) {
      MailListDensity.compact => AppSpacing.sm,
      MailListDensity.standard => AppSpacing.md,
      MailListDensity.comfortable => AppSpacing.lg,
    };
    final String? time = header.date == null
        ? null
        : mailListTimeLabel(
            header.date!,
            now: now ?? DateTime.now(),
            locale: locale,
            l10n: l10n,
          );

    // Read and unread are coded for the eye by beam, weight and colour, all
    // invisible to a screen reader — the state goes into the row's label.
    final String label = <String>[
      unread ? l10n.mailUnreadSemantic : l10n.mailReadSemantic,
      if (header.hasAttachments) l10n.mailHasAttachmentSemantic,
      sender,
      subject,
      if (header.date != null) AppDateFormats.dateTime(header.date!, locale),
      ?shownPreview,
    ].join(', ');

    // Long press (and the matching screen reader action) deletes: the delete
    // button otherwise exists only inside the opened message.
    return MergeSemantics(
      child: Semantics(
        customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
          CustomSemanticsAction(label: l10n.mailDelete): () =>
              confirmAndDeleteMail(context, ref, header),
          CustomSemanticsAction(label: l10n.mailMove): () =>
              chooseFolderAndMoveMail(context, ref, header),
        },
        child: InkWell(
          onTap: () => context.pushNamed(
            AppRoutes.mailMessageName,
            pathParameters: <String, String>{'id': header.id},
          ),
          onLongPress: () => showMailMessageActions(context, ref, header),
          child: Semantics(
            label: label,
            excludeSemantics: true,
            child: Stack(
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.metrics.screenPadding,
                    vertical: rowPadding,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ChatInitialsAvatar(name: sender),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    sender,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.titleSmall?.copyWith(
                                      fontWeight: unread
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (header.hasAttachments) ...<Widget>[
                                  const SizedBox(width: AppSpacing.xs),
                                  Icon(
                                    AppIcons.attach_file,
                                    size: AppSizes.iconSmall - AppSpacing.xxs,
                                    color: colors.textSecondary,
                                  ),
                                ],
                                if (time != null) ...<Widget>[
                                  const SizedBox(width: AppSpacing.sm),
                                  Text(
                                    time,
                                    style: text.labelSmall?.copyWith(
                                      color: unread
                                          ? colors.primary
                                          : colors.textSecondary,
                                      fontWeight: unread
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              subject,
                              maxLines:
                                  shownPreview == null &&
                                      density != MailListDensity.compact
                                  ? 2
                                  : 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium?.copyWith(
                                color: unread
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                                fontWeight: unread
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                            if (shownPreview != null)
                              Text(
                                shownPreview,
                                maxLines: density.previewLines,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall?.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (unread)
                  PositionedDirectional(
                    start: 0,
                    top: rowPadding,
                    bottom: rowPadding,
                    width: AppSizes.beam,
                    child: ColoredBox(color: colors.accent),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The heading above a group of messages ("Heute", "Gestern", "Mai 2026").
class MailSectionHeading extends StatelessWidget {
  const MailSectionHeading({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          context.metrics.screenPadding,
          AppSpacing.lg,
          context.metrics.screenPadding,
          AppSpacing.xs,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
