// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/documents/app_document.dart';
import '../../../core/documents/document_viewer_screen.dart';
import '../../../core/media/memory_audio_player.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../application/talk_chat_controller.dart';
import '../data/photo_location.dart';
import '../data/talk_attachment_picker.dart';
import '../data/voice_recorder.dart';
import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_message.dart';
import '../domain/talk_message_rules.dart';
import '../domain/talk_poll.dart';
import '../domain/talk_room.dart';
import 'community_messages.dart';
import 'community_widgets.dart';
import 'talk_chat_info_screen.dart';
import 'talk_poll_widgets.dart';

const List<String> _quickReactions = <String>['👍', '❤️', '😂', '😮', '🙏'];

/// § 7.3: one chat. The app offers no calls or video (§ 8).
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
  List<TalkAttachment> _attachments = const <TalkAttachment>[];
  List<TalkUserSuggestion> _suggestions = const <TalkUserSuggestion>[];
  Timer? _mentionDebounce;

  /// The microphone is on.
  bool _recording = false;
  Duration _recordedFor = Duration.zero;
  Timer? _recordTicker;

  /// A finished recording whose send failed; the send button tries again.
  VoiceRecording? _recorded;
  String? _recordedName;

  @override
  void dispose() {
    _mentionDebounce?.cancel();
    _recordTicker?.cancel();
    // Leaving the chat ends a recording; nothing is kept or sent.
    final VoiceRecording? recorded = _recorded;
    if (_recording) unawaited(_quietly(ref.read(voiceRecorderProvider).cancel));
    if (recorded != null) unawaited(_quietly(recorded.discard));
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

  /// Sends what the composer holds: the chosen attachments one by one, then
  /// the text. A failure keeps what is not yet sent for another try.
  Future<void> _submit() async {
    final String text = _input.text;
    final TalkMessage? editing = _editing;
    final bool withFiles = editing == null && _attachments.isNotEmpty;
    if (_sending || (text.trim().isEmpty && !withFiles)) return;
    setState(() => _sending = true);
    try {
      if (editing != null) {
        await _chat.edit(editing.id, text);
      } else {
        // Every location comes out before the first upload, so a photo
        // that cannot be cleaned stops the send before anything leaves.
        final List<TalkUploadFile> uploads = <TalkUploadFile>[
          for (final TalkAttachment a in _attachments) await _upload(a),
        ];
        for (final TalkUploadFile upload in uploads) {
          await _chat.shareFile(upload);
          if (!mounted) return;
          setState(() => _attachments = _attachments.sublist(1));
        }
        if (text.trim().isNotEmpty) {
          await _chat.send(text, replyTo: _replyTo?.id);
        }
      }
      _input.clear();
      if (!mounted) return;
      setState(() {
        _replyTo = null;
        _editing = null;
        _suggestions = const <TalkUserSuggestion>[];
      });
    } on _LocationNotRemoved catch (error) {
      if (mounted) _snack(context.l10n.communityLocationNotRemoved(error.name));
    } catch (error) {
      if (!mounted) return;
      if (editing != null &&
          error is TalkFailure &&
          error.kind == TalkFailureKind.messageTooOld) {
        // Talk's window closed while the user typed: the text stays in the
        // input, now as a new message, so nothing typed is lost.
        setState(() => _editing = null);
        _snack(context.l10n.communityEditExpired);
      } else {
        _snack(communityFailureMessage(context.l10n, error));
      }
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

  /// Everything the plus offers: photos, camera and files, which wait in
  /// the composer until the user taps send, and polls in groups.
  Future<void> _attach({required bool files, required bool poll}) async {
    final AppLocalizations l10n = context.l10n;
    final _AttachSource? source = await showModalBottomSheet<_AttachSource>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) {
        Widget option(IconData icon, String label, _AttachSource value) =>
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.of(sheet).pop(value),
            );
        return SafeArea(
          child: ListTileTheme.merge(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (files) ...<Widget>[
                  option(
                    AppIcons.image_outlined,
                    l10n.communityAttachMedia,
                    _AttachSource.media,
                  ),
                  option(
                    AppIcons.photo_camera_outlined,
                    l10n.communityAttachCamera,
                    _AttachSource.camera,
                  ),
                  option(
                    AppIcons.insert_drive_file_outlined,
                    l10n.communityAttachFiles,
                    _AttachSource.files,
                  ),
                ],
                if (poll)
                  option(
                    AppIcons.poll_outlined,
                    l10n.communityAttachPoll,
                    _AttachSource.poll,
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (source == null || !mounted) return;
    final TalkAttachmentPicker picker = ref.read(talkAttachmentPickerProvider);
    switch (source) {
      case _AttachSource.media:
        await _stage(picker.pickMedia);
      case _AttachSource.files:
        await _stage(picker.pickFiles);
      case _AttachSource.camera:
        await _takePhoto();
      case _AttachSource.poll:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (BuildContext _) =>
                TalkPollFormScreen(token: widget.token),
          ),
        );
    }
  }

  Future<void> _takePhoto() async {
    final TalkAttachmentPicker picker = ref.read(talkAttachmentPickerProvider);
    final TalkAttachment? photo;
    try {
      photo = await picker.takePhoto();
    } catch (_) {
      if (mounted) _snack(context.l10n.communityCameraUnavailable);
      return;
    }
    if (photo case final TalkAttachment taken) {
      await _stage(() async => <TalkAttachment>[taken]);
    }
  }

  /// Adds chosen attachments to the composer; nothing is sent yet.
  Future<void> _stage(Future<List<TalkAttachment>> Function() pick) async {
    final List<TalkAttachment> picked;
    try {
      picked = await pick();
    } catch (_) {
      return;
    }
    if (picked.isEmpty || !mounted) return;
    final int room = kMaxChatAttachments - _attachments.length;
    final PhotoLocationTool location = ref.read(photoLocationToolProvider);
    final List<TalkAttachment> checked = <TalkAttachment>[
      for (final TalkAttachment a in picked.take(room))
        await _withLocationInfo(location, a),
    ];
    if (!mounted) return;
    setState(
      () => _attachments = <TalkAttachment>[..._attachments, ...checked],
    );
    if (picked.length > room) {
      _snack(context.l10n.communityAttachmentLimit(kMaxChatAttachments));
    }
  }

  /// Notes whether a chosen photo records where it was taken. When that
  /// cannot be read, the photo is sent as it is, as before the toggle.
  static Future<TalkAttachment> _withLocationInfo(
    PhotoLocationTool location,
    TalkAttachment attachment,
  ) async {
    final String? path = attachment.localPath;
    if (!attachment.isImage || path == null) return attachment;
    try {
      return await location.hasLocation(path)
          ? attachment.copyWith(hasLocation: true)
          : attachment;
    } catch (_) {
      return attachment;
    }
  }

  void _toggleLocation(TalkAttachment attachment) => setState(
    () => _attachments = <TalkAttachment>[
      for (final TalkAttachment a in _attachments)
        identical(a, attachment)
            ? a.copyWith(sendLocation: !a.sendLocation)
            : a,
    ],
  );

  /// The upload for [attachment]: the file as chosen, or a copy without its
  /// location, held in memory only.
  Future<TalkUploadFile> _upload(TalkAttachment attachment) async {
    final String? path = attachment.localPath;
    if (!attachment.removesLocation || path == null) return attachment.file;
    final Uint8List bytes;
    try {
      bytes = await ref.read(photoLocationToolProvider).withoutLocation(path);
    } catch (_) {
      throw _LocationNotRemoved(attachment.file.filename);
    }
    return TalkUploadFile(
      filename: attachment.file.filename,
      mediaType: attachment.file.mediaType,
      length: bytes.length,
      openRead: () => Stream<Uint8List>.value(bytes),
    );
  }

  static Future<void> _quietly(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  /// Turns the microphone on. It stays on only while the recording bar is
  /// shown; leaving the chat discards the recording.
  Future<void> _startRecording() async {
    if (_recording || _recorded != null || _sending) return;
    final AppLocalizations l10n = context.l10n;
    final VoiceRecorder recorder = ref.read(voiceRecorderProvider);
    try {
      await recorder.start();
    } on VoiceRecorderDenied {
      _snack(l10n.communityMicrophoneDenied);
      return;
    } catch (_) {
      _snack(l10n.communityMicrophoneUnavailable);
      return;
    }
    if (!mounted) {
      unawaited(_quietly(recorder.cancel));
      return;
    }
    _focus.unfocus();
    setState(() {
      _recording = true;
      _recordedFor = Duration.zero;
    });
    _recordTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _recordedFor += const Duration(seconds: 1));
      }
    });
  }

  Future<void> _discardRecording() async {
    _recordTicker?.cancel();
    final VoiceRecording? recorded = _recorded;
    final bool recording = _recording;
    setState(() {
      _recording = false;
      _recorded = null;
      _recordedName = null;
    });
    if (recorded != null) await _quietly(recorded.discard);
    if (recording) await _quietly(ref.read(voiceRecorderProvider).cancel);
  }

  /// Ends the recording and shares it as a voice message. A failed upload
  /// keeps the recording for another try.
  Future<void> _sendRecording() async {
    if (_sending) return;
    final AppLocalizations l10n = context.l10n;
    setState(() => _sending = true);
    try {
      VoiceRecording? recording = _recorded;
      if (recording == null) {
        _recordTicker?.cancel();
        try {
          recording = await ref.read(voiceRecorderProvider).stop();
        } on VoiceRecordingTooShort {
          if (mounted) setState(() => _recording = false);
          _snack(l10n.communityRecordingTooShort);
          return;
        } catch (_) {
          if (mounted) setState(() => _recording = false);
          _snack(l10n.communityMicrophoneUnavailable);
          return;
        }
        final String name = voiceMessageName(DateTime.now());
        if (!mounted) {
          await _quietly(recording.discard);
          return;
        }
        setState(() {
          _recording = false;
          _recorded = recording;
          _recordedName = name;
          _recordedFor = recording!.duration;
        });
      }
      await _chat.shareFile(
        TalkUploadFile(
          filename: _recordedName!,
          mediaType: 'audio/mp4',
          length: recording.length,
          openRead: recording.openRead,
        ),
        voice: true,
      );
      await _quietly(recording.discard);
      if (mounted) {
        setState(() {
          _recorded = null;
          _recordedName = null;
        });
      }
    } catch (error) {
      if (mounted) _snack(communityFailureMessage(l10n, error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _removeAttachment(TalkAttachment attachment) => setState(
    () => _attachments = <TalkAttachment>[
      for (final TalkAttachment a in _attachments)
        if (!identical(a, attachment)) a,
    ],
  );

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

  Future<void> _actions(
    TalkMessage m,
    TalkCapabilities caps,
    bool canPost,
    TalkRoomType roomType,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheet) {
      final AppLocalizations l10n = context.l10n;
      final bool comment = m.kind == TalkMessageKind.comment;
      final DateTime now = DateTime.now();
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
              if (canEditTalkMessage(
                m,
                caps: caps,
                roomType: roomType,
                now: now,
              ))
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
              if (canDeleteTalkMessage(m, caps: caps, now: now))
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
    // Talk has no polls in direct chats.
    final bool canPoll =
        caps.has('talk-polls') && room != null && room.type.isGroupLike;
    return ScreenScaffold(
      title: room?.displayName ?? l10n.communityTitle,
      compactTitle: true,
      titleLeading: room == null ? null : TalkRoomAvatar(room: room),
      titleTapHint: l10n.communityInfoOpen,
      onTitleTap: room == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext _) =>
                    TalkChatInfoScreen(token: widget.token),
              ),
            ),
      actions: <Widget>[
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
                          room: room,
                          onLongPress: () => _actions(
                            m,
                            caps,
                            canPost,
                            room?.type ?? TalkRoomType.group,
                          ),
                          onOpenFile: _open,
                          onOpenPoll: (TalkPollRef poll) => showTalkPollSheet(
                            context,
                            token: widget.token,
                            ref: poll,
                            isModerator: room?.isModerator ?? false,
                          ),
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
                canAttach:
                    caps.canShareFiles &&
                    _editing == null &&
                    _attachments.length < kMaxChatAttachments,
                attachments: _editing == null
                    ? _attachments
                    : const <TalkAttachment>[],
                onRemoveAttachment: _removeAttachment,
                onToggleLocation: _toggleLocation,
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
                showPlus:
                    _editing == null &&
                    (canPoll ||
                        caps.canShareFiles &&
                            _attachments.length < kMaxChatAttachments),
                onAttach: () => _attach(
                  files:
                      caps.canShareFiles &&
                      _attachments.length < kMaxChatAttachments,
                  poll: canPoll,
                ),
                onTakePhoto: _takePhoto,
                editing: _editing != null,
                onRecord: _startRecording,
                voice: _recording || _recorded != null
                    ? _VoiceDraft(
                        recording: _recording,
                        duration: _recordedFor,
                        onDiscard: _sending ? null : _discardRecording,
                        onSend: _sending ? null : _sendRecording,
                      )
                    : null,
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

/// A shared file: opens in the in-app viewer.
class _FileButton extends StatelessWidget {
  const _FileButton({required this.file, required this.onOpen});

  final TalkSharedFile file;
  final ValueChanged<TalkSharedFile> onOpen;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => onOpen(file),
    icon: const Icon(AppIcons.insert_drive_file_outlined),
    label: Text(
      file.name,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: context.l10n.communityOpenFile(file.name),
    ),
  );
}

/// A shared photo as a picture in the bubble; tap opens it full screen.
/// While it loads a quiet plate holds the place; if it cannot be shown
/// inline, [fallback] (the file button) takes over.
class _ChatPhoto extends ConsumerWidget {
  const _ChatPhoto({required this.file, required this.fallback});

  /// Tallest an inline photo is drawn. The whole picture is shown at its
  /// own aspect ratio, never cropped; the full screen view zooms.
  static const double _maxHeight = 320;

  final TalkSharedFile file;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<AppDocument?> photo = ref.watch(
      talkSharedPhotoProvider(file),
    );
    final BorderRadius radius = BorderRadius.circular(AppRadius.badge);
    return switch (photo) {
      AsyncData<AppDocument?>(value: final AppDocument doc) => Semantics(
        container: true,
        button: true,
        label: context.l10n.communityOpenPhoto(file.name),
        excludeSemantics: true,
        child: InkWell(
          borderRadius: radius,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext _) => DocumentViewerScreen(document: doc),
            ),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: _maxHeight),
              child: Image.memory(
                doc.bytes,
                fit: BoxFit.contain,
                cacheWidth: 800,
                gaplessPlayback: true,
                frameBuilder: (_, Widget image, int? frame, bool sync) =>
                    sync || frame != null ? image : const _PhotoPlate(),
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
          ),
        ),
      ),
      AsyncLoading<AppDocument?>() => ClipRRect(
        borderRadius: radius,
        child: const _PhotoPlate(),
      ),
      _ => fallback,
    };
  }
}

