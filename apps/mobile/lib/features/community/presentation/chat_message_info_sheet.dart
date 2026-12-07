// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../domain/chat_message_info.dart';
import '../domain/talk_message.dart';

/// "Nachrichteninfo", opened from a message's options or by swiping it to
/// the left: when it was sent, edited and read, as far as Talk tells.
Future<void> showChatMessageInfo(
  BuildContext context, {
  required TalkMessage message,
  required ChatMessageInfo info,
  required bool group,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (BuildContext _) =>
      _InfoSheet(message: message, info: info, group: group),
);

class _InfoSheet extends StatelessWidget {
  const _InfoSheet({
    required this.message,
    required this.info,
    required this.group,
  });

  final TalkMessage message;
  final ChatMessageInfo info;
  final bool group;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final String locale = Localizations.localeOf(context).toLanguageTag();
    final DateFormat when = DateFormat.yMMMMEEEEd(locale).add_Hm();
    String at(DateTime t) => when.format(t.toLocal());

    final String? readValue = switch (info.read) {
      null => null,
      ChatReadState.read => group ? l10n.chatInfoReadAll : l10n.chatInfoReadOne,
      ChatReadState.notYet =>
        group ? l10n.chatInfoNotYetAll : l10n.chatInfoNotYetOne,
      ChatReadState.unknown => l10n.chatInfoReadUnknown,
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(l10n.chatInfoTitle, style: text.titleLarge),
          ),
          const SizedBox(height: AppSpacing.md),
          _Preview(message: message),
          const SizedBox(height: AppSpacing.sm),
          _InfoRow(
            icon: AppIcons.send_outlined,
            label: l10n.chatInfoSent,
            value: at(info.sent),
          ),
          if (info.editedAt case final DateTime edited)
            _InfoRow(
              icon: AppIcons.edit_outlined,
              label: l10n.chatInfoEdited,
              value: switch (info.editedBy) {
                final String by => l10n.chatInfoEditedBy(at(edited), by),
                null => at(edited),
              },
            ),
          if (readValue != null)
            _InfoRow(
              icon: info.read == ChatReadState.read
                  ? AppIcons.done_all
                  : AppIcons.check,
              label: l10n.chatInfoReadStatus,
              value: readValue,
            ),
          if (info.expiresAt case final DateTime expires)
            _InfoRow(
              icon: AppIcons.schedule_outlined,
              label: l10n.chatInfoExpires,
              value: at(expires),
            ),
          if (info.read != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.chatInfoNote,
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// The message itself, a few lines of it, so it is clear what the info is
/// about.
class _Preview extends StatelessWidget {
  const _Preview({required this.message});

  final TalkMessage message;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final String body = message.text.isNotEmpty
        ? message.text
        : message.file?.name ?? message.poll?.question ?? '';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.outline, width: AppSizes.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              message.authorName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium?.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (body.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xxs),
              Text(
                body,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One fact: an icon, what it is and its value, read as one.
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: <Widget>[
              Icon(icon, size: AppSizes.iconSmall, color: colors.textSecondary),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      label,
                      style: text.labelMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(value, style: text.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
