// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/images/bounded_image.dart';
import '../../../core/documents/app_document.dart';
import '../../../core/documents/document_viewer_screen.dart';
import '../../../core/media/memory_audio_player.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/appearance_preferences.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../l10n/l10n.dart';
import '../../campusmap/application/campus_map_providers.dart';
import '../../campusmap/domain/room_mention.dart';
import '../../campusmap/presentation/room_link.dart';
import '../application/chat_appearance_controller.dart';
import '../application/community_controllers.dart';
import '../application/talk_chat_controller.dart';
import '../data/photo_location.dart';
import '../data/talk_attachment_picker.dart';
import '../data/voice_recorder.dart';
import '../domain/chat_layout.dart';
import '../domain/chat_look.dart';
import '../domain/chat_message_info.dart';
import '../domain/chat_timeline.dart';
import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_message.dart';
import '../domain/talk_message_rules.dart';
import '../domain/talk_poll.dart';
import '../domain/talk_room.dart';
import 'chat_camera_screen.dart';
import 'chat_glass.dart';
import 'chat_message_info_sheet.dart';
import 'chat_reactions.dart';
import 'chat_spacing.dart';
import 'talk_status_widgets.dart';
import 'community_messages.dart';
import 'community_widgets.dart';
import 'talk_chat_info_screen.dart';
import 'talk_poll_widgets.dart';

part 'chat_bubble.dart';
part 'chat_composer.dart';

/// Scrolled further than this from the newest message, a button leads back.
const double _jumpThreshold = 600;

/// With more unread messages than this, the chat opens at the first one.
const int _unreadJumpMinimum = 6;

/// § 7.3: one chat. The app offers no calls or video (§ 8).
class TalkChatScreen extends ConsumerStatefulWidget {
  const TalkChatScreen({required this.token, this.openAtMessage, super.key});

  final String token;

  /// A message to show once the chat is there, e.g. a search hit.
  final int? openAtMessage;

  @override
  ConsumerState<TalkChatScreen> createState() => _TalkChatScreenState();
}