/// Holds a photo's place while it downloads and decodes.
class _PhotoPlate extends StatelessWidget {
  const _PhotoPlate();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.outline,
    child: const SizedBox(
      width: double.infinity,
      height: _ChatPhoto._maxHeight / 2,
      child: Center(
        child: SizedBox.square(
          dimension: AppSizes.iconSmall,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    ),
  );
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    required this.message,
    required this.room,
    required this.onOpenPoll,
    required this.onLongPress,
    required this.onOpenFile,
    required this.onToggleReaction,
  });

  final TalkMessage message;
  final VoidCallback onLongPress;
  final ValueChanged<TalkSharedFile> onOpenFile;
  final ValueChanged<String> onToggleReaction;
  final ValueChanged<TalkPollRef> onOpenPoll;

  /// The chat, for the sender's picture in a direct chat.
  final TalkRoom? room;

  /// A file message without own text: Talk renders it as the file name,
  /// which the file itself already shows.
  bool get _isFileOnly {
    final TalkSharedFile? file = message.file;
    return file != null && message.text.trim() == file.name;
  }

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
                          if (!_isFileOnly && message.poll == null)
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
                    if (message.poll case final TalkPollRef poll)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: TalkPollCard(
                          poll: poll,
                          onOpen: () => onOpenPoll(poll),
                        ),
                      ),
                    if (message.file case final TalkSharedFile file)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: file.isAudio
                            ? _AudioMessage(
                                file: file,
                                avatar: _SenderAvatar(
                                  message: message,
                                  room: room,
                                ),
                                fallback: _FileButton(
                                  file: file,
                                  onOpen: onOpenFile,
                                ),
                              )
                            : file.isPhoto
                            ? _ChatPhoto(
                                file: file,
                                fallback: _FileButton(
                                  file: file,
                                  onOpen: onOpenFile,
                                ),
                              )
                            : _FileButton(file: file, onOpen: onOpenFile),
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

