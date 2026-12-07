// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

part of 'talk_chat_screen.dart';

/// Switches between sending a photo with or without where it was taken.
/// The label always says what will happen, so the state is not told by
/// colour alone.
class _LocationToggle extends StatelessWidget {
  const _LocationToggle({required this.on, required this.onToggle});

  final bool on;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Semantics(
      toggled: on,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          minimumSize: const Size(0, AppSizes.minTouchTarget),
          visualDensity: VisualDensity.compact,
          alignment: AlignmentDirectional.centerStart,
        ),
        onPressed: onToggle,
        icon: Icon(
          on ? AppIcons.place_outlined : AppIcons.location_off_outlined,
          size: AppSizes.iconSmall,
        ),
        label: Text(
          on
              ? l10n.communityPhotoWithLocation
              : l10n.communityPhotoWithoutLocation,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// What the recording bar shows and does.
class _VoiceDraft {
  const _VoiceDraft({
    required this.recording,
    required this.duration,
    required this.onDiscard,
    required this.onSend,
  });

  /// The microphone is still on; otherwise the recording waits to be sent.
  final bool recording;
  final Duration duration;
  final VoidCallback? onDiscard;
  final VoidCallback? onSend;
}

/// `m:ss`, the way a recording's length is shown.
String _clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Takes the text field's place while a voice message is recorded: discard
/// on the left, the running time, send on the right.
class _RecordingBar extends StatelessWidget {
  const _RecordingBar({required this.draft, required this.sending});

  final _VoiceDraft draft;
  final bool sending;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final String time = _clock(draft.duration);
    return Row(
      children: <Widget>[
        IconButton(
          tooltip: l10n.communityDiscardRecording,
          icon: const Icon(AppIcons.delete_outline),
          onPressed: draft.onDiscard,
        ),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Row(
              children: <Widget>[
                Icon(
                  draft.recording
                      ? AppIcons.mic_outlined
                      : AppIcons.play_outlined,
                  size: AppSizes.iconSmall,
                  color: draft.recording ? colors.error : colors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    draft.recording
                        ? l10n.communityRecording(time)
                        : l10n.communityRecorded(time),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: l10n.communitySendVoice,
          icon: sending
              ? const SizedBox.square(
                  dimension: AppSizes.iconSmall,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(AppIcons.send_message),
          onPressed: draft.onSend,
        ),
      ],
    );
  }
}

/// What the composer is about to do with an earlier message.
class _ComposerContext {
  const _ComposerContext({
    required this.icon,
    required this.title,
    required this.text,
    required this.cancelLabel,
  });

  final IconData icon;
  final String title;
  final String text;
  final String cancelLabel;
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.sending,
    required this.canAttach,
    required this.attachments,
    required this.onRemoveAttachment,
    required this.onToggleLocation,
    required this.context_,
    required this.onCancelContext,
    required this.onChanged,
    required this.onSend,
    required this.onSendSilently,
    required this.onAttach,
    required this.onTakePhoto,
    required this.editing,
    required this.onRecord,
    required this.voice,
    required this.showPlus,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final bool sending;
  final bool canAttach;
  final List<TalkAttachment> attachments;
  final ValueChanged<TalkAttachment> onRemoveAttachment;
  final ValueChanged<TalkAttachment> onToggleLocation;

  /// The message replied to or edited, shown above the field.
  final _ComposerContext? context_;
  final VoidCallback onCancelContext;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;

  /// Sends without notifications; `null` where Talk cannot.
  final VoidCallback? onSendSilently;
  final VoidCallback onAttach;
  final VoidCallback onTakePhoto;
  final VoidCallback onRecord;

  /// The plus opens attachments and polls; shown when either is possible.
  final bool showPlus;

  /// A voice message being recorded or waiting to be sent; it replaces the
  /// text field until it is sent or discarded.
  final _VoiceDraft? voice;

  /// While a message is edited only text can be sent.
  final bool editing;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    // One line of text and its padding make exactly the buttons' height,
    // so their centres meet: a minimum height alone is not kept by the
    // field on every platform, and the bottom-aligned buttons then sat low.
    final TextStyle fieldText = Theme.of(context).textTheme.bodyLarge!;
    final double line =
        MediaQuery.textScalerOf(context).scale(fieldText.fontSize!) *
        (fieldText.height ?? 1);
    final double fieldPadding = math.max(
      AppSpacing.xs,
      (AppSizes.minTouchTarget - line) / 2,
    );
    // Neutral, not the accent: the field is paper set into the frosted bar,
    // and only its outline darkens while it has the focus.
    OutlineInputBorder outline(Color color) => OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(AppRadius.sheet)),
      borderSide: BorderSide(color: color, width: AppSizes.hairline),
    );
    // Transparent, so the frosted bar it sits in shows; it still takes taps.
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (context_ case final _ComposerContext c)
                _ContextCard(context_: c, onCancel: onCancelContext),
              if (attachments.isNotEmpty)
                _AttachmentStrip(
                  attachments: attachments,
                  onRemove: sending ? null : onRemoveAttachment,
                  onToggleLocation: sending ? null : onToggleLocation,
                ),
              if (voice case final _VoiceDraft draft)
                _RecordingBar(draft: draft, sending: sending)
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    if (showPlus)
                      IconButton(
                        tooltip: l10n.communityAttach,
                        icon: const Icon(AppIcons.add),
                        onPressed: sending ? null : onAttach,
                      )
                    else
                      const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      // As tall as the buttons beside it while it holds
                      // one line, so they line up on its centre; taller
                      // text grows it upwards and they stay at the bottom.
                      child: TextField(
                        controller: controller,
                        focusNode: focus,
                        minLines: 1,
                        maxLines: 6,
                        textCapitalization: TextCapitalization.sentences,
                        textAlignVertical: TextAlignVertical.center,
                        style: fieldText,
                        decoration: InputDecoration(
                          hintText: l10n.communityMessageHint,
                          filled: true,
                          fillColor: colors.background,
                          isDense: true,
                          constraints: const BoxConstraints(
                            minHeight: AppSizes.minTouchTarget,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
                            vertical: fieldPadding,
                          ),
                          border: outline(colors.outline),
                          enabledBorder: outline(colors.outline),
                          focusedBorder: outline(colors.textSecondary),
                        ),
                        onChanged: onChanged,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    // Empty: quick capture instead of a send arrow that has
                    // nothing to send. The first character brings the arrow.
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder:
                          (BuildContext context, TextEditingValue value, _) {
                            final bool empty =
                                value.text.trim().isEmpty &&
                                attachments.isEmpty;
                            if (empty && !editing && !sending && canAttach) {
                              return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  IconButton(
                                    tooltip: l10n.communityTakePhoto,
                                    icon: const Icon(
                                      AppIcons.photo_camera_outlined,
                                    ),
                                    onPressed: onTakePhoto,
                                  ),
                                  IconButton(
                                    tooltip: l10n.communityRecordVoice,
                                    icon: const Icon(AppIcons.mic_outlined),
                                    onPressed: onRecord,
                                  ),
                                ],
                              );
                            }
                            return _SendButton(
                              sending: sending,
                              onSend: sending ? null : onSend,
                              onSendSilently: sending || editing
                                  ? null
                                  : onSendSilently,
                            );
                          },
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

/// The send button, a filled circle. Where Talk can send silently a long
/// press offers it; screen readers hear that as the long-press action.
class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.sending,
    required this.onSend,
    required this.onSendSilently,
  });

  /// The drawn circle inside the 48 dp target.
  static const double _disc = AppSizes.minTouchTarget - AppSpacing.sm;

  final bool sending;
  final VoidCallback? onSend;
  final VoidCallback? onSendSilently;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final bool enabled = onSend != null;
    return Tooltip(
      message: l10n.communitySend,
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        enabled: enabled,
        onLongPressHint: onSendSilently == null ? null : l10n.chatSendSilently,
        // A full-sized target around a slightly smaller disc, so the disc
        // sits inside the field's height instead of filling it edge to
        // edge, and its centre is the field's centre while it holds a line.
        // The whole target takes the tap; only the disc is drawn.
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onSend,
            onLongPress: onSendSilently == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onSendSilently!();
                  },
            child: SizedBox.square(
              dimension: AppSizes.minTouchTarget,
              child: Center(
                child: Ink(
                  width: _disc,
                  height: _disc,
                  decoration: ShapeDecoration(
                    color: enabled ? colors.primary : colors.surfaceVariant,
                    shape: const CircleBorder(),
                  ),
                  child: Center(
                    child: sending
                        ? SizedBox.square(
                            dimension: AppSizes.iconSmall,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.onPrimary,
                            ),
                          )
                        : Icon(
                            // Level, so its weight is on the disc's centre.
                            AppIcons.send_message,
                            size: AppSizes.iconSmall + AppSpacing.xxs,
                            color: enabled
                                ? colors.onPrimary
                                : colors.textSecondary,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The message being replied to or edited, above the field.
class _ContextCard extends StatelessWidget {
  const _ContextCard({required this.context_, required this.onCancel});

  final _ComposerContext context_;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.xxs,
        0,
        AppSpacing.xs,
      ),
      child: Material(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.badge),
        clipBehavior: Clip.antiAlias,
        child: Container(
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: colors.primary, width: AppSizes.beam),
            ),
          ),
          padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
          child: Row(
            children: <Widget>[
              Icon(
                context_.icon,
                size: AppSizes.iconSmall,
                color: colors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      context_.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (context_.text.isNotEmpty)
                      Text(
                        context_.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context_.cancelLabel,
                icon: const Icon(AppIcons.close, size: AppSizes.iconSmall),
                onPressed: onCancel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The attachments waiting in the composer, each with a remove button.
class _AttachmentStrip extends StatelessWidget {
  const _AttachmentStrip({
    required this.attachments,
    required this.onRemove,
    required this.onToggleLocation,
  });

  final List<TalkAttachment> attachments;
  final ValueChanged<TalkAttachment>? onRemove;
  final ValueChanged<TalkAttachment>? onToggleLocation;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: Row(
          children: <Widget>[
            for (final TalkAttachment a in attachments)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: _AttachmentChip(
                  attachment: a,
                  onRemove: onRemove == null ? null : () => onRemove!(a),
                  onToggleLocation: onToggleLocation == null
                      ? null
                      : () => onToggleLocation!(a),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _AttachmentChip extends StatelessWidget {
  const _AttachmentChip({
    required this.attachment,
    required this.onRemove,
    required this.onToggleLocation,
  });

  /// Widest a chip grows before its name is shortened.
  static const double _maxNameWidth = 160;

  final TalkAttachment attachment;
  final VoidCallback? onRemove;
  final VoidCallback? onToggleLocation;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final AppLocalizations l10n = context.l10n;
    final String? preview = attachment.previewPath;
    final TalkUploadFile file = attachment.file;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.outline, width: AppSizes.hairline),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: AppSpacing.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _chipRow(context, colors, text, l10n, preview, file),
            if (attachment.hasLocation)
              _LocationToggle(
                on: attachment.sendLocation,
                onToggle: onToggleLocation,
              ),
          ],
        ),
      ),
    );
  }

  Widget _chipRow(
    BuildContext context,
    AppColors colors,
    TextTheme text,
    AppLocalizations l10n,
    String? preview,
    TalkUploadFile file,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.badge),
        child: SizedBox.square(
          dimension: AppSizes.listAvatar,
          child: preview != null
              ? Image.file(
                  File(preview),
                  fit: BoxFit.cover,
                  cacheWidth: 120,
                  errorBuilder: (_, _, _) => _fallbackIcon(colors),
                )
              : _fallbackIcon(colors),
        ),
      ),
      const SizedBox(width: AppSpacing.sm),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxNameWidth),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              file.filename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium,
            ),
            Text(
              humanFileSize(
                file.length,
                locale: Localizations.localeOf(context).toLanguageTag(),
              ),
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: l10n.communityAttachmentRemove(file.filename),
        icon: const Icon(AppIcons.close, size: AppSizes.iconSmall),
        onPressed: onRemove,
      ),
    ],
  );

  Widget _fallbackIcon(AppColors colors) => ColoredBox(
    color: colors.outline,
    child: Icon(
      attachment.isImage
          ? AppIcons.image_outlined
          : AppIcons.insert_drive_file_outlined,
      color: colors.textSecondary,
      size: AppSizes.iconSmall,
    ),
  );
}
