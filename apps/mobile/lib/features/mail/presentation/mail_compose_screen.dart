// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/documents/app_document.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../l10n/l10n.dart';
import '../application/mail_account_controller.dart';
import '../application/mail_compose_controller.dart';
import '../application/mail_inbox_controller.dart';
import '../data/mail_attachment_picker.dart';
import '../domain/mail_credentials.dart';
import '../domain/mail_failure.dart';
import '../domain/mail_gateway.dart';
import '../domain/mail_message.dart';
import 'compose_draft.dart';
import 'mail_error_messages.dart';
import 'mail_html_body.dart';
import 'recipient_field.dart';
import 'reply_quote.dart';
import '../../../core/widgets/screen_scaffold.dart';

/// A file picked for this draft: the port's handle plus its size, resolved
/// once right after picking so the list can show it without an async gap.
class _DraftAttachment {
  _DraftAttachment({required this.file, required this.sizeBytes});

  final PickedMailFile file;
  final int? sizeBytes;
}

/// An attachment of the forwarded message, read like a picked file. The
/// bytes the device holds are used as they are; the others are fetched
/// from the server once, for all attachments together, when the message is
/// sent.
class _ForwardedMailFile implements PickedMailFile {
  _ForwardedMailFile(this._attachment, this._index, this._original);

  final MailAttachment _attachment;
  final int _index;
  final Future<MailMessageDetail> Function() _original;

  @override
  String get filename => _attachment.filename;

  @override
  String get mediaType => _attachment.mediaType;