enum _AttachSource { media, camera, files, poll }

/// A photo whose location could not be removed; nothing was sent.
class _LocationNotRemoved implements Exception {
  const _LocationNotRemoved(this.name);

  final String name;
}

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
              : const Icon(AppIcons.send_outlined),
          onPressed: draft.onSend,
        ),
      ],
    );
  }
}

/// Audio in a bubble, laid out like a messenger's voice message: the
/// sender's picture (with a microphone for a voice message), play and pause,
/// a track to follow and move the position, and the length — or, while it
/// plays, the position. The audio is loaded into memory as the bubble
/// appears and never written to a file.
class _AudioMessage extends ConsumerStatefulWidget {
  const _AudioMessage({
    required this.file,
    required this.avatar,
    required this.fallback,
  });

  final TalkSharedFile file;
  final Widget avatar;

  /// Shown instead when the audio cannot be loaded or played here.
  final Widget fallback;

  @override
  ConsumerState<_AudioMessage> createState() => _AudioMessageState();
}

class _AudioMessageState extends ConsumerState<_AudioMessage> {
  AudioPlayback? _player;
  StreamSubscription<void>? _ended;
  Timer? _ticker;
  bool _starting = false;
  bool _playing = false;
  bool _paused = false;
  Duration _at = Duration.zero;

