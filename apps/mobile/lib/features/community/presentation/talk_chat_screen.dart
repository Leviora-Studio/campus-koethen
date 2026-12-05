// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/documents/app_document.dart';
import '../../../core/documents/document_viewer_screen.dart';
import '../../../core/links/safe_link_launcher.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../l10n/l10n.dart';
import '../../nextcloud/application/nextcloud_providers.dart';
import '../../nextcloud/domain/nextcloud_gateway.dart';
import '../application/community_controllers.dart';
import '../application/talk_chat_controller.dart';
import '../domain/community_flags.dart';
import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_message.dart';
import '../domain/talk_room.dart';
import 'community_messages.dart';
import 'community_widgets.dart';

const List<String> _quickReactions = <String>['👍', '❤️', '😂', '😮', '🙏'];

/// § 7.3: one chat. Calls and video are handed to the Talk app or browser.
class TalkChatScreen extends ConsumerStatefulWidget {
  const TalkChatScreen({required this.token, super.key});

  final String token;

  @override
  ConsumerState<TalkChatScreen> createState() => _TalkChatScreenState();
}

class _TalkChatScreenState extends ConsumerState<TalkChatScreen> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  TalkMessage? _replyTo;
  TalkMessage? _editing;
  bool _sending = false;
  List<TalkUserSuggestion> _suggestions = const <TalkUserSuggestion>[];
  Timer? _mentionDebounce;

  @override
  void dispose() {
    _mentionDebounce?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  TalkChatController get _chat =>
      ref.read(talkChatControllerProvider(widget.token).notifier);

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) _snack(communityFailureMessage(context.l10n, error));
    }
  }

  Future<void> _submit() async {
    final String text = _input.text;
    if (text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final TalkMessage? editing = _editing;
      if (editing != null) {
        await _chat.edit(editing.id, text);
      } else {
        await _chat.send(text, replyTo: _replyTo?.id);
      }
      _input.clear();
      setState(() {
        _replyTo = null;
        _editing = null;
        _suggestions = const <TalkUserSuggestion>[];
      });
    } catch (error) {
      if (mounted) _snack(communityFailureMessage(context.l10n, error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Looks up people when the word at the cursor starts with `@`.
  void _onTextChanged(String value) {
    _mentionDebounce?.cancel();
    final String? query = _mentionQuery();
    if (query == null) {
      if (_suggestions.isNotEmpty) {
        setState(() => _suggestions = const <TalkUserSuggestion>[]);
      }
      return;
    }
    _mentionDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final List<TalkUserSuggestion> found = await _chat.mentionSuggestions(
          query,
        );
        if (mounted) setState(() => _suggestions = found.take(5).toList());
      } catch (_) {
        if (mounted) {
          setState(() => _suggestions = const <TalkUserSuggestion>[]);
        }
      }
    });
  }

  String? _mentionQuery() {
    final int cursor = _input.selection.baseOffset;
    if (cursor < 0) return null;
    final String before = _input.text.substring(0, cursor);
    final int at = before.lastIndexOf('@');
    if (at < 0) return null;
    if (at > 0 && !RegExp(r'\s').hasMatch(before[at - 1])) return null;
    final String query = before.substring(at + 1);
    if (query.contains(RegExp(r'\s')) || query.length > 64) return null;
    return query;
  }

  void _insertMention(TalkUserSuggestion user) {
    final int cursor = _input.selection.baseOffset;
    final String before = _input.text.substring(0, cursor);
    final int at = before.lastIndexOf('@');
    final String mention = '@"${user.id}" ';
    final String next =
        _input.text.substring(0, at) + mention + _input.text.substring(cursor);
    _input.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + mention.length),
    );
    setState(() => _suggestions = const <TalkUserSuggestion>[]);
  }

  Future<void> _attach() async {
    final AppLocalizations l10n = context.l10n;
    final NextcloudUploadFile? picked;
    try {
      picked = await ref.read(nextcloudUploadPickerProvider).pickFile();
    } catch (_) {
      return;
    }
    if (picked == null) return;
    final NextcloudUploadFile file = picked;
    _snack(l10n.communityFileShared(file.filename));
    await _guard(
      () => _chat.shareFile(
        TalkUploadFile(
          filename: file.filename,
          mediaType: file.mediaType,
          length: file.length,
          openRead: file.openRead,
        ),
      ),
    );
  }

  Future<void> _open(TalkSharedFile file) async {
    await _guard(() async {
      final AppDocument document = await _chat.download(file);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => DocumentViewerScreen(document: document),
        ),
      );
    });
  }

  Future<void> _openCall() async {
    final LinkLaunchResult result = await ref
        .read(linkLauncherProvider)
        .open(joinUrlForToken(widget.token));
    if (result != LinkLaunchResult.opened && mounted) {
      _snack(context.l10n.communityErrorBrowser);
    }
  }

  Future<void> _actions(
    TalkMessage m,
    TalkCapabilities caps,
    bool canPost,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheet) {
      final AppLocalizations l10n = context.l10n;
      final bool comment = m.kind == TalkMessageKind.comment;
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (comment && caps.canReact)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Wrap(
                    spacing: AppSpacing.xs,
                    children: <Widget>[
                      for (final String r in _quickReactions)
                        IconButton(
                          tooltip: l10n.communityReact,
                          onPressed: () {
                            Navigator.of(sheet).pop();
                            _guard(
                              () => _chat.react(
                                m.id,
                                r,
                                add: !m.ownReactions.contains(r),
                              ),
                            );
                          },
                          icon: Text(r, style: const TextStyle(fontSize: 22)),
                        ),
                    ],
                  ),
                ),
              if (comment && canPost && m.isReplyable && caps.canReply)
                ListTile(
                  leading: const Icon(AppIcons.reply),
                  title: Text(l10n.communityReply),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    setState(() {
                      _replyTo = m;
                      _editing = null;
                    });
                    _focus.requestFocus();
                  },
                ),
              if (comment && m.text.isNotEmpty)
                ListTile(
                  leading: const Icon(AppIcons.description_outlined),
                  title: Text(
                    MaterialLocalizations.of(context).copyButtonLabel,
                  ),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    Clipboard.setData(ClipboardData(text: m.text));
                  },
                ),
              if (comment && m.isOwn && caps.canEditMessages && m.file == null)
                ListTile(
                  leading: const Icon(AppIcons.edit_outlined),
                  title: Text(l10n.communityEdit),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    setState(() {
                      _editing = m;
                      _replyTo = null;
                      _input.text = m.text;
                    });
                    _focus.requestFocus();
                  },
                ),
              if (comment && m.isOwn && caps.canDeleteMessages)
                ListTile(
                  leading: const Icon(AppIcons.delete_outline),
                  title: Text(l10n.communityDelete),
                  onTap: () async {
                    Navigator.of(sheet).pop();
                    final bool? ok = await showDialog<bool>(
                      context: context,
                      builder: (BuildContext d) => AlertDialog(
                        title: Text(l10n.communityDeleteTitle),
                        content: Text(l10n.communityDeleteBody),
                        actions: <Widget>[
                          TextButton(
                            onPressed: () => Navigator.of(d).pop(false),
                            child: Text(l10n.communityCancel),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(d).pop(true),
                            child: Text(l10n.communityDelete),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) await _guard(() => _chat.delete(m.id));
                  },
                ),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<TalkChatState> chat = ref.watch(
      talkChatControllerProvider(widget.token),
    );
    final TalkRoom? room = ref
        .watch(talkRoomsControllerProvider)
        .value
        ?.rooms
        .where((TalkRoom r) => r.token == widget.token)
        .firstOrNull;
    final TalkCapabilities caps =
        ref.watch(talkCapabilitiesProvider).value ?? TalkCapabilities.none;
    final bool canPost = room == null || (room.canPost && !room.readOnly);
    return ScreenScaffold(
      title: room?.displayName ?? l10n.communityTitle,
      compactTitle: true,
      actions: <Widget>[
        IconButton(
          tooltip: l10n.communityCall,
          icon: const Icon(AppIcons.phone_outlined),
          onPressed: _openCall,
        ),
        if (room != null && room.type.isGroupLike)
          IconButton(
            tooltip: l10n.communityReport,
            icon: const Icon(AppIcons.report_outlined),
            onPressed: () => showCommunityReportDialog(context, room),
          ),
      ],
      body: chat.when(
        skipLoadingOnRefresh: true,
        loading: () => const LoadingView(),
        error: (Object error, StackTrace _) => EmptyView(
          icon: AppIcons.error_outline,
          message: communityFailureMessage(l10n, error),
          action: FilledButton.icon(
            onPressed: () =>
                ref.invalidate(talkChatControllerProvider(widget.token)),
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.actionRetry),
          ),
        ),
        data: (TalkChatState state) => Column(
          children: <Widget>[
            if (state.fromCache)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: StatusBanner(
                  title: l10n.communityChatOffline,
                  tone: StatusTone.warning,
                  icon: AppIcons.cloud_off_outlined,
                  action: TextButton(
                    onPressed: () => ref.invalidate(
                      talkChatControllerProvider(widget.token),
                    ),
                    child: Text(l10n.actionRetry),
                  ),
                ),
              ),
            Expanded(
              child: state.messages.isEmpty
                  ? Center(child: Text(l10n.communityChatEmpty))
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      itemCount:
                          state.messages.length + (state.canLoadOlder ? 1 : 0),
                      itemBuilder: (BuildContext context, int index) {
                        if (index == state.messages.length) {
                          return Center(
                            child: TextButton(
                              onPressed: () => _guard(_chat.loadOlder),
                              child: Text(l10n.communityLoadOlder),
                            ),
                          );
                        }
                        final TalkMessage m =
                            state.messages[state.messages.length - 1 - index];
                        return _MessageTile(
                          message: m,
                          onLongPress: () => _actions(m, caps, canPost),
                          onOpenFile: _open,
                          onToggleReaction: (String r) => _guard(
                            () => _chat.react(
                              m.id,
                              r,
                              add: !m.ownReactions.contains(r),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (_suggestions.isNotEmpty)
              Semantics(
                container: true,
                label: l10n.communityMentionSuggestions,
                child: Material(
                  elevation: 2,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (final TalkUserSuggestion s in _suggestions)
                        ListTile(
                          dense: true,
                          minTileHeight: AppSizes.minTouchTarget,
                          leading: const Icon(AppIcons.alternate_email),
                          title: Text(s.label),
                          onTap: () => _insertMention(s),
                        ),
                    ],
                  ),
                ),
              ),
            if (canPost)
              _Composer(
                controller: _input,
                focus: _focus,
                sending: _sending,
                canAttach: caps.canShareFiles && _editing == null,
                contextLine: _editing != null
                    ? l10n.communityEditing
                    : _replyTo != null
                    ? l10n.communityReplyingTo(_replyTo!.authorName)
                    : null,
                cancelLabel: _editing != null
                    ? l10n.communityCancelEdit
                    : l10n.communityCancelReply,
                onCancelContext: () => setState(() {
                  if (_editing != null) _input.clear();
                  _editing = null;
                  _replyTo = null;
                }),
                onChanged: _onTextChanged,
                onSend: _submit,
                onAttach: _attach,
              )
            else
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: <Widget>[
                    const Icon(AppIcons.lock_outline),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: Text(l10n.communityReadOnly)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    required this.message,
    required this.onLongPress,
    required this.onOpenFile,
    required this.onToggleReaction,
  });

  final TalkMessage message;
  final VoidCallback onLongPress;
  final ValueChanged<TalkSharedFile> onOpenFile;
  final ValueChanged<String> onToggleReaction;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final String locale = Localizations.localeOf(context).toLanguageTag();
    final String time = DateFormat.Hm(
      locale,
    ).format(message.timestamp.toLocal());
    final String day = DateFormat.yMd(
      locale,
    ).format(message.timestamp.toLocal());

    if (message.kind == TalkMessageKind.system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Text(
          '${message.text} · $time',
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: colors.textSecondary),
        ),
      );
    }
    final bool deleted = message.kind == TalkMessageKind.deleted;
    final String author = message.isOwn
        ? l10n.communityYou
        : message.authorName;
    final String body = deleted ? l10n.communityMessageDeleted : message.text;
    return Align(
      alignment: message.isOwn ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Material(
            color: message.isOwn
                ? colors.primaryContainer
                : colors.surfaceVariant,
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.card),
              onLongPress: deleted ? null : onLongPress,
              onTap: deleted ? null : onLongPress,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Semantics(
                      label: l10n.communityMessageSemantics(
                        author,
                        '$day $time',
                        body,
                      ),
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            message.isOwn
                                ? '$author · $time'
                                : '$author · $time',
                            style: text.labelMedium?.copyWith(
                              color: message.isOwn
                                  ? colors.onPrimaryContainer
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                          if (message.parent case final TalkParentMessage p)
                            Container(
                              margin: const EdgeInsets.only(top: AppSpacing.xs),
                              padding: const EdgeInsets.only(
                                left: AppSpacing.sm,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: colors.outline,
                                    width: AppSizes.rule,
                                  ),
                                ),
                              ),
                              child: Text(
                                p.deleted
                                    ? l10n.communityMessageDeleted
                                    : '${p.authorName}: ${p.text}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall,
                              ),
                            ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            body,
                            style: deleted
                                ? text.bodyMedium?.copyWith(
                                    fontStyle: FontStyle.italic,
                                  )
                                : text.bodyLarge,
                          ),
                          if (message.edited && !deleted)
                            Text(l10n.communityEdited, style: text.bodySmall),
                        ],
                      ),
                    ),
                    if (message.file case final TalkSharedFile file)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: OutlinedButton.icon(
                          onPressed: () => onOpenFile(file),
                          icon: const Icon(AppIcons.insert_drive_file_outlined),
                          label: Text(
                            file.name,
                            overflow: TextOverflow.ellipsis,
                            semanticsLabel: l10n.communityOpenFile(file.name),
                          ),
                        ),
                      ),
                    if (message.reactions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: <Widget>[
                            for (final MapEntry<String, int> r
                                in message.reactions.entries)
                              FilterChip(
                                selected: message.ownReactions.contains(r.key),
                                showCheckmark: true,
                                label: Text(
                                  '${r.key} ${r.value}',
                                  semanticsLabel:
                                      message.ownReactions.contains(r.key)
                                      ? l10n.communityReactionOwn(
                                          r.key,
                                          r.value,
                                        )
                                      : l10n.communityReaction(r.key, r.value),
                                ),
                                onSelected: (_) => onToggleReaction(r.key),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.sending,
    required this.canAttach,
    required this.contextLine,
    required this.cancelLabel,
    required this.onCancelContext,
    required this.onChanged,
    required this.onSend,
    required this.onAttach,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final bool sending;
  final bool canAttach;
  final String? contextLine;
  final String cancelLabel;
  final VoidCallback onCancelContext;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;
  final VoidCallback onAttach;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (contextLine != null)
              Row(
                children: <Widget>[
                  const Icon(AppIcons.reply, size: AppSizes.iconSmall),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: Text(contextLine!, maxLines: 1)),
                  IconButton(
                    tooltip: cancelLabel,
                    icon: const Icon(AppIcons.close),
                    onPressed: onCancelContext,
                  ),
                ],
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                if (canAttach)
                  IconButton(
                    tooltip: l10n.communityAttach,
                    icon: const Icon(AppIcons.attach_file),
                    onPressed: sending ? null : onAttach,
                  ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focus,
                    minLines: 1,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: l10n.communityMessageHint,
                    ),
                    onChanged: onChanged,
                  ),
                ),
                IconButton(
                  tooltip: l10n.communitySend,
                  icon: sending
                      ? const SizedBox.square(
                          dimension: AppSizes.iconSmall,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(AppIcons.send_outlined),
                  onPressed: sending ? null : onSend,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