class _TalkChatScreenState extends ConsumerState<TalkChatScreen>
    with WidgetsBindingObserver {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  TalkMessage? _replyTo;
  TalkMessage? _editing;
  bool _sending = false;
  List<TalkAttachment> _attachments = const <TalkAttachment>[];
  List<TalkUserSuggestion> _suggestions = const <TalkUserSuggestion>[];
  Timer? _mentionDebounce;
  int _mentionSeq = 0;

  /// The microphone is on.
  bool _recording = false;
  bool _startingRecord = false;
  Duration _recordedFor = Duration.zero;
  Timer? _recordTicker;

  /// A finished recording whose send failed; the send button tries again.
  VoiceRecording? _recorded;
  String? _recordedName;

  final ScrollController _scroll = ScrollController();

  /// Finds a message's row for jumping to it.
  final Map<int, GlobalKey> _keys = <int, GlobalKey>{};
  int? _highlight;
  bool _away = false;
  int _newWhileAway = 0;

  /// [TalkChatScreen.openAtMessage] has been jumped to.
  bool _openedAt = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    // A chat kept in memory is there in the first frame, before any change
    // the listener could report.
    if (widget.openAtMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openAtTarget();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Nothing is recorded in the background: leaving the foreground ends and
    // discards any active voice recording immediately.
    if (state != AppLifecycleState.resumed && _recording) {
      unawaited(_discardRecording());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _mentionDebounce?.cancel();
    _recordTicker?.cancel();
    // Leaving the chat ends a recording and drops any unuploaded camera shots.
    final VoiceRecording? recorded = _recorded;
    if (_recording) unawaited(_quietly(ref.read(voiceRecorderProvider).cancel));
    if (recorded != null) unawaited(_quietly(recorded.discard));
    for (final TalkAttachment attachment in _attachments) {
      _discardAttachment(attachment);
    }
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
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
  Future<void> _submit({bool silent = false}) async {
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
        final List<TalkAttachment> pending = List<TalkAttachment>.of(
          _attachments,
        );
        final List<TalkUploadFile> uploads = <TalkUploadFile>[
          for (final TalkAttachment a in pending) await _upload(a),
        ];
        for (int i = 0; i < uploads.length; i++) {
          await _chat.shareFile(uploads[i]);
          final TalkAttachment sent = pending[i];
          _discardAttachment(sent);
          if (!mounted) return;
          setState(
            () => _attachments = <TalkAttachment>[
              for (final TalkAttachment a in _attachments)
                if (!identical(a, sent)) a,
            ],
          );
        }
        if (text.trim().isNotEmpty) {
          await _chat.send(text, replyTo: _replyTo?.id, silent: silent);
        }
      }
      _mentionSeq++;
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
    final int seq = ++_mentionSeq;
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
        if (mounted && seq == _mentionSeq) {
          setState(() => _suggestions = found.take(5).toList());
        }
      } catch (_) {
        if (mounted && seq == _mentionSeq) {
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
    _mentionSeq++;
    final TextEditingValue? next = insertTalkMention(_input.value, user.id);
    if (next != null) _input.value = next;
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

  /// The chat camera; its gallery button leads to the photo picker.
  Future<void> _takePhoto() async {
    final TalkAttachmentPicker picker = ref.read(talkAttachmentPickerProvider);
    final ChatCameraResult? result;
    try {
      result = await ref.read(chatCameraOpenerProvider)(context);
    } catch (_) {
      if (mounted) _snack(context.l10n.communityCameraUnavailable);
      return;
    }
    if (!mounted) {
      if (result case ChatCameraShot(:final file) when file.path.isNotEmpty) {
        unawaited(
          _quietly(() async {
            final File f = File(file.path);
            if (await f.exists()) await f.delete();
          }),
        );
      }
      return;
    }
    switch (result) {
      case null:
        return;
      case ChatCameraGallery():
        await _stage(picker.pickMedia);
      case ChatCameraShot(:final file):
        await _stage(
          () async => <TalkAttachment>[await picker.photoFrom(file)],
        );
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
    if (picked.isEmpty) return;
    if (!mounted) {
      for (final TalkAttachment a in picked) {
        _discardAttachment(a);
      }
      return;
    }
    final int room = math.max(0, kMaxChatAttachments - _attachments.length);
    for (final TalkAttachment extra in picked.skip(room)) {
      _discardAttachment(extra);
    }
    final PhotoLocationTool location = ref.read(photoLocationToolProvider);
    final List<TalkAttachment> checked = <TalkAttachment>[
      for (final TalkAttachment a in picked.take(room))
        await _withLocationInfo(location, a),
    ];
    if (!mounted) {
      for (final TalkAttachment a in checked) {
        _discardAttachment(a);
      }
      return;
    }
    final int roomNow = math.max(0, kMaxChatAttachments - _attachments.length);
    final List<TalkAttachment> accepted = checked.take(roomNow).toList();
    for (final TalkAttachment extra in checked.skip(roomNow)) {
      _discardAttachment(extra);
    }
    setState(
      () => _attachments = <TalkAttachment>[..._attachments, ...accepted],
    );
    if (picked.length > room || checked.length > roomNow) {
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
    return cleanedPhotoUpload(attachment.file, bytes);
  }

  static Future<void> _quietly(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  static void _discardAttachment(TalkAttachment attachment) {
    final Future<void> Function()? discard = attachment.discard;
    if (discard != null) unawaited(_quietly(discard));
  }

  /// Turns the microphone on. It stays on only while the recording bar is
  /// shown; leaving the chat discards the recording.
  Future<void> _startRecording() async {
    if (_startingRecord || _recording || _recorded != null || _sending) return;
    _startingRecord = true;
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
    } finally {
      _startingRecord = false;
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

  void _removeAttachment(TalkAttachment attachment) {
    _discardAttachment(attachment);
    setState(
      () => _attachments = <TalkAttachment>[
        for (final TalkAttachment a in _attachments)
          if (!identical(a, attachment)) a,
      ],
    );
  }

  Future<void> _open(TalkSharedFile file) async {
    await _guard(() async {
      final AppDocument document = await _chat.download(file);
      if (!mounted) return;
      await openDocumentViewer(context, document);
    });
  }

  void _startReply(TalkMessage m) {
    setState(() {
      _replyTo = m;
      _editing = null;
    });
    _focus.requestFocus();
  }

  /// A quick reaction toggles; the plus opens the whole emoji choice.
  Future<void> _pick(TalkMessage m, String emoji) async {
    String chosen = emoji;
    if (emoji == kMoreReactions) {
      final String? picked = await showChatEmojiPicker(
        context,
        inChat: _emojisInChat(),
      );
      if (picked == null || !mounted) return;
      chosen = picked;
    }
    await _guard(
      () => _chat.react(m.id, chosen, add: !m.ownReactions.contains(chosen)),
    );
  }

  /// The emojis used last in this chat: this account's own reactions,
  /// newest first, then the others' by how often they were used.
  List<String> _emojisInChat() => recentChatEmojis(
    ref.read(talkChatControllerProvider(widget.token)).value?.messages ??
        const <TalkMessage>[],
  );

  Future<void> _openReactionBar(TalkMessage m, Rect anchor) async {
    final String? emoji = await showReactionBar(
      context,
      anchor: anchor,
      own: m.ownReactions,
    );
    if (emoji != null && mounted) await _pick(m, emoji);
  }

  void _showReactors(TalkMessage m) =>
      showReactorsSheet(context, () => _chat.reactionDetails(m.id));

  /// This chat as the room list knows it.
  TalkRoom? get _room => ref
      .read(talkRoomsControllerProvider)
      .value
      ?.rooms
      .where((TalkRoom r) => r.token == widget.token)
      .firstOrNull;

  /// "Nachrichteninfo": sent, edited and read, as far as Talk tells.
  void _showInfo(TalkMessage m, TalkCapabilities caps, TalkRoom? room) {
    final TalkChatState? state = ref
        .read(talkChatControllerProvider(widget.token))
        .value;
    showChatMessageInfo(
      context,
      message: m,
      group: room?.type.isGroupLike ?? true,
      info: chatMessageInfo(
        m,
        lastCommonRead: state?.lastCommonRead,
        readStatus: caps.hasReadStatus,
        noteToSelf: room?.type == TalkRoomType.noteToSelf,
      ),
    );
  }

  /// Talk's "remind me later": its own suggestions, a chosen time, or
  /// removing a reminder that is already set.
  Future<void> _remind(TalkMessage m) async {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).toLanguageTag();
    String date(DateTime d) => DateFormat.MMMEd(locale).format(d.toLocal());
    String time(DateTime d) => DateFormat.Hm(locale).format(d.toLocal());
    DateTime? existing;
    try {
      existing = await _chat.reminder(m.id);
    } catch (_) {
      // Without it the choices still work; only "remove" is missing.
    }
    if (!mounted) return;
    final List<ChatReminderOption> options = chatReminderOptions(
      DateTime.now(),
    );
    final _ReminderChoice? choice = await showModalBottomSheet<_ReminderChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext sheet) {
        final TextTheme text = Theme.of(sheet).textTheme;
        void pop(_ReminderChoice c) => Navigator.of(sheet).pop(c);
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    0,
                    AppSpacing.gutter,
                    AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(l10n.chatRemindTitle, style: text.titleMedium),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        l10n.chatRemindNote,
                        style: text.bodySmall?.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (existing case final DateTime at)
                  ListTile(
                    leading: const Icon(AppIcons.notifications_off_outlined),
                    title: Text(l10n.chatRemindRemove),
                    subtitle: Text(l10n.chatRemindExisting(date(at), time(at))),
                    onTap: () => pop(const _ReminderChoice.remove()),
                  ),
                for (final ChatReminderOption o in options)
                  ListTile(
                    leading: const Icon(AppIcons.notifications_outlined),
                    title: Text(switch (o.preset) {
                      ChatReminderPreset.laterToday =>
                        l10n.chatRemindLaterToday,
                      ChatReminderPreset.tomorrow => l10n.chatRemindTomorrow,
                      ChatReminderPreset.thisWeekend => l10n.chatRemindWeekend,
                      ChatReminderPreset.nextWeek => l10n.chatRemindNextWeek,
                    }),
                    subtitle: Text(l10n.chatRemindAt(date(o.at), time(o.at))),
                    onTap: () => pop(_ReminderChoice.at(o.at)),
                  ),
                ListTile(
                  leading: const Icon(AppIcons.edit_calendar_outlined),
                  title: Text(l10n.chatRemindCustom),
                  onTap: () => pop(const _ReminderChoice.custom()),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    if (choice.remove) {
      await _guard(() async {
        await _chat.deleteReminder(m.id);
        _snack(l10n.chatRemindRemoved);
      });
      return;
    }
    DateTime? at = choice.when;
    if (choice.custom) at = await _pickReminderTime();
    if (at == null || !mounted) return;
    if (!at.isAfter(DateTime.now())) {
      _snack(l10n.chatRemindPast);
      return;
    }
    final DateTime chosen = at;
    await _guard(() async {
      await _chat.setReminder(m.id, chosen);
      _snack(l10n.chatRemindSet(date(chosen), time(chosen)));
    });
  }

  Future<DateTime?> _pickReminderTime() async {
    final DateTime now = DateTime.now();
    final DateTime? day = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (day == null || !mounted) return null;
    final TimeOfDay? clock = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
    );
    if (clock == null) return null;
    return DateTime(day.year, day.month, day.day, clock.hour, clock.minute);
  }

  /// Asks before sending without notifications: a long press is easy to
  /// make by accident.
  Future<void> _offerSilentSend() async {
    final AppLocalizations l10n = context.l10n;
    final bool? silent = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: ListTile(
          leading: const Icon(AppIcons.notifications_off_outlined),
          title: Text(l10n.chatSendSilently),
          subtitle: Text(l10n.chatSendSilentlyHint),
          onTap: () => Navigator.of(sheet).pop(true),
        ),
      ),
    );
    if (silent == true && mounted) await _submit(silent: true);
  }

  /// Scrolls until the message [id] is built, then centres it; with
  /// [highlight] it is outlined for a moment.
  Future<void> _jumpTo(int id, {bool highlight = true}) async {
    final TalkChatState? chatState = ref
        .read(talkChatControllerProvider(widget.token))
        .value;
    final List<TalkMessage> loaded =
        chatState?.messages ?? const <TalkMessage>[];
    if (!loaded.any((TalkMessage m) => m.id == id)) {
      _snack(context.l10n.chatParentNotLoaded);
      return;
    }

    Future<bool> revealIfBuilt() async {
      final BuildContext? target = _keys[id]?.currentContext;
      if (target == null || !target.mounted) return false;
      await Scrollable.ensureVisible(
        target,
        alignment: 0.5,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
      if (highlight && mounted) {
        setState(() => _highlight = id);
        Timer(const Duration(milliseconds: 1600), () {
          if (mounted && _highlight == id) setState(() => _highlight = null);
        });
      }
      return true;
    }

    if (await revealIfBuilt()) return;
    if (!_scroll.hasClients) return;

    // Estimate the reversed list position proportionally so jumping inside a
    // long chat reaches old hits in a few frames instead of timing out.
    final List<ChatItem> items = layoutChat(
      loaded,
      lastReadId: chatState?.lastReadAtOpen,
    );
    final int chronological = items.indexWhere(
      (ChatItem item) => item is ChatMessageItem && item.message.id == id,
    );
    if (chronological >= 0 && items.length > 1) {
      final int reversedIndex = items.length - 1 - chronological;
      final ScrollPosition pos = _scroll.position;
      if (pos.maxScrollExtent > 0) {
        final double guess =
            (pos.maxScrollExtent * reversedIndex / (items.length - 1)).clamp(
              pos.minScrollExtent,
              pos.maxScrollExtent,
            );
        _scroll.jumpTo(guess);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || await revealIfBuilt()) return;
      }
    }

    for (int i = 0; i < 60 && mounted; i++) {
      if (!_scroll.hasClients) return;
      final ScrollPosition position = _scroll.position;
      final List<int> visibleIds = <int>[
        for (final MapEntry<int, GlobalKey> entry in _keys.entries)
          if (entry.value.currentContext?.mounted == true) entry.key,
      ];
      final int direction;
      if (visibleIds.isEmpty) {
        direction = 1;
      } else {
        visibleIds.sort();
        if (id < visibleIds.first) {
          direction = 1;
        } else if (id > visibleIds.last) {
          direction = -1;
        } else {
          direction = id < visibleIds[visibleIds.length ~/ 2] ? 1 : -1;
        }
      }
      final double next =
          (position.pixels + position.viewportDimension * 0.75 * direction)
              .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (next == position.pixels) return;
      _scroll.jumpTo(next);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || await revealIfBuilt()) return;
    }
  }

  void _toLatest() {
    if (!_scroll.hasClients) return;
    setState(() => _newWhileAway = 0);
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  void _onScroll() {
    final bool away = _scroll.hasClients && _scroll.offset > _jumpThreshold;
    if (away != _away) {
      setState(() {
        _away = away;
        if (!away) _newWhileAway = 0;
      });
    }
  }

  /// Jumps to [TalkChatScreen.openAtMessage] once the chat has messages.
  void _openAtTarget() {
    final int? target = widget.openAtMessage;
    if (target == null || _openedAt) return;
    final List<TalkMessage> messages =
        ref.read(talkChatControllerProvider(widget.token)).value?.messages ??
        const <TalkMessage>[];
    if (messages.isEmpty) return;
    _openedAt = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_jumpTo(target));
    });
  }

  /// Counts what arrives from others while the user reads further up, and
  /// on first load opens at the unread messages when there are many.
  void _onChatChanged(
    AsyncValue<TalkChatState>? before,
    AsyncValue<TalkChatState> after,
  ) {
    final List<TalkMessage>? next = after.value?.messages;
    if (next == null) return;
    if (widget.openAtMessage != null && !_openedAt) {
      _openAtTarget();
      return;
    }
    final List<TalkMessage>? prev = before?.value?.messages;
    final int? lastRead = after.value?.lastReadAtOpen;
    if (lastRead != null && before?.value?.lastReadAtOpen == null) {
      // Opened at a search hit: that is where the person wants to be.
      if (widget.openAtMessage != null) return;
      if (after.value!.unreadAtOpen > _unreadJumpMinimum) {
        final int? first = next
            .where((TalkMessage m) => m.id > lastRead && !m.isOwn)
            .map((TalkMessage m) => m.id)
            .firstOrNull;
        if (first != null) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _jumpTo(first, highlight: false),
          );
        }
      }
      return;
    }
    if (prev == null || !_away) return;
    final int newest = newestMessageId(prev) ?? 0;
    final int arrived = next
        .where((TalkMessage m) => m.id > newest && !m.isOwn)
        .length;
    if (arrived > 0) setState(() => _newWhileAway += arrived);
  }

  Future<void> _actions(
    TalkMessage m,
    TalkCapabilities caps,
    bool canPost,
    TalkRoomType roomType,
    bool canReact,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (BuildContext sheet) {
      final AppLocalizations l10n = context.l10n;
      final bool comment = m.kind == TalkMessageKind.comment;
      final DateTime now = DateTime.now();
      void close() => Navigator.of(sheet).pop();
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (comment && canReact)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.metrics.screenPadding,
                    0,
                    context.metrics.screenPadding,
                    AppSpacing.sm,
                  ),
                  child: ReactionRow(
                    own: m.ownReactions,
                    onPick: (String emoji) {
                      close();
                      _pick(m, emoji);
                    },
                  ),
                ),
              if (comment && canPost && m.isReplyable && caps.canReply)
                ListTile(
                  leading: const Icon(AppIcons.reply),
                  title: Text(l10n.communityReply),
                  onTap: () {
                    close();
                    _startReply(m);
                  },
                ),
              if (comment && m.text.isNotEmpty)
                ListTile(
                  leading: const Icon(AppIcons.description_outlined),
                  title: Text(
                    MaterialLocalizations.of(context).copyButtonLabel,
                  ),
                  onTap: () {
                    close();
                    Clipboard.setData(ClipboardData(text: m.text));
                  },
                ),
              if (comment && caps.canRemind)
                ListTile(
                  leading: const Icon(AppIcons.notifications_outlined),
                  title: Text(l10n.chatRemind),
                  onTap: () {
                    close();
                    _remind(m);
                  },
                ),
              if (m.reactions.isNotEmpty)
                ListTile(
                  leading: const Icon(AppIcons.add_reaction_outlined),
                  title: Text(l10n.chatReactorsShow),
                  onTap: () {
                    close();
                    _showReactors(m);
                  },
                ),
              ListTile(
                leading: const Icon(AppIcons.info_outline),
                title: Text(l10n.chatInfo),
                onTap: () {
                  close();
                  _showInfo(m, caps, _room);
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
                    close();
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
                    close();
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
    ref.listen<AsyncValue<TalkChatState>>(
      talkChatControllerProvider(widget.token),
      _onChatChanged,
    );
    final AsyncValue<TalkChatState> chat = ref.watch(
      talkChatControllerProvider(widget.token),
    );
    final TalkRoom? room = ref
        .watch(talkRoomsControllerProvider)
        .value
        ?.rooms
        .where((TalkRoom r) => r.token == widget.token)
        .firstOrNull;
    final TalkCapabilities? knownCaps = ref
        .watch(talkCapabilitiesProvider)
        .value;
    final TalkCapabilities caps = knownCaps ?? TalkCapabilities.none;
    // Only a server with read status reports how far everyone has read: the
    // kept ticks are shown before the capabilities have arrived.
    final bool readStatus = knownCaps?.hasReadStatus ?? true;
    final RoomResolver rooms = ref.watch(roomResolverProvider);
    final bool canPost = room == null || (room.canPost && !room.readOnly);
    final bool canReact = caps.canReact && (room?.canReact ?? true);
    final bool group = room?.type.isGroupLike ?? false;
    final TalkRoomType roomType = room?.type ?? TalkRoomType.group;
    // Talk has no polls in direct chats.
    final bool canPoll =
        caps.has('talk-polls') && room != null && room.type.isGroupLike;
    final ChatLook look = ref.watch(chatLookProvider(widget.token));
    final ChatSpacing spacing = ChatSpacing.of(
      ref.watch(
        chatAppearanceProvider.select((ChatAppearance a) => a.messageDensity),
      ),
    );
    final AccentScheme? accent = look.colour.scheme;
    final ThemeData theme = accent == null
        ? Theme.of(context)
        : AppTheme.withAccent(Theme.of(context), accent);
    final TalkMessage? replyTo = _replyTo;
    final TalkMessage? editing = _editing;
    // The composer belongs to a loaded chat, as the messages do.
    final bool loaded = chat.hasValue && !chat.hasError;

    final Widget header = ScreenHeader(
      title: room?.displayName ?? l10n.communityTitle,
      compactTitle: true,
      rule: false,
      topSpacing: AppSpacing.xs,
      titleLeading: room == null
          ? null
          : WithPresence(
              presence: room.peerStatus?.presence,
              child: TalkRoomAvatar(room: room),
            ),
      titleTapHint: l10n.communityInfoOpen,
      onTitleTap: room == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext _) =>
                    TalkChatInfoScreen(token: widget.token),
              ),
            ),
      // Reporting a group lives in its overview, behind the title.
    );

    final Widget? bottom = !loaded
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_suggestions.isNotEmpty)
                Semantics(
                  container: true,
                  label: l10n.communityMentionSuggestions,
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
              if (canPost)
                _Composer(
                  controller: _input,
                  focus: _focus,
                  sending: _sending,
                  canAttach:
                      caps.canShareFiles &&
                      editing == null &&
                      _attachments.length < kMaxChatAttachments,
                  attachments: editing == null
                      ? _attachments
                      : const <TalkAttachment>[],
                  onRemoveAttachment: _removeAttachment,
                  onToggleLocation: _toggleLocation,
                  context_: editing != null
                      ? _ComposerContext(
                          icon: AppIcons.edit_outlined,
                          title: l10n.communityEditing,
                          text: editing.text,
                          cancelLabel: l10n.communityCancelEdit,
                        )
                      : replyTo != null
                      ? _ComposerContext(
                          icon: AppIcons.reply,
                          title: l10n.communityReplyingTo(
                            replyTo.isOwn
                                ? l10n.communityYou
                                : replyTo.authorName,
                          ),
                          text: replyTo.file?.name ?? replyTo.text,
                          cancelLabel: l10n.communityCancelReply,
                        )
                      : null,
                  onCancelContext: () => setState(() {
                    if (_editing != null) _input.clear();
                    _editing = null;
                    _replyTo = null;
                  }),
                  onChanged: _onTextChanged,
                  onSend: _submit,
                  onSendSilently: caps.canSendSilently
                      ? _offerSilentSend
                      : null,
                  showPlus:
                      editing == null &&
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
                  editing: editing != null,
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
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Row(
                      children: <Widget>[
                        const Icon(AppIcons.lock_outline),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: Text(l10n.communityReadOnly)),
                      ],
                    ),
                  ),
                ),
            ],
          );

    Widget body(BuildContext context, EdgeInsets insets) => chat.when(
      skipLoadingOnRefresh: true,
      loading: () => Padding(padding: insets, child: const LoadingView()),
      error: (Object error, StackTrace _) => Padding(
        padding: insets,
        child: EmptyView(
          icon: AppIcons.error_outline,
          message: communityFailureMessage(l10n, error),
          action: FilledButton.icon(
            onPressed: () =>
                ref.invalidate(talkChatControllerProvider(widget.token)),
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.actionRetry),
          ),
        ),
      ),
      data: (TalkChatState state) {
        final List<ChatItem> items = layoutChat(
          state.messages,
          lastReadId: state.lastReadAtOpen,
        );
        final int? read = readStatus && roomType != TalkRoomType.noteToSelf
            ? state.lastCommonRead
            : null;
        // Precompute key -> reversed index BEFORE ListView.builder queries
        // findChildIndexCallback, so arriving messages shift existing bubbles
        // without unmounting active audio players.
        final Map<GlobalKey, int> indexOf = <GlobalKey, int>{};
        final Set<int> liveIds = <int>{};
        for (int i = 0; i < items.length; i++) {
          final ChatItem item = items[items.length - 1 - i];
          if (item case ChatMessageItem(:final TalkMessage message)) {
            liveIds.add(message.id);
            final GlobalKey key = _keys.putIfAbsent(message.id, GlobalKey.new);
            indexOf[key] = i;
          }
        }
        _keys.removeWhere((int id, _) => !liveIds.contains(id));
        Widget itemAt(int index) {
          final ChatItem item = items[items.length - 1 - index];
          switch (item) {
            case ChatDayItem(:final DateTime day):
              return _DayChip(day: day);
            case ChatUnreadItem():
              return const _UnreadDivider();
            case ChatMessageItem(:final TalkMessage message):
              final TalkMessage m = message;
              final GlobalKey key = _keys.putIfAbsent(m.id, GlobalKey.new);
              final bool replyable =
                  canPost && m.isComment && m.isReplyable && caps.canReply;
              return KeyedSubtree(
                key: key,
                child: _MessageTile(
                  item: item,
                  room: room,
                  spacing: spacing,
                  showSender: group,
                  delivery: read == null || !m.isOwn || !m.isComment
                      ? null
                      : m.id <= read
                      ? _Delivery.read
                      : _Delivery.sent,
                  highlighted: _highlight == m.id,
                  rooms: rooms,
                  canReact: canReact && m.isComment,
                  onActions: (Rect _) =>
                      _actions(m, caps, canPost, roomType, canReact),
                  onReactionBar: (Rect anchor) => _openReactionBar(m, anchor),
                  onReply: replyable ? () => _startReply(m) : null,
                  onInfo: () => _showInfo(m, caps, room),
                  onOpenFile: _open,
                  onOpenPoll: (TalkPollRef poll) => showTalkPollSheet(
                    context,
                    token: widget.token,
                    ref: poll,
                    isModerator: room?.isModerator ?? false,
                  ),
                  onToggleReaction: (String r) => _guard(
                    () =>
                        _chat.react(m.id, r, add: !m.ownReactions.contains(r)),
                  ),
                  onShowReactors: () => _showReactors(m),
                  onJumpToParent: _jumpTo,
                ),
              );
          }
        }

        return Stack(
          children: <Widget>[
            if (state.messages.isEmpty)
              Padding(
                padding: insets,
                child: Center(child: _ChatPill(l10n.communityChatEmpty)),
              )
            else
              // Like a messenger: dragging the messages or tapping between
              // them puts the keyboard away. Taps on a bubble still reach it.
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _focus.unfocus,
                child: ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    insets.top + AppSpacing.sm,
                    AppSpacing.md,
                    insets.bottom + AppSpacing.md,
                  ),
                  itemCount: items.length + (state.canLoadOlder ? 1 : 0),
                  findChildIndexCallback: (Key key) =>
                      key is GlobalKey ? indexOf[key] : null,
                  itemBuilder: (BuildContext context, int index) {
                    if (index == items.length) {
                      return Center(
                        child: TextButton(
                          onPressed: () => _guard(_chat.loadOlder),
                          child: Text(l10n.communityLoadOlder),
                        ),
                      );
                    }
                    return itemAt(index);
                  },
                ),
              ),
            if (state.fromCache)
              Positioned(
                top: insets.top + AppSpacing.sm,
                left: AppSpacing.md,
                right: AppSpacing.md,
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
            if (_away && state.messages.isNotEmpty)
              PositionedDirectional(
                end: AppSpacing.md,
                bottom: insets.bottom + AppSpacing.md,
                child: _JumpToLatest(count: _newWhileAway, onTap: _toLatest),
              ),
          ],
        );
      },
    );

    return Theme(
      data: theme,
      child: ChatGlassScaffold(
        wallpaper: look.wallpaper,
        header: header,
        bottom: bottom,
        body: body,
      ),
    );
  }
}