  bool get _active => _playing || _paused;

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_ended?.cancel());
    final AudioPlayback? player = _player;
    if (player != null && _active) {
      unawaited(player.stop().catchError((Object _) {}));
    }
    super.dispose();
  }

  AudioPlayback _ensurePlayer() {
    if (_player case final AudioPlayback player) return player;
    final AudioPlayback player = ref.read(chatAudioPlayerProvider)();
    _ended = player.finished.listen((_) {
      _ticker?.cancel();
      if (mounted) {
        setState(() {
          _playing = false;
          _paused = false;
          _at = Duration.zero;
        });
      }
    });
    return _player = player;
  }

  /// Follows the position while it plays.
  void _follow(AudioPlayback player) {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) async {
      try {
        final Duration at = await player.position();
        if (mounted && _playing) setState(() => _at = at);
      } catch (_) {
        // The next tick or the end of playback sets it right.
      }
    });
  }

  Future<void> _toggle(TalkSharedAudio audio) async {
    if (_starting) return;
    final AudioPlayback player = _ensurePlayer();
    try {
      if (_playing) {
        _ticker?.cancel();
        await player.pause();
        if (mounted) {
          setState(() {
            _playing = false;
            _paused = true;
          });
        }
      } else if (_paused) {
        await player.resume();
        if (mounted) {
          setState(() {
            _playing = true;
            _paused = false;
          });
        }
        _follow(player);
      } else {
        setState(() => _starting = true);
        final Duration from = _at;
        await player.play(audio.bytes);
        // Moved along the track before playing: start there.
        if (from > Duration.zero && from < audio.length) {
          await player.seek(from);
        }
        if (mounted) setState(() => _playing = true);
        _follow(player);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(communityFailureMessage(context.l10n, error))),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// While it plays or is paused, moves the playback; before that the
  /// track only remembers where to start.
  Future<void> _seek(Duration to) async {
    final AudioPlayback? player = _player;
    if (player == null || !_active) return;
    try {
      await player.seek(to);
    } catch (_) {
      // Playback ended meanwhile; nothing to move.
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final AsyncValue<TalkSharedAudio?> state = ref.watch(
      talkSharedAudioProvider(widget.file),
    );
    if (state case AsyncData<TalkSharedAudio?>(value: null)) {
      return widget.fallback;
    }
    final TalkSharedAudio? audio = state.value;
    final bool voice = widget.file.isVoiceMessage;
    final Duration length = audio?.length ?? Duration.zero;
    final double max = length.inMilliseconds.toDouble();
    final double value = _at.inMilliseconds.toDouble().clamp(0, max);
    return SizedBox(
      width: AppSizes.audioMessageWidth,
      child: Row(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              widget.avatar,
              if (voice)
                Positioned(
                  right: -AppSpacing.xs,
                  bottom: -AppSpacing.xs,
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xxs),
                        child: Icon(
                          AppIcons.mic_outlined,
                          size: AppSizes.iconSmall - AppSpacing.xs,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            tooltip: _playing
                ? (voice ? l10n.communityPauseVoice : l10n.communityPauseAudio)
                : (voice ? l10n.communityPlayVoice : l10n.communityPlayAudio),
            icon: _starting || audio == null
                ? const SizedBox.square(
                    dimension: AppSizes.iconSmall,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _playing ? AppIcons.pause_outlined : AppIcons.play_outlined,
                  ),
            onPressed: audio == null ? null : () => _toggle(audio),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  label: l10n.communityAudioPosition,
                  child: Slider(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.md,
                    ),
                    value: max > 0 ? value : 0,
                    max: max > 0 ? max : 1,
                    semanticFormatterCallback: (double v) =>
                        _clock(Duration(milliseconds: v.round())),
                    onChanged: max > 0
                        ? (double v) => setState(
                            () => _at = Duration(milliseconds: v.round()),
                          )
                        : null,
                    onChangeEnd: max > 0
                        ? (double v) => _seek(Duration(milliseconds: v.round()))
                        : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.sm),
                  child: Text(
                    audio == null
                        ? '–:––'
                        : _clock(_active || _at > Duration.zero ? _at : length),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The sender of a message as a small round picture: in a direct chat the
/// other person's Nextcloud picture (Talk serves it as the room's), else
/// their initials. Pictures of group members would need Nextcloud's general
/// avatar endpoint, which the app does not call. Decorative: the bubble names
/// the sender.
class _SenderAvatar extends StatelessWidget {
  const _SenderAvatar({required this.message, required this.room});

  final TalkMessage message;
  final TalkRoom? room;

  @override
  Widget build(BuildContext context) {
    if (room case final TalkRoom r
        when !message.isOwn && r.type == TalkRoomType.oneToOne) {
      return TalkRoomAvatar(room: r);
    }
    return ChatInitialsAvatar(
      name: message.authorName,
      // The bubble already has the plate's usual colour.
      color: context.colors.surface,
    );
  }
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
    required this.contextLine,
    required this.cancelLabel,
    required this.onCancelContext,
    required this.onChanged,
    required this.onSend,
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
  final String? contextLine;
  final String cancelLabel;
  final VoidCallback onCancelContext;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;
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
                  // Empty: quick capture instead of a send arrow that has
                  // nothing to send. The first character brings the arrow.
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (BuildContext context, TextEditingValue value, _) {
                      final bool empty =
                          value.text.trim().isEmpty && attachments.isEmpty;
                      if (empty && !editing && !sending && canAttach) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            IconButton(
                              tooltip: l10n.communityTakePhoto,
                              icon: const Icon(AppIcons.photo_camera_outlined),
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
                      return IconButton(
                        tooltip: l10n.communitySend,
                        icon: sending
                            ? const SizedBox.square(
                                dimension: AppSizes.iconSmall,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(AppIcons.send_outlined),
                        onPressed: sending ? null : onSend,
                      );
                    },
                  ),
                ],
              ),
          ],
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