  @override
  Future<int?> sizeBytes() async {
    final int? known = _attachment.bytes?.length ?? _attachment.sizeBytes;
    if (known != null) return known;
    try {
      return (await _bytes()).length;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List> readBytes({
    int maxBytes = MailAttachmentLimits.maxFileBytes,
  }) async {
    final Uint8List bytes = await _bytes();
    if (bytes.length > maxBytes) {
      throw const MailAttachmentLimitException(
        MailAttachmentBudgetIssue.fileTooLarge,
      );
    }
    return bytes;
  }

  Future<Uint8List> _bytes() async {
    final Uint8List? held = _attachment.bytes;
    if (held != null) return held;
    final List<MailAttachment> fetched = (await _original()).attachments;
    // The server lists the parts in the same order; the name confirms it.
    final MailAttachment? match =
        _index < fetched.length && fetched[_index].filename == filename
        ? fetched[_index]
        : fetched
              .where((MailAttachment a) => a.filename == filename)
              .firstOrNull;
    final Uint8List? bytes = match?.bytes;
    if (bytes == null) {
      throw const MailFailure(MailFailureKind.attachmentUnreadable);
    }
    return bytes;
  }
}

/// Compose a text-only message. The sender is always the signed-in account
/// address — there is no From field to edit. A send in flight disables the
/// button, and the controller ignores a second trigger, so a message is never
/// sent twice.
///
/// The screen closes the instant the SMTP submission succeeds; storing the Sent
/// copy happens in the background so the user is never left on a spinner after
/// the message has actually left.
class MailComposeScreen extends ConsumerStatefulWidget {
  const MailComposeScreen({this.draft, super.key});

  /// Optional pre-filled content (a reply or reply-all).
  final ComposeDraft? draft;

  @override
  ConsumerState<MailComposeScreen> createState() => _MailComposeScreenState();
}

class _MailComposeScreenState extends ConsumerState<MailComposeScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _toController;
  late final TextEditingController _ccController;
  late final TextEditingController _subjectController;
  late final TextEditingController _bodyController;
  final FocusNode _toFocus = FocusNode();
  final FocusNode _ccFocus = FocusNode();

  /// The message being answered or forwarded; null for a new message.
  ReplyQuote? get _quote => widget.draft?.quote;

  String _title(AppLocalizations l10n) => switch (_quote) {
    null => l10n.mailComposeTitle,
    ReplyQuote(forwarded: true) => l10n.mailForward,
    _ => l10n.mailReply,
  };

  /// Ephemeral compose-only state — like the text controllers, this never
  /// leaves the screen except mapped into an [OutgoingMessage] at send time.
  final List<_DraftAttachment> _attachments = <_DraftAttachment>[];

  /// True from the tap on "send" until the send has ended. Reading the
  /// attachments and formatting a large quote take a while before the
  /// controller marks the send as running; a second tap meanwhile prepared,
  /// and sent, the message again.
  bool _preparing = false;

  @override
  void initState() {
    super.initState();
    final ComposeDraft draft = widget.draft ?? const ComposeDraft();
    _toController = TextEditingController(text: draft.to.join(', '));
    _ccController = TextEditingController(text: draft.cc.join(', '));
    _subjectController = TextEditingController(text: draft.subject);
    _bodyController = TextEditingController(text: draft.body);
    final ({String mailboxPath, String id})? source = draft.forwardSource;
    Future<MailMessageDetail>? original;
    Future<MailMessageDetail> fetchOriginal() => original ??= source == null
        ? Future<MailMessageDetail>.error(
            const MailFailure(MailFailureKind.attachmentUnreadable),
          )
        : ref
              .read(mailInboxControllerProvider.notifier)
              .downloadAttachments(source);
    for (final (int index, MailAttachment attachment)
        in draft.forwardedAttachments.indexed) {
      _attachments.add(
        _DraftAttachment(
          file: _ForwardedMailFile(attachment, index, fetchOriginal),
          sizeBytes: attachment.bytes?.length ?? attachment.sizeBytes,
        ),
      );
    }
  }

  @override
  void dispose() {
    _toController.dispose();
    _ccController.dispose();
    _subjectController.dispose();
    _bodyController.dispose();
    _toFocus.dispose();
    _ccFocus.dispose();
    super.dispose();
  }

  static final RegExp _separator = RegExp(r'[,;]');

  /// Splits a recipient field on commas/semicolons into trimmed addresses.
  List<String> _parseRecipients(String raw) => raw
      .split(_separator)
      .map((String value) => value.trim())
      .where((String value) => value.isNotEmpty)
      .toList();

  /// Opens the OS file picker and appends every chosen file to the draft. A
  /// cancelled picker leaves the draft — including any already-picked
  /// attachments — unchanged.
  Future<void> _pickAttachments() async {
    final MailFilePickResult result = await ref
        .read(mailAttachmentPickerProvider)
        .pickFiles();
    if (result is! MailFilesPicked) return;

    final List<_DraftAttachment> picked = <_DraftAttachment>[];
    int total = _attachmentTotalBytes;
    if (_attachments.length + result.files.length >
        MailAttachmentLimits.maxCount) {
      _showAttachmentError(MailFailureKind.attachmentLimitExceeded);
      return;
    }
    for (final PickedMailFile file in result.files) {
      final int? size = await file.sizeBytes();
      if (size == null) {
        _showAttachmentError(MailFailureKind.attachmentUnreadable);
        return;
      }
      total += size;
      if (size > MailAttachmentLimits.maxFileBytes ||
          total > MailAttachmentLimits.maxTotalBytes) {
        _showAttachmentError(MailFailureKind.attachmentLimitExceeded);
        return;
      }
      picked.add(_DraftAttachment(file: file, sizeBytes: size));
    }
    if (!mounted) return;
    setState(() => _attachments.addAll(picked));
  }

  void _removeAttachment(int index) {
    setState(() => _attachments.removeAt(index));
  }

  int get _attachmentTotalBytes => _attachments.fold<int>(
    0,
    (int total, _DraftAttachment attachment) =>
        total + (attachment.sizeBytes ?? 0),
  );

  void _showAttachmentError(MailFailureKind kind) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(mailFailureMessage(context.l10n, MailFailure(kind))),
      ),
    );
  }

  /// Reads every picked file's CURRENT bytes — deliberately not the bytes
  /// captured at pick time — so a file that became unreadable in between
  /// (deleted, moved, permission revoked) is caught here rather than sent
  /// silently stale or not at all.
  Future<List<OutgoingAttachment>> _readAttachments() async {
    if (_attachments.length > MailAttachmentLimits.maxCount) {
      throw const MailFailure(MailFailureKind.attachmentLimitExceeded);
    }
    final List<OutgoingAttachment> result = <OutgoingAttachment>[];
    int total = 0;
    for (final _DraftAttachment attachment in _attachments) {
      final int? currentSize = await attachment.file.sizeBytes();
      if (currentSize == null) {
        throw const MailFailure(MailFailureKind.attachmentUnreadable);
      }
      if (currentSize > MailAttachmentLimits.maxFileBytes ||
          total + currentSize > MailAttachmentLimits.maxTotalBytes) {
        throw const MailFailure(MailFailureKind.attachmentLimitExceeded);
      }
      final int remaining = MailAttachmentLimits.maxTotalBytes - total;
      final int readLimit = remaining < MailAttachmentLimits.maxFileBytes
          ? remaining
          : MailAttachmentLimits.maxFileBytes;
      final Uint8List bytes;
      try {
        bytes = await attachment.file.readBytes(maxBytes: readLimit);
      } on MailAttachmentLimitException {
        throw const MailFailure(MailFailureKind.attachmentLimitExceeded);
      }
      total += bytes.length;
      if (bytes.length > MailAttachmentLimits.maxFileBytes ||
          total > MailAttachmentLimits.maxTotalBytes) {
        throw const MailFailure(MailFailureKind.attachmentLimitExceeded);
      }
      result.add(
        OutgoingAttachment(
          filename: attachment.file.filename,
          mediaType: attachment.file.mediaType,
          bytes: bytes,
        ),
      );
    }
    return result;
  }

  Future<void> _send() async {
    final AppLocalizations l10n = context.l10n;
    // Already preparing or sending.
    if (_preparing || ref.read(mailComposeControllerProvider)) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      // In a scrolled compose form the invalid field is often off screen, so
      // pressing "send" looked like it did nothing whatsoever.
      _focusFirstInvalidField();
      return;
    }
    // Coming back from the file picker hands focus back to the last text
    // field, which re-opens the keyboard; it would otherwise stay up through
    // the send and even outlive the closing screen.
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() => _preparing = true);
    try {
      await _submit(l10n);
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  /// Reads the attachments, formats the quote and sends the message.
  Future<void> _submit(AppLocalizations l10n) async {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final MailComposeController controller = ref.read(
      mailComposeControllerProvider.notifier,
    );

    final List<OutgoingAttachment> attachments;
    try {
      attachments = await _readAttachments();
    } on MailFailure catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(mailFailureMessage(l10n, error))),
      );
      return;
    } catch (_) {
      // Never let the raw I/O error (which could carry a local path) reach
      // the UI. The draft — recipients, subject, body, attachment list —
      // stays exactly as it was; there is no automatic retry.
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            mailFailureMessage(
              l10n,
              const MailFailure(MailFailureKind.attachmentUnreadable),
            ),
          ),
        ),
      );
      return;
    }

    final ReplyQuote? quote = _quote;
    final String reply = _bodyController.text;
    // Everything the screen holds is read before the quote is formatted:
    // a large original is prepared in the background.
    final List<String> to = _parseRecipients(_toController.text);
    final List<String> cc = _parseRecipients(_ccController.text);
    final String subject = _subjectController.text;
    final ReplyQuoteParts? quoted = await quote?.formatted(reply);
    final OutgoingMessage message = OutgoingMessage(
      to: to,
      cc: cc,
      subject: subject,
      text: quote?.plainText(reply) ?? reply,
      html: quoted?.html,
      inlineImages: quoted?.inlineImages ?? const <OutgoingInlineImage>[],
      attachments: attachments,
    );

    try {
      final bool sent = await controller.send(message);
      if (!sent) return; // a concurrent send was already running
      messenger.showSnackBar(SnackBar(content: Text(l10n.mailComposeSent)));
      // Only pop if this screen is still the one on top. Popping after the
      // user has already navigated away would close whatever they opened
      // next — a route this screen never owned.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        if (navigator.canPop()) navigator.pop();
      }

      // Store the Sent copy in the background. The message has already left, so
      // a failure here is only a gentle hint — it never blocks or re-sends.
      unawaited(
        controller.appendSentCopy(message).then((SentCopyResult result) {
          if (result != SentCopyResult.appended) {
            messenger.showSnackBar(
              SnackBar(content: Text(l10n.mailComposeSentNoCopy)),
            );
          }
        }),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(mailFailureMessage(l10n, error))),
      );
    }
  }

  /// True while the draft holds anything the user would not want to lose.
  bool get _hasContent =>
      _toController.text.trim().isNotEmpty ||
      _ccController.text.trim().isNotEmpty ||
      _subjectController.text.trim().isNotEmpty ||
      _bodyController.text.trim().isNotEmpty ||
      _attachments.isNotEmpty;

  void _focusFirstInvalidField() {
    if (_validateTo(_toController.text) != null) {
      _toFocus.requestFocus();
      return;
    }
    if (_validateCc(_ccController.text) != null) _ccFocus.requestFocus();
  }

  /// Handles a back gesture or the system back button.
  ///
  /// There is deliberately no drafts folder, so leaving really does throw the
  /// message away — which is exactly why it should not happen by accident.
  Future<void> _onPopInvoked(bool didPop, Object? _) async {
    if (didPop) return;
    final AppLocalizations l10n = context.l10n;
    final NavigatorState navigator = Navigator.of(context);

    if (_preparing || ref.read(mailComposeControllerProvider)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.mailComposeSendingBlocksBack)),
      );
      return;
    }

    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l10n.mailComposeDiscardTitle),
        content: Text(l10n.mailComposeDiscardBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.mailComposeKeepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.mailComposeDiscardConfirm),
          ),
        ],
      ),
    );
    if ((discard ?? false) && navigator.canPop()) navigator.pop();
  }

  String? _validateTo(String? value) {
    final List<String> recipients = _parseRecipients(value ?? '');
    if (recipients.isEmpty ||
        recipients.any((String r) => !isValidEmailAddress(r))) {
      return context.l10n.mailComposeInvalidRecipient;
    }
    return null;
  }

  String? _validateCc(String? value) {
    final List<String> recipients = _parseRecipients(value ?? '');
    if (recipients.any((String r) => !isValidEmailAddress(r))) {
      return context.l10n.mailComposeInvalidRecipient;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final bool sending = ref.watch(mailComposeControllerProvider) || _preparing;
    final String? email = ref
        .watch(mailAccountControllerProvider)
        .value
        ?.emailAddress;

    return PopScope(
      // Blocked whenever there is something to lose or a send is in flight;
      // `_onPopInvoked` then decides whether to actually leave.
      canPop: !sending && !_hasContent,
      onPopInvokedWithResult: _onPopInvoked,
      child: ScreenScaffold(
        title: _title(l10n),
        compactTitle: true,
        singleLineTitle: true,
        actions: <Widget>[
          IconButton(
            onPressed: sending ? null : _pickAttachments,
            tooltip: l10n.mailComposeAttach,
            icon: const Icon(AppIcons.attach_file),
          ),
          // The one thing this screen is for, so it carries the accent.
          IconButton.filled(
            onPressed: sending ? null : _send,
            tooltip: l10n.mailComposeSend,
            icon: sending
                ? const SizedBox(
                    height: AppSizes.icon,
                    width: AppSizes.icon,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(AppIcons.send_outlined),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
        body: SafeArea(
          top: false,
          child: Form(
            key: _formKey,
            // Set like a mail client, not like a form: the header fields are
            // lines with their name in front, the text is the page itself.
            child: ListView(
              padding: EdgeInsets.zero,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              children: <Widget>[
                if (email != null)
                  _HeaderLine(
                    label: l10n.mailComposeFromLabel,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.md,
                      ),
                      child: Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: context.colors.textSecondary),
                      ),
                    ),
                  ),
                _HeaderLine(
                  label: l10n.mailComposeTo,
                  child: RecipientAutocompleteField(
                    controller: _toController,
                    focusNode: _toFocus,
                    enabled: !sending,
                    label: l10n.mailComposeTo,
                    validator: _validateTo,
                    decoration: _lineDecoration(
                      context,
                      hint: l10n.mailComposeRecipientsHint,
                    ),
                  ),
                ),
                _HeaderLine(
                  label: l10n.mailComposeCc,
                  child: RecipientAutocompleteField(
                    controller: _ccController,
                    focusNode: _ccFocus,
                    enabled: !sending,
                    label: l10n.mailComposeCc,
                    validator: _validateCc,
                    decoration: _lineDecoration(context),
                  ),
                ),
                _HeaderLine(
                  child: TextFormField(
                    controller: _subjectController,
                    enabled: !sending,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.sentences,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                    decoration: _lineDecoration(
                      context,
                      hint: l10n.mailComposeSubject,
                    ),
                  ),
                ),
                if (_attachments.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      context.metrics.screenPadding - AppSpacing.sm,
                      AppSpacing.sm,
                      context.metrics.screenPadding - AppSpacing.sm,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (
                          int index = 0;
                          index < _attachments.length;
                          index++
                        )
                          _AttachmentTile(
                            attachment: _attachments[index],
                            enabled: !sending,
                            onRemove: () => _removeAttachment(index),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                          child: Text(
                            l10n.mailComposeAttachmentTotal(
                              humanFileSize(
                                _attachmentTotalBytes,
                                locale: Localizations.localeOf(context)
                                    .languageCode,
                              ),
                              humanFileSize(
                                MailAttachmentLimits.maxTotalBytes,
                                locale: Localizations.localeOf(context)
                                    .languageCode,
                              ),
                            ),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: context.colors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.metrics.screenPadding,
                    AppSpacing.sm,
                    context.metrics.screenPadding,
                    _quote == null ? AppSpacing.xxl : AppSpacing.lg,
                  ),
                  child: TextFormField(
                    controller: _bodyController,
                    enabled: !sending,
                    // A reply leaves room for the answer and still shows the
                    // start of the message it answers without scrolling.
                    minLines: _quote == null ? 12 : 6,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: _lineDecoration(
                      context,
                      hint: l10n.mailComposeBodyHint,
                    ).copyWith(contentPadding: EdgeInsets.zero),
                  ),
                ),
                if (_quote case final ReplyQuote quote) _QuotedOriginal(quote),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The message a reply answers, below the text field: the attribution line,
/// then the original set off by a rule and drawn as in the message view —
/// formatting and pictures included. It is not editable; on sending it is
/// quoted below the answer ([ReplyQuote]).
class _QuotedOriginal extends StatelessWidget {
  const _QuotedOriginal(this.quote);

  final ReplyQuote quote;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final MailMessageDetail original = quote.original;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.metrics.screenPadding,
        0,
        context.metrics.screenPadding,
        AppSpacing.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            quote.attribution,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          DecoratedBox(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: colors.rule, width: AppSizes.rule),
              ),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
              child: original.html != null
                  ? MailHtmlBody(detail: original)
                  : MailPlainTextBody(text: original.body),
            ),
          ),
        ],
      ),
    );
  }
}

/// A field drawn as a bare line of text: no box, no fill. The line under
/// it is the [_HeaderLine]'s.
InputDecoration _lineDecoration(BuildContext context, {String? hint}) =>
    InputDecoration(
      hintText: hint,
      hintMaxLines: 1,
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
    );

/// One header line of the message — "Von", "An", "Cc", the subject — with
/// its name in a fixed column and a hairline underneath, like a desktop
/// mail client.
class _HeaderLine extends StatelessWidget {
  const _HeaderLine({required this.child, this.label});

  /// Width of the name column: room for "From"/"Von" and "Cc" alike.
  static const double _labelWidth = 48;

  final String? label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final String? name = label;
    return Container(
      constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
      margin: EdgeInsetsDirectional.only(start: context.metrics.screenPadding),
      padding: EdgeInsetsDirectional.only(end: context.metrics.screenPadding),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.outline, width: AppSizes.hairline),
        ),
      ),
      // On the text's baseline, so the name and what is typed beside it
      // read as one line at every text size.
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: <Widget>[
          if (name != null)
            SizedBox(
              width: _labelWidth,
              child: ExcludeSemantics(
                child: Text(
                  name,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: colors.textSecondary),
                ),
              ),
            ),
          Expanded(
            child: name == null ? child : Semantics(label: name, child: child),
          ),
        ],
      ),
    );
  }
}

/// One picked-but-not-yet-sent attachment: type badge, filename, size and
/// a remove action — the same compact row the reader shows.
class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.attachment,
    required this.enabled,
    required this.onRemove,
  });

  final _DraftAttachment attachment;
  final bool enabled;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final int? size = attachment.sizeBytes;
    final String sizeLabel = size == null
        ? ''
        : humanFileSize(
            size,
            locale: Localizations.localeOf(context).languageCode,
          );
    return Semantics(
      label: l10n.mailComposeAttachmentSemantics(
        attachment.file.filename,
        sizeLabel,
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
            side: BorderSide(color: colors.outline, width: AppSizes.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            dense: true,
            leading: ExcludeSemantics(
              child: SizedBox.square(
                dimension: AppSizes.listAvatar,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.badge),
                  ),
                  child: Icon(
                    AppIcons.insert_drive_file_outlined,
                    size: AppSizes.iconSmall,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            title: Text(
              attachment.file.filename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: sizeLabel.isEmpty ? null : Text(sizeLabel),
            trailing: IconButton(
              onPressed: enabled ? onRemove : null,
              tooltip: l10n.mailComposeAttachmentRemove,
              icon: const Icon(AppIcons.close),
            ),
          ),
        ),
      ),
    );
  }
}