/// A choice in the reminder sheet.
class _ReminderChoice {
  const _ReminderChoice.at(DateTime this.when) : remove = false, custom = false;
  const _ReminderChoice.remove() : when = null, remove = true, custom = false;
  const _ReminderChoice.custom() : when = null, remove = false, custom = true;

  final DateTime? when;
  final bool remove;
  final bool custom;
}

/// Back to the newest messages, with how many arrived meanwhile.
class _JumpToLatest extends StatelessWidget {
  const _JumpToLatest({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    return Semantics(
      button: true,
      label: count > 0
          ? '${l10n.chatJumpToLatest}, ${l10n.chatNewMessages(count)}'
          : l10n.chatJumpToLatest,
      excludeSemantics: true,
      child: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: Material(
          color: colors.surface,
          elevation: 3,
          shape: CircleBorder(
            side: BorderSide(color: colors.outline, width: AppSizes.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: const SizedBox.square(
              dimension: AppSizes.minTouchTarget,
              child: Icon(AppIcons.keyboard_arrow_down),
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

/// [value] with a mention of [userId] in place of the `@query` its cursor
/// stands in, or `null` when there is no such query.
///
/// A suggestion can outlive what it was offered for: the text was sent or
/// cleared, or the field lost its cursor, before the tap arrived.
@visibleForTesting
TextEditingValue? insertTalkMention(TextEditingValue value, String userId) {
  final int cursor = value.selection.baseOffset;
  if (cursor < 0 || cursor > value.text.length) return null;
  final int at = value.text.substring(0, cursor).lastIndexOf('@');
  if (at < 0) return null;
  final String mention = '@"$userId" ';
  return TextEditingValue(
    text: value.text.substring(0, at) + mention + value.text.substring(cursor),
    selection: TextSelection.collapsed(offset: at + mention.length),
  );
}
