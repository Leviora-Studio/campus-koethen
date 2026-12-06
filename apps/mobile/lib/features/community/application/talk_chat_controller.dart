// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/documents/app_document.dart';
import '../../../core/media/memory_audio_player.dart';
import '../data/talk_http_client.dart';
import '../domain/chat_timeline.dart';
import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_message.dart';
import '../domain/talk_poll.dart';
import '../domain/talk_room.dart';
import 'community_controllers.dart';
import 'community_providers.dart';

/// Photos larger than this are shown as a file, not inline.
const int kMaxInlinePhotoBytes = 15 * 1024 * 1024;

/// A shared photo for the inline view, in memory only. Kept for two minutes
/// after the last bubble showing it scrolled away, so scrolling back does
/// not download it again; nothing is written to disk. `null`: too large or
/// not loadable — the bubble shows the file button instead.
final talkSharedPhotoProvider = FutureProvider.autoDispose
    .family<AppDocument?, TalkSharedFile>((Ref ref, TalkSharedFile file) async {
      final int? size = file.sizeBytes;
      if (!file.isPhoto || (size != null && size > kMaxInlinePhotoBytes)) {
        return null;
      }
      final link = ref.keepAlive();
      Timer? release;
      ref.onCancel(
        () => release = Timer(const Duration(minutes: 2), link.close),
      );
      ref.onResume(() => release?.cancel());
      ref.onDispose(() => release?.cancel());
      try {
        final AppDocument doc = await ref
            .read(talkServiceProvider)
            .run((api, credential) => api.downloadFile(credential, file));
        return doc.bytes.isEmpty ? null : doc;
      } catch (_) {
        link.close();
        return null;
      }
    }, retry: (_, _) => null);

/// Shared audio ready for the in-chat player: its bytes and its length.
class TalkSharedAudio {
  const TalkSharedAudio({required this.bytes, required this.length});

  final Uint8List bytes;
  final Duration length;
}

/// A shared audio for the in-chat player, in memory only and kept like
/// [talkSharedPhotoProvider]. Loaded as the bubble appears, so it shows its
/// length before it is played, like a messenger. `null`: too large, not
/// loadable, or a format the device cannot play — the bubble shows the file
/// button instead.
final talkSharedAudioProvider = FutureProvider.autoDispose
    .family<TalkSharedAudio?, TalkSharedFile>((
      Ref ref,
      TalkSharedFile file,
    ) async {
      final int? size = file.sizeBytes;
      if (!file.isAudio || (size != null && size > kMaxInMemoryPreviewBytes)) {
        return null;
      }
      final link = ref.keepAlive();
      Timer? release;
      ref.onCancel(
        () => release = Timer(const Duration(minutes: 2), link.close),
      );
      ref.onResume(() => release?.cancel());
      ref.onDispose(() => release?.cancel());
      try {
        final AppDocument doc = await ref
            .read(talkServiceProvider)
            .run((api, credential) => api.downloadFile(credential, file));
        if (doc.bytes.isEmpty) {
          link.close();
          return null;
        }
        final AudioPlayback probe = ref.read(chatAudioPlayerProvider)();
        final Duration length = await probe.probe(doc.bytes);
        return TalkSharedAudio(bytes: doc.bytes, length: length);
      } catch (_) {
        link.close();
        return null;
      }
    }, retry: (_, _) => null);

class TalkChatState {
  const TalkChatState({
    required this.messages,
    this.fromCache = false,
    this.canLoadOlder = true,
    this.lastCommonRead,
    this.lastReadAtOpen,
    this.unreadAtOpen = 0,
  });

  /// Ascending by id.
  final List<TalkMessage> messages;

  /// Talk could not be reached; these are the cached messages.
  final bool fromCache;
  final bool canLoadOlder;

  /// The newest message everyone has read, where Talk tells it.
  final int? lastCommonRead;

  /// Where the unread messages began when the chat was opened, and how many
  /// there were. Kept for the visit although opening marks them read.
  final int? lastReadAtOpen;
  final int unreadAtOpen;

  TalkChatState copyWith({
    List<TalkMessage>? messages,
    bool? fromCache,
    bool? canLoadOlder,
    int? lastCommonRead,
    int? lastReadAtOpen,
    int? unreadAtOpen,
  }) => TalkChatState(
    messages: messages ?? this.messages,
    fromCache: fromCache ?? this.fromCache,
    canLoadOlder: canLoadOlder ?? this.canLoadOlder,
    lastCommonRead: lastCommonRead ?? this.lastCommonRead,
    lastReadAtOpen: lastReadAtOpen ?? this.lastReadAtOpen,
    unreadAtOpen: unreadAtOpen ?? this.unreadAtOpen,
  );
}

