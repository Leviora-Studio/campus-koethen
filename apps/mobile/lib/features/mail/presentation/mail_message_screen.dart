// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../app/app_routes.dart';
import '../../../core/locale/formatters.dart';
import '../../../core/text/unbroken_runs.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_typography.dart';
import '../../community/presentation/community_widgets.dart'
    show ChatInitialsAvatar;
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/mail_account_controller.dart';
import '../application/mail_folders.dart';
import '../application/mail_inbox_controller.dart';
import '../domain/mail_failure.dart';
import '../domain/mail_message.dart';
import 'compose_draft.dart';
import 'mail_attachment_view.dart';
import 'mail_dates.dart';
import 'mail_error_messages.dart';
import 'mail_html_body.dart';
import 'mail_message_actions.dart';
import '../../../core/widgets/screen_scaffold.dart';

/// Reads one message with a native renderer for mail HTML.
class MailMessageScreen extends ConsumerStatefulWidget {
  const MailMessageScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<MailMessageScreen> createState() => _MailMessageScreenState();
}

class _MailMessageScreenState extends ConsumerState<MailMessageScreen> {
  bool _deleting = false;

  /// Opens the compose screen pre-filled as a reply (or reply-all) to [detail].
  void _reply(
    BuildContext context,
    MailMessageDetail detail, {
    required bool all,
  }) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).languageCode;
    final String sender = detail.from.display.trim().isEmpty
        ? detail.from.email
        : detail.from.display;
    final String date = detail.date != null
        ? AppDateFormats.dateTime(detail.date!, locale)
        : '';
    final String attribution = l10n.mailReplyAttribution(date, sender);
    final String self =
        ref.read(mailAccountControllerProvider).value?.emailAddress ?? '';

    final ComposeDraft draft = all
        ? ComposeDraft.replyAll(
            detail,
            selfEmail: self,
            attribution: attribution,
          )
        : ComposeDraft.reply(detail, attribution: attribution);
    context.push(AppRoutes.mailCompose, extra: draft);
  }

  /// Opens the compose screen with [detail] forwarded: its header block,
  /// its text and its attachments, the recipients left to the writer.
  void _forward(
    BuildContext context,
    MailMessageDetail detail,
    MailMessageRef messageRef,
  ) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).languageCode;
    String names(List<MailAddress> addresses) =>
        addresses.map(_withAddress).join(', ');
    final String header = forwardHeader(
      title: l10n.mailForwardedMessage,
      lines: <(String, String)>[
        (l10n.mailHeaderFrom, _withAddress(detail.from)),
        (
          l10n.mailHeaderDate,
          detail.date == null
              ? ''
              : AppDateFormats.dateTime(detail.date!, locale),
        ),
        (l10n.mailComposeSubject, detail.subject),
        (l10n.mailHeaderTo, names(detail.to)),
        (l10n.mailHeaderCc, names(detail.cc)),
      ],
    );
    context.push(
      AppRoutes.mailCompose,
      extra: ComposeDraft.forward(detail, header: header, source: messageRef),
    );
  }

  static String _withAddress(MailAddress address) {
    final String name = address.display.trim();
    return name.isEmpty || name == address.email
        ? address.email
        : '$name <${address.email}>';
  }

  Future<void> _delete(MailMessageRef messageRef) async {
    final AppLocalizations l10n = context.l10n;
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: Text(l10n.mailDeleteConfirmTitle),
            content: Text(l10n.mailDeleteConfirmBody),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.mailCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.mailDeleteConfirm),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await ref
          .read(mailInboxControllerProvider.notifier)
          .deleteMessage(messageRef);
      if (!mounted) return;
      final NavigatorState navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.mailDeleteSuccess)));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(mailFailureMessage(l10n, error))));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _move(MailMessageDetail detail) async {
    final bool moved = await chooseFolderAndMoveMail(
      context,
      ref,
      MailMessageHeader(
        id: detail.id,
        subject: detail.subject,
        from: detail.from,
        to: detail.to,
        date: detail.date,
        isSeen: true,
        hasAttachments: detail.hasAttachments,
      ),
    );
    if (!moved || !mounted) return;
    final NavigatorState navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).languageCode;
    final MailMessageRef messageRef = (
      mailboxPath: ref.watch(selectedMailboxProvider).path,
      id: widget.id,
    );
    final AsyncValue<MailMessageDetail> message = ref.watch(
      mailMessageProvider(messageRef),
    );
    final MailMessageDetail? detail = message.value;
    final String self =
        ref.watch(mailAccountControllerProvider).value?.emailAddress ?? '';

    return ScreenScaffold(
      title: l10n.navMailShort,
      actions: detail == null
          ? null
          : <Widget>[
              IconButton(
                onPressed: _deleting ? null : () => _move(detail),
                tooltip: l10n.mailMove,
                icon: const Icon(AppIcons.folder_outlined),
              ),
              IconButton(
                onPressed: _deleting ? null : () => _delete(messageRef),
                tooltip: l10n.mailDelete,
                icon: _deleting
                    ? const SizedBox.square(
                        dimension: AppSizes.icon,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(AppIcons.delete_outline),
              ),
            ],
      body: message.when(
        loading: () => const LoadingView(),
        error: (Object error, _) => EmptyView(
          icon: AppIcons.error_outline,
          message: mailFailureMessage(l10n, error),
          action: FilledButton.icon(
            onPressed: () => ref.invalidate(mailMessageProvider(messageRef)),
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.mailRetry),
          ),
        ),
        data: (MailMessageDetail detail) => Column(
          children: <Widget>[
            Expanded(
              child: _MessageBody(
                detail: detail,
                locale: locale,
                selfEmail: self,
                messageRef: messageRef,
              ),
            ),
            _ReplyBar(
              enabled: !_deleting,
              offerReplyAll: _replyAllAddsRecipients(detail, self),
              onReply: () => _reply(context, detail, all: false),
              onReplyAll: () => _reply(context, detail, all: true),
              onForward: () => _forward(context, detail, messageRef),
            ),
          ],
        ),
      ),
    );
  }

  /// "Reply all" only earns its own button when it reaches more people than
  /// a plain reply does.
  static bool _replyAllAddsRecipients(MailMessageDetail detail, String self) {
    final Set<String> others = <String>{
      for (final MailAddress a in <MailAddress>[...detail.to, ...detail.cc])
        if (a.email.trim().isNotEmpty &&
            a.email.trim().toLowerCase() != self.trim().toLowerCase())
          a.email.trim().toLowerCase(),
    }..remove(detail.from.email.trim().toLowerCase());
    return others.isNotEmpty;
  }
}