/// One open chat (§ 7.3). While anything listens, a long poll keeps it
/// current; leaving the chat cancels the request.
class TalkChatController extends AsyncNotifier<TalkChatState> {
  TalkChatController(this.token);

  final String token;

  bool _active = false;
  Timer? _backoff;
  int? _lastKnown;
  bool _openingNoted = false;

  TalkService get _talk => ref.read(talkServiceProvider);

  @override
  Future<TalkChatState> build() async {
    ref.watch(talkSessionGenerationProvider);
    final Completer<void> stop = Completer<void>();
    _active = true;
    ref.onDispose(() {
      _active = false;
      _backoff?.cancel();
      if (!stop.isCompleted) stop.complete();
    });
    final List<TalkMessage> cached =
        await ref.read(talkLocalStoreProvider).readMessages(token) ??
        const <TalkMessage>[];
    final TalkChatPage page;
    try {
      page = await _talk.run((api, c) => api.messages(c, token));
    } catch (error) {
      final TalkFailure failure = talkFailureOf(error);
      if (cached.isNotEmpty &&
          failure.kind != TalkFailureKind.notConnected &&
          failure.kind != TalkFailureKind.sessionExpired) {
        return TalkChatState(messages: cached, fromCache: true);
      }
      throw failure;
    }
    // The newest page replaces the cache: older cached messages could have
    // been deleted meanwhile without an update reaching this device.
    final List<TalkMessage> messages = mergeChatMessages(
      const <TalkMessage>[],
      page,
    );
    _lastKnown = newestMessageId(messages);
    await ref.read(talkLocalStoreProvider).writeMessages(token, messages);
    unawaited(_markRead());
    unawaited(_poll(stop));
    return TalkChatState(
      messages: messages,
      canLoadOlder: page.messages.length >= 100,
      lastCommonRead: page.lastCommonRead,
    );
  }

  Future<void> _publish(
    List<TalkMessage> messages, {
    bool? canLoadOlder,
    int? lastCommonRead,
  }) async {
    final TalkChatState? current = state.value;
    if (current == null || !_active) return;
    // How far everyone has read only moves forward.
    final int? read =
        lastCommonRead != null &&
            (current.lastCommonRead == null ||
                lastCommonRead > current.lastCommonRead!)
        ? lastCommonRead
        : null;
    state = AsyncData<TalkChatState>(
      current.copyWith(
        messages: messages,
        canLoadOlder: canLoadOlder,
        lastCommonRead: read,
      ),
    );
    await ref.read(talkLocalStoreProvider).writeMessages(token, messages);
  }

  Future<void> _apply(TalkChatPage page) async {
    final TalkChatState? current = state.value;
    if (current == null) return;
    final List<TalkMessage> merged = mergeChatMessages(current.messages, page);
    final int? newest = newestMessageId(merged);
    if (newest != null && (_lastKnown == null || newest > _lastKnown!)) {
      _lastKnown = newest;
    }
    await _publish(merged, lastCommonRead: page.lastCommonRead);
  }

  /// Notes, once per visit, where the unread messages began — before the
  /// read marker moves past them.
  Future<void> _noteOpening() async {
    if (_openingNoted) return;
    _openingNoted = true;
    final TalkRoom? room;
    try {
      room = (await ref.read(
        talkRoomsControllerProvider.future,
      )).rooms.where((TalkRoom r) => r.token == token).firstOrNull;
    } catch (_) {
      return;
    }
    if (room == null || room.unreadMessages <= 0 || !_active) return;
    // Called from build: wait for the first state to be there.
    final TalkChatState current = state.value ?? await future;
    if (!_active) return;
    state = AsyncData<TalkChatState>(
      current.copyWith(
        lastReadAtOpen: room.lastReadMessage,
        unreadAtOpen: room.unreadMessages,
      ),
    );
  }

  Future<void> _markRead() async {
    final int? newest = _lastKnown;
    if (newest == null) return;
    try {
      await _noteOpening();
      final TalkCapabilities caps = await ref.read(
        talkCapabilitiesProvider.future,
      );
      if (!caps.canSetReadMarker || !_active) return;
      await _talk.run((api, c) => api.setReadMarker(c, token, newest));
      if (_active) {
        ref.read(talkRoomsControllerProvider.notifier).markRead(token, newest);
      }
    } catch (_) {
      // The read marker is a convenience; the chat stays usable without it.
    }
  }

  Future<void> _poll(Completer<void> stop) async {
    int failures = 0;
    while (_active && !stop.isCompleted) {
      try {
        final TalkChatPage page = await _talk.run(
          (api, c) => api.messages(
            c,
            token,
            lastKnownMessageId: _lastKnown,
            lookIntoFuture: true,
            canceled: stop.future,
          ),
        );
        if (!_active) return;
        failures = 0;
        if (page.messages.isNotEmpty ||
            page.updates.isNotEmpty ||
            page.lastCommonRead != null) {
          await _apply(page);
          if (page.lastGiven != null &&
              (_lastKnown == null || page.lastGiven! > _lastKnown!)) {
            _lastKnown = page.lastGiven;
          }
          unawaited(_markRead());
        }
      } catch (error) {
        if (!_active) return;
        final TalkFailure failure = talkFailureOf(error);
        if (failure.kind == TalkFailureKind.notConnected ||
            failure.kind == TalkFailureKind.sessionExpired ||
            failure.kind == TalkFailureKind.notFound ||
            failure.kind == TalkFailureKind.permissionDenied) {
          return;
        }
        failures++;
        await _sleep(Duration(seconds: (5 * failures).clamp(5, 60)), stop);
      }
    }
  }

  Future<void> _sleep(Duration duration, Completer<void> stop) {
    final Completer<void> done = Completer<void>();
    _backoff?.cancel();
    _backoff = Timer(duration, () {
      if (!done.isCompleted) done.complete();
    });
    unawaited(
      stop.future.then((_) {
        _backoff?.cancel();
        if (!done.isCompleted) done.complete();
      }),
    );
    return done.future;
  }

  Future<void> loadOlder() async {
    final TalkChatState? current = state.value;
    final int? oldest = current == null
        ? null
        : oldestMessageId(current.messages);
    if (current == null || oldest == null || !current.canLoadOlder) return;
    final TalkChatPage page = await _talk.run(
      (api, c) => api.messages(c, token, lastKnownMessageId: oldest),
    );
    final List<TalkMessage> merged = mergeChatMessages(current.messages, page);
    await _publish(merged, canLoadOlder: page.messages.length >= 100);
  }

  /// [silent] sends without notifications, where Talk offers it.
  Future<void> send(String text, {int? replyTo, bool silent = false}) async {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final TalkCapabilities caps = await ref.read(
      talkCapabilitiesProvider.future,
    );
    if (trimmed.length > caps.chatMaxLength) {
      throw const TalkFailure(TalkFailureKind.tooLarge);
    }
    if (silent && !caps.canSendSilently) {
      throw const TalkFailure(TalkFailureKind.featureUnavailable);
    }
    final TalkMessage sent = await _talk.run(
      (api, c) => api.send(
        c,
        token,
        trimmed,
        replyTo: replyTo,
        referenceId: newTalkReferenceId(),
        silent: silent,
      ),
    );
    await _apply(TalkChatPage(messages: <TalkMessage>[sent]));
  }

  Future<void> edit(int messageId, String text) async {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final TalkMessage edited = await _talk.run(
      (api, c) => api.edit(c, token, messageId, trimmed),
    );
    final TalkChatState? current = state.value;
    if (current == null) return;
    await _publish(replaceChatMessage(current.messages, edited));
  }

  Future<void> delete(int messageId) async {
    await _talk.run((api, c) => api.delete(c, token, messageId));
    final TalkChatState? current = state.value;
    if (current == null) return;
    await _publish(<TalkMessage>[
      for (final TalkMessage m in current.messages)
        m.id == messageId ? _deleted(m) : m,
    ]);
  }

  Future<void> react(
    int messageId,
    String reaction, {
    required bool add,
  }) async {
    await _talk.run(
      (api, c) => api.react(c, token, messageId, reaction, add: add),
    );
    final TalkChatState? current = state.value;
    if (current == null) return;
    await _publish(<TalkMessage>[
      for (final TalkMessage m in current.messages)
        m.id == messageId ? _reacted(m, reaction, add: add) : m,
    ]);
  }

  Future<void> _needsReminders() async {
    final TalkCapabilities caps = await ref.read(
      talkCapabilitiesProvider.future,
    );
    if (!caps.canRemind) {
      throw const TalkFailure(TalkFailureKind.featureUnavailable);
    }
  }

  /// The reminder set for [messageId], or `null`.
  Future<DateTime?> reminder(int messageId) async {
    await _needsReminders();
    return _talk.run((api, c) => api.reminder(c, token, messageId));
  }