/// The answers to a message and its forward, always within reach at the
/// bottom.
class _ReplyBar extends StatelessWidget {
  const _ReplyBar({
    required this.enabled,
    required this.offerReplyAll,
    required this.onReply,
    required this.onReplyAll,
    required this.onForward,
  });

  final bool enabled;
  final bool offerReplyAll;
  final VoidCallback onReply;
  final VoidCallback onReplyAll;
  final VoidCallback onForward;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.outline, width: AppSizes.hairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.metrics.screenPadding,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: enabled ? onReply : null,
                  icon: const Icon(AppIcons.reply),
                  label: Text(
                    l10n.mailReply,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (offerReplyAll) ...<Widget>[
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: enabled ? onReplyAll : null,
                    icon: const Icon(AppIcons.reply_all),
                    label: Text(
                      l10n.mailReplyAll,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: AppSpacing.sm),
              IconButton.outlined(
                onPressed: enabled ? onForward : null,
                tooltip: l10n.mailForward,
                icon: const Icon(AppIcons.forward),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBody extends StatelessWidget {
  const _MessageBody({
    required this.detail,
    required this.locale,
    required this.selfEmail,
    required this.messageRef,
  });

  final MailMessageDetail detail;
  final String locale;
  final String selfEmail;
  final MailMessageRef messageRef;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final String subject = detail.subject.trim().isEmpty
        ? l10n.mailNoSubject
        : detail.subject;
    final double padding = context.metrics.screenPadding;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        padding,
        AppSpacing.lg,
        padding,
        AppSpacing.xxl,
      ),
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            // Any sender writes the headers, of any length.
            breakUnbrokenRuns(subject),
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _MessageHeader(detail: detail, locale: locale, selfEmail: selfEmail),
        const SizedBox(height: AppSpacing.lg),
        Divider(height: AppSizes.hairline, color: colors.outline),
        if (detail.hasAttachments) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: <Widget>[
              Icon(
                AppIcons.attach_file,
                size: AppSizes.iconSmall,
                color: colors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Semantics(
                header: true,
                child: Text(l10n.mailAttachmentsTitle, style: text.titleSmall),
              ),
              const SizedBox(width: AppSpacing.sm),
              Semantics(
                label: l10n.mailAttachmentCount(detail.attachments.length),
                excludeSemantics: true,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs,
                    ),
                    child: Text(
                      '${detail.attachments.length}',
                      style: text.labelMedium?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          _AttachmentList(
            messageRef: messageRef,
            attachments: detail.attachments,
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        if (detail.html != null)
          MailHtmlBody(key: ValueKey(messageRef), detail: detail)
        else
          MailPlainTextBody(text: detail.body),
      ],
    );
  }
}

/// Who wrote, to whom and when — compact by default, with every address on
/// request, like the reading pane of a desktop mail client.
class _MessageHeader extends StatefulWidget {
  const _MessageHeader({
    required this.detail,
    required this.locale,
    required this.selfEmail,
  });

  final MailMessageDetail detail;
  final String locale;
  final String selfEmail;

  @override
  State<_MessageHeader> createState() => _MessageHeaderState();
}

class _MessageHeaderState extends State<_MessageHeader> {
  bool _expanded = false;

  String _name(AppLocalizations l10n, MailAddress address) {
    final String email = address.email.trim().toLowerCase();
    if (email.isNotEmpty && email == widget.selfEmail.trim().toLowerCase()) {
      return l10n.mailHeaderMe;
    }
    return address.display;
  }

  String _summary(AppLocalizations l10n) {
    final List<String> names = <String>[
      for (final MailAddress a in <MailAddress>[
        ...widget.detail.to,
        ...widget.detail.cc,
      ])
        if (_name(l10n, a).trim().isNotEmpty) _name(l10n, a),
    ];
    if (names.isEmpty) return l10n.mailUnknownRecipients;
    final String shown = names.take(2).join(', ');
    return l10n.mailRecipientLine(
      names.length > 2
          ? '$shown ${l10n.mailRecipientsMore(names.length - 2)}'
          : shown,
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final MailMessageDetail detail = widget.detail;
    final String sender = detail.from.display.trim().isEmpty
        ? l10n.mailUnknownSender
        : detail.from.display;
    final bool showEmail =
        detail.from.name != null &&
        detail.from.name!.trim().isNotEmpty &&
        detail.from.email.trim().isNotEmpty;
    final DateTime? date = detail.date?.toLocal();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ChatInitialsAvatar(name: sender),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          breakUnbrokenRuns(sender),
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (date != null) ...<Widget>[
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          mailListTimeLabel(
                            date,
                            now: DateTime.now(),
                            locale: widget.locale,
                            l10n: l10n,
                          ),
                          style: text.labelMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (showEmail)
                    Text(
                      breakUnbrokenRuns(detail.from.email),
                      style: context.type.dataSmall,
                    ),
                  const SizedBox(height: AppSpacing.xxs),
                  InkWell(
                    onTap: () => setState(() => _expanded = !_expanded),
                    borderRadius: BorderRadius.circular(AppRadius.tight),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppSizes.minTouchTarget - AppSpacing.md,
                      ),
                      child: Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              _summary(l10n),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          Semantics(
                            button: true,
                            label: _expanded
                                ? l10n.mailHeaderDetailsHide
                                : l10n.mailHeaderDetailsShow,
                            child: Icon(
                              _expanded
                                  ? AppIcons.keyboard_arrow_up
                                  : AppIcons.keyboard_arrow_down,
                              size: AppSizes.iconSmall,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: context.motion.medium,
          curve: context.motion.curve,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: _HeaderDetails(
                    detail: detail,
                    locale: widget.locale,
                    name: (MailAddress a) => _name(l10n, a),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _HeaderDetails extends StatelessWidget {
  const _HeaderDetails({
    required this.detail,
    required this.locale,
    required this.name,
  });

  final MailMessageDetail detail;
  final String locale;
  final String Function(MailAddress) name;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;

    String addresses(List<MailAddress> list) => list
        .map((MailAddress a) {
          final String shown = name(a);
          return a.email.isNotEmpty && shown != a.email
              ? '$shown <${a.email}>'
              : shown;
        })
        .join('\n');

    final List<(String, String)> rows = <(String, String)>[
      (l10n.mailHeaderFrom, addresses(<MailAddress>[detail.from])),
      if (detail.to.isNotEmpty) (l10n.mailHeaderTo, addresses(detail.to)),
      if (detail.cc.isNotEmpty) (l10n.mailHeaderCc, addresses(detail.cc)),
      if (detail.replyTo.isNotEmpty)
        (l10n.mailHeaderReplyTo, addresses(detail.replyTo)),
      if (detail.date != null)
        (
          l10n.mailHeaderDate,
          AppDateFormats.dateTime(detail.date!.toLocal(), locale),
        ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.badge),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: SelectionArea(
          child: Table(
            columnWidths: const <int, TableColumnWidth>{
              0: IntrinsicColumnWidth(),
              1: FlexColumnWidth(),
            },
            children: <TableRow>[
              for (final (int i, (String label, String value)) in rows.indexed)
                TableRow(
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        top: i == 0 ? 0 : AppSpacing.sm,
                        end: AppSpacing.md,
                      ),
                      child: Text(
                        label,
                        style: text.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.sm),
                      child: Text(
                        breakUnbrokenRuns(value),
                        style: context.type.data.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AttachmentList extends ConsumerStatefulWidget {
  const _AttachmentList({required this.messageRef, required this.attachments});

  final MailMessageRef messageRef;
  final List<MailAttachment> attachments;

  @override
  ConsumerState<_AttachmentList> createState() => _AttachmentListState();
}

class _AttachmentListState extends ConsumerState<_AttachmentList> {
  late List<MailAttachment> _attachments = widget.attachments;
  Future<MailMessageDetail>? _activeDownload;

  @override
  void didUpdateWidget(_AttachmentList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachments != widget.attachments) {
      _attachments = widget.attachments;
    }
  }

  Future<MailAttachment> _download(int index) async {
    final Future<MailMessageDetail> request = _activeDownload ??= ref
        .read(mailInboxControllerProvider.notifier)
        .downloadAttachments(widget.messageRef);
    try {
      final MailMessageDetail detail = await request;
      if (index >= detail.attachments.length) {
        throw const MailFailure(MailFailureKind.protocol);
      }
      if (mounted) setState(() => _attachments = detail.attachments);
      return detail.attachments[index];
    } finally {
      if (identical(_activeDownload, request)) _activeDownload = null;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      for (final (int index, MailAttachment attachment) in _attachments.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: MailAttachmentView(
            key: ValueKey<String>(
              '${widget.messageRef.mailboxPath}/${widget.messageRef.id}/$index',
            ),
            attachment: attachment,
            onDownload: () => _download(index),
          ),
        ),
    ],
  );
}