  /// Talk notifies this account about the message at [at] — through the
  /// Nextcloud notifications every Talk client shows.
  Future<void> setReminder(int messageId, DateTime at) async {
    await _needsReminders();
    await _talk.run((api, c) => api.setReminder(c, token, messageId, at));
  }

  Future<void> deleteReminder(int messageId) async {
    await _needsReminders();
    await _talk.run((api, c) => api.deleteReminder(c, token, messageId));
  }

  Future<Map<String, List<TalkReactor>>> reactionDetails(int messageId) =>
      _talk.run((api, c) => api.reactionDetails(c, token, messageId));

  Future<List<TalkUserSuggestion>> mentionSuggestions(String search) =>
      _talk.run((api, c) => api.mentionSuggestions(c, token, search));

  /// Shares [file] in the chat; [voice] marks a recording as a voice
  /// message where the server knows them (otherwise it is a plain file).
  Future<void> shareFile(TalkUploadFile file, {bool voice = false}) async {
    final TalkCapabilities caps = await ref.read(
      talkCapabilitiesProvider.future,
    );
    if (!caps.canShareFiles) {
      throw const TalkFailure(TalkFailureKind.featureUnavailable);
    }
    await _talk.run(
      (api, c) => api.shareFile(
        c,
        token,
        file,
        folder: caps.attachmentsFolder,
        voiceMessage: voice && caps.has('voice-message-sharing'),
      ),
    );
  }

  /// Starts a poll; it reaches the chat as a message of its own.
  Future<TalkPoll> createPoll({
    required String question,
    required List<String> options,
    required bool hiddenResults,
    required bool multipleChoice,
  }) async {
    final TalkCapabilities caps = await ref.read(
      talkCapabilitiesProvider.future,
    );
    if (!caps.has('talk-polls')) {
      throw const TalkFailure(TalkFailureKind.featureUnavailable);
    }
    return _talk.run(
      (api, c) => api.createPoll(
        c,
        token,
        question: question,
        options: options,
        hiddenResults: hiddenResults,
        multipleChoice: multipleChoice,
      ),
    );
  }

  Future<TalkPoll> loadPoll(int id) =>
      _talk.run((api, c) => api.poll(c, token, id));

  Future<TalkPoll> vote(int id, List<int> optionIds) =>
      _talk.run((api, c) => api.votePoll(c, token, id, optionIds));

  Future<TalkPoll> closePoll(int id) =>
      _talk.run((api, c) => api.closePoll(c, token, id));

  Future<AppDocument> download(TalkSharedFile file) =>
      _talk.run((api, c) => api.downloadFile(c, file));

  static TalkMessage _copy(
    TalkMessage m, {
    String? text,
    TalkMessageKind? kind,
    Map<String, int>? reactions,
    Set<String>? ownReactions,
    bool dropFile = false,
  }) => TalkMessage(
    id: m.id,
    actorId: m.actorId,
    authorName: m.authorName,
    timestamp: m.timestamp,
    text: text ?? m.text,
    kind: kind ?? m.kind,
    isOwn: m.isOwn,
    isReplyable: m.isReplyable && kind == null,
    edited: m.edited,
    editedAt: m.editedAt,
    editedBy: m.editedBy,
    expiresAt: m.expiresAt,
    parent: m.parent,
    file: dropFile ? null : m.file,
    poll: dropFile ? null : m.poll,
    reactions: reactions ?? m.reactions,
    ownReactions: ownReactions ?? m.ownReactions,
    mentionsSelf: m.mentionsSelf,
  );

  static TalkMessage _deleted(TalkMessage m) => _copy(
    m,
    text: '',
    kind: TalkMessageKind.deleted,
    reactions: const <String, int>{},
    ownReactions: const <String>{},
    dropFile: true,
  );

  static TalkMessage _reacted(
    TalkMessage m,
    String reaction, {
    required bool add,
  }) {
    final bool had = m.ownReactions.contains(reaction);
    if (had == add) return m;
    final Map<String, int> counts = <String, int>{...m.reactions};
    final int next = (counts[reaction] ?? 0) + (add ? 1 : -1);
    if (next <= 0) {
      counts.remove(reaction);
    } else {
      counts[reaction] = next;
    }
    return _copy(
      m,
      reactions: counts,
      ownReactions:
          add
                ? <String>{...m.ownReactions, reaction}
                : <String>{...m.ownReactions}
            ..remove(reaction),
    );
  }
}

final talkChatControllerProvider = AsyncNotifierProvider.autoDispose
    .family<TalkChatController, TalkChatState, String>(
      TalkChatController.new,
      retry: (_, _) => null,
    );
