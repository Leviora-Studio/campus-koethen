// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/documents/app_document.dart';
import '../../../core/media/memory_audio_player.dart';
import '../data/talk_http_client.dart';
import '../domain/chat_history_sync.dart';
import '../domain/chat_timeline.dart';
import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
import '../domain/talk_photo_store.dart';
import '../domain/talk_poll.dart';
import '../domain/talk_room.dart';
import 'community_controllers.dart';
import 'community_providers.dart';
import 'talk_chat_memory.dart';
import 'talk_message_search.dart';

/// Photos larger than this are shown as a file, not inline.
const int kMaxInlinePhotoBytes = 15 * 1024 * 1024;

/// Downloaded photos and audio of the chats, in memory, for the whole Talk
/// session: a chat opened again shows its pictures in the first frame.
/// Photos are also kept on the device, encrypted, by [TalkPhotoStore]. The
/// least recently shown go first once [budgetBytes] is reached.
class TalkMediaMemory {
  TalkMediaMemory({this.budgetBytes = 128 * 1024 * 1024});

  final int budgetBytes;
  final Map<TalkSharedFile, (Object, int)> _entries =
      <TalkSharedFile, (Object, int)>{};
  int _bytes = 0;

  /// The kept value for [file], marked as just used; `null` if none.
  T? get<T extends Object>(TalkSharedFile file) {
    final (Object, int)? entry = _entries.remove(file);
    if (entry == null) return null;
    _entries[file] = entry;
    final Object value = entry.$1;
    return value is T ? value : null;
  }

  void put(TalkSharedFile file, Object value, int bytes) {
    if (bytes > budgetBytes) return;
    final (Object, int)? old = _entries.remove(file);
    if (old != null) _bytes -= old.$2;
    _entries[file] = (value, bytes);
    _bytes += bytes;
    while (_bytes > budgetBytes && _entries.isNotEmpty) {
      final TalkSharedFile oldest = _entries.keys.first;
      _bytes -= _entries.remove(oldest)!.$2;
    }
  }
}

final Provider<TalkMediaMemory> talkMediaMemoryProvider =
    Provider<TalkMediaMemory>((Ref ref) {
      ref.watch(talkSessionGenerationProvider);
      return TalkMediaMemory();
    });

/// A shared photo for the inline view, from [TalkMediaMemory] when it was
/// shown before in this session — then synchronously, so the bubble has
/// its picture in the first frame — else from the encrypted
/// [TalkPhotoStore], and only then from Talk. `null`: too large or not
/// loadable — the bubble shows the file button instead.
final talkSharedPhotoProvider = FutureProvider.autoDispose
    .family<AppDocument?, TalkSharedFile>((Ref ref, TalkSharedFile file) {
      final int? size = file.sizeBytes;
      if (!file.isPhoto || (size != null && size > kMaxInlinePhotoBytes)) {
        return null;
      }
      final TalkMediaMemory memory = ref.watch(talkMediaMemoryProvider);
      final AppDocument? known = memory.get<AppDocument>(file);
      if (known != null) return known;
      return _downloadPhoto(ref, file, memory);
    }, retry: (_, _) => null);

Future<AppDocument?> _downloadPhoto(
  Ref ref,
  TalkSharedFile file,
  TalkMediaMemory memory,
) async {
  final TalkPhotoStore store = ref.read(talkPhotoStoreProvider);
  final Uint8List? kept = await store.read(file);
  if (kept != null && kept.isNotEmpty) {
    final AppDocument doc = AppDocument(
      filename: file.name,
      mediaType: file.mediaType ?? 'application/octet-stream',
      bytes: kept,
    );
    memory.put(file, doc, kept.length);
    return doc;
  }
  try {
    final AppDocument doc = await ref
        .read(talkServiceProvider)
        .run((api, credential) => api.downloadFile(credential, file));
    if (doc.bytes.isEmpty) return null;
    memory.put(file, doc, doc.bytes.length);
    unawaited(store.write(file, doc.bytes));
    return doc;
  } catch (_) {
    return null;
  }
}

/// Shared audio ready for the in-chat player: its bytes and its length.
class TalkSharedAudio {
  const TalkSharedAudio({required this.bytes, required this.length});

  final Uint8List bytes;
  final Duration length;
}

/// A shared audio for the in-chat player, in memory only and kept in
/// [TalkMediaMemory] like [talkSharedPhotoProvider]. Loaded as the bubble appears, so it shows its
/// length before it is played, like a messenger. `null`: too large, not
/// loadable, or a format the device cannot play — the bubble shows the file
/// button instead.
final talkSharedAudioProvider = FutureProvider.autoDispose
    .family<TalkSharedAudio?, TalkSharedFile>((Ref ref, TalkSharedFile file) {
      final int? size = file.sizeBytes;
      if (!file.isAudio || (size != null && size > kMaxInMemoryPreviewBytes)) {
        return null;
      }
      final TalkMediaMemory memory = ref.watch(talkMediaMemoryProvider);
      final TalkSharedAudio? known = memory.get<TalkSharedAudio>(file);
      if (known != null) return known;
      return _downloadAudio(ref, file, memory);
    }, retry: (_, _) => null);

Future<TalkSharedAudio?> _downloadAudio(
  Ref ref,
  TalkSharedFile file,
  TalkMediaMemory memory,
) async {
  try {
    final AppDocument doc = await ref
        .read(talkServiceProvider)
        .run((api, credential) => api.downloadFile(credential, file));
    if (doc.bytes.isEmpty) return null;
    final AudioPlayback probe = ref.read(chatAudioPlayerProvider)();
    final Duration length = await probe.probe(doc.bytes);
    final TalkSharedAudio audio = TalkSharedAudio(
      bytes: doc.bytes,
      length: length,
    );
    memory.put(file, audio, doc.bytes.length);
    return audio;
  } catch (_) {
    return null;
  }
}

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
  bool _loadingOlder = false;
  Timer? _backoff;
  int? _lastKnown;
  bool _openingNoted = false;

  TalkService get _talk => ref.read(talkServiceProvider);

  @override
  FutureOr<TalkChatState> build() {
    ref.watch(talkSessionGenerationProvider);
    final Completer<void> stop = Completer<void>();
    final Set<String> openChats = ref.read(openTalkChatsProvider);
    openChats.add(token);
    _active = true;
    ref.onDispose(() {
      _active = false;
      openChats.remove(token);
      _backoff?.cancel();
      if (!stop.isCompleted) stop.complete();
    });
    // Opened before in this session: shown in the same frame, no loading
    // step at all, and brought up to date behind it.
    final TalkChatMemo? seen = ref.read(talkChatMemoryProvider)[token];
    final List<TalkMessage> remembered = withoutExpired(
      seen?.messages ?? const <TalkMessage>[],
      DateTime.now(),
    );
    if (remembered.isNotEmpty) {
      unawaited(_refresh(stop));
      return TalkChatState(
        messages: remembered,
        canLoadOlder: !(seen?.complete ?? false),
        lastCommonRead: seen?.lastCommonRead,
      );
    }
    return _open(stop);
  }

  ChatPageFetch get _fetch => talkPageFetch(ref, token);

  /// First open in this session: the encrypted cache if it holds the chat
  /// (refreshed behind it), else Talk itself.
  Future<TalkChatState> _open(Completer<void> stop) async {
    final TalkLocalStore store = ref.read(talkLocalStoreProvider);
    final List<TalkMessage> cached = withoutExpired(
      await store.readMessages(token) ?? const <TalkMessage>[],
      DateTime.now(),
    );
    if (cached.isNotEmpty) {
      final int? read = await store.readCommonRead(token);
      final bool complete = await store.readHistoryComplete(token);
      final TalkChatState opened = TalkChatState(
        messages: cached,
        canLoadOlder: !complete,
        lastCommonRead: read,
      );
      if (!_active) return opened;
      _remember(opened);
      unawaited(_refresh(stop));
      return opened;
    }
    final ChatHistory history = await syncChatHistory(
      _fetch,
      known: const <TalkMessage>[],
      knownComplete: false,
    );
    final TalkChatState opened = _accept(
      history,
      const TalkChatState(messages: <TalkMessage>[]),
    );
    if (!_active) return opened;
    await _store(opened);
    if (!_active) return opened;
    _follow(stop);
    return opened;
  }

  /// Brings what is already shown up to date with Talk's newest messages,
  /// joined to the kept history (see [syncChatHistory]). A failure keeps
  /// the messages on screen and marks them as cached — except a refused
  /// session, which is shown, because nothing can be refreshed until the
  /// person signs in again.
  Future<void> _refresh(Completer<void> stop) async {
    final TalkChatState shown;
    try {
      // Called from build: the first state has to be there first.
      shown = await future;
    } catch (_) {
      return;
    }
    final ChatHistory history;
    try {
      history = await syncChatHistory(
        _fetch,
        known: shown.messages,
        knownComplete: !shown.canLoadOlder,
        knownCommonRead: shown.lastCommonRead,
      );
    } catch (error) {
      if (!_active) return;
      final TalkFailure failure = talkFailureOf(error);
      if (failure.kind == TalkFailureKind.notConnected ||
          failure.kind == TalkFailureKind.sessionExpired) {
        state = AsyncError<TalkChatState>(failure, StackTrace.current);
        return;
      }
      final TalkChatState? current = state.value;
      if (current != null) {
        state = AsyncData<TalkChatState>(current.copyWith(fromCache: true));
      }
      return;
    }
    if (!_active) return;
    // Preserve older pages loaded via `loadOlder()` and messages sent while
    // `_refresh()` was in flight whenever `history` joined onto `shown`.
    final TalkChatState current =
        state.value ?? const TalkChatState(messages: <TalkMessage>[]);
    final TalkChatState next = _mergeRefresh(history, shown, current);
    state = AsyncData<TalkChatState>(next);
    await _store(next);
    if (!_active) return;
    _follow(stop);
  }

  TalkChatState _mergeRefresh(
    ChatHistory history,
    TalkChatState shown,
    TalkChatState current,
  ) {
    final TalkChatState accepted = _accept(history, current);
    if (current.messages.isEmpty || accepted.messages.isEmpty) return accepted;
    final int? historyOldest = oldestMessageId(accepted.messages);
    final int? historyNewest = newestMessageId(accepted.messages);
    final int? shownOldest = oldestMessageId(shown.messages);
    final int? clearedBefore = history.clearedBefore;
    // Only messages strictly older than `shownOldest` (loaded concurrently via
    // `loadOlder()`) may be kept from `current` — never messages that were
    // already in `shown` and removed by `history_cleared` or deletions.
    final bool canKeepOlder =
        history.joinedKnown &&
        historyOldest != null &&
        shownOldest != null &&
        historyOldest <= shownOldest;
    bool keepOlder(TalkMessage m) =>
        canKeepOlder &&
        m.id < shownOldest &&
        m.id < historyOldest &&
        (clearedBefore == null || m.id >= clearedBefore);
    final List<TalkMessage> preserved = <TalkMessage>[
      for (final TalkMessage m in current.messages)
        if (keepOlder(m) || (historyNewest != null && m.id > historyNewest)) m,
    ];
    if (preserved.isEmpty) return accepted;
    final List<TalkMessage> merged = withoutExpired(
      mergeChatMessages(accepted.messages, TalkChatPage(messages: preserved)),
      DateTime.now(),
    );
    final bool keptOlderPrefix = current.messages.any(keepOlder);
    return accepted.copyWith(
      messages: merged,
      canLoadOlder: keptOlderPrefix
          ? accepted.canLoadOlder && current.canLoadOlder
          : accepted.canLoadOlder,
    );
  }

  /// The chat as [history] has it; the caller stores it.
  TalkChatState _accept(ChatHistory history, TalkChatState shown) {
    _lastKnown = newestMessageId(history.messages);
    final List<TalkMessage> messages = withoutExpired(
      history.messages,
      DateTime.now(),
    );
    // Talk leaves it out where nothing changed; the last seen still holds.
    final int? read = history.lastCommonRead ?? shown.lastCommonRead;
    return TalkChatState(
      messages: messages,
      canLoadOlder: !history.complete,
      lastCommonRead: read,
      lastReadAtOpen: shown.lastReadAtOpen,
      unreadAtOpen: shown.unreadAtOpen,
    );
  }

  /// Marks the chat read and keeps it current from now on.
  void _follow(Completer<void> stop) {
    unawaited(_markRead());
    unawaited(_poll(stop));
  }

  void _remember(TalkChatState chat) =>
      ref.read(talkChatMemoryProvider)[token] = TalkChatMemo(
        messages: chat.messages,
        lastCommonRead: chat.lastCommonRead,
        complete: !chat.canLoadOlder,
      );

  /// Keeps the chat in memory and in the encrypted cache.
  Future<void> _store(TalkChatState chat) async {
    _remember(chat);
    ref.read(talkSearchIndexProvider).invalidate(token);
    final TalkLocalStore store = ref.read(talkLocalStoreProvider);
    await store.writeMessages(
      token,
      chat.messages,
      historyComplete: !chat.canLoadOlder,
    );
    if (chat.lastCommonRead case final int read) {
      await store.writeCommonRead(token, read);
    }
  }

  Future<void> _publish(
    List<TalkMessage> shown, {
    bool? canLoadOlder,
    int? lastCommonRead,
  }) async {
    final List<TalkMessage> messages = withoutExpired(shown, DateTime.now());
    final TalkChatState? current = state.value;
    if (current == null || !_active) return;
    // How far everyone has read only moves forward.
    final int? read =
        lastCommonRead != null &&
            (current.lastCommonRead == null ||
                lastCommonRead > current.lastCommonRead!)
        ? lastCommonRead
        : null;
    final TalkChatState next = current.copyWith(
      messages: messages,
      canLoadOlder: canLoadOlder,
      lastCommonRead: read,
    );
    state = AsyncData<TalkChatState>(next);
    await _store(next);
  }

  /// Takes a page of the poll into the chat.
  ///
  /// Only Talk's pages move where the poll continues: they hold every
  /// message after it. The chat itself may hold a newer one that was not
  /// polled — an own message just sent — and continuing after that would
  /// skip whatever someone else wrote just before it.
  Future<void> _apply(TalkChatPage page) async {
    final TalkChatState? current = state.value;
    if (current == null) return;
    final int? newest = newestMessageId(page.messages);
    if (newest != null && (_lastKnown == null || newest > _lastKnown!)) {
      _lastKnown = newest;
    }
    await _publish(
      mergeChatMessages(current.messages, page),
      lastCommonRead: page.lastCommonRead,
    );
  }

  /// Notes, once per visit, where the unread messages began — before the
  /// read marker moves past them.
  Future<void> _noteOpening() async {
    if (_openingNoted) return;
    _openingNoted = true;
    final TalkRoom? room;
    try {
      room = (await ref.read(talkRoomsControllerProvider.future)).rooms
          .where((TalkRoom r) => r.token == token)
          .firstOrNull;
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
    // One listener on [stop] for the whole loop. Each request and pause gets
    // its own cancellation, ended from here: a callback added to [stop] every
    // round would pile up for as long as the chat stays open.
    Completer<void>? running;
    unawaited(
      stop.future.then((_) {
        final Completer<void>? current = running;
        if (current != null && !current.isCompleted) current.complete();
      }),
    );
    Future<void> nextCancellation() {
      final Completer<void> next = running = Completer<void>();
      if (stop.isCompleted) next.complete();
      return next.future;
    }

    int failures = 0;
    while (_active && !stop.isCompleted) {
      try {
        final Future<void> canceled = nextCancellation();
        final TalkChatPage page = await _talk.run(
          (api, c) => api.messages(
            c,
            token,
            lastKnownMessageId: _lastKnown,
            lookIntoFuture: true,
            canceled: canceled,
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
        await _sleep(
          Duration(seconds: (5 * failures).clamp(5, 60)),
          nextCancellation(),
        );
      }
    }
  }

  Future<void> _sleep(Duration duration, Future<void> canceled) {
    final Completer<void> done = Completer<void>();
    _backoff?.cancel();
    _backoff = Timer(duration, () {
      if (!done.isCompleted) done.complete();
    });
    unawaited(
      canceled.then((_) {
        _backoff?.cancel();
        if (!done.isCompleted) done.complete();
      }),
    );
    return done.future;
  }

  Future<void> loadOlder() async {
    if (_loadingOlder || !_active) return;
    final TalkChatState? current = state.value;
    final int? oldest = current == null
        ? null
        : oldestMessageId(current.messages);
    if (current == null || oldest == null || !current.canLoadOlder) return;
    _loadingOlder = true;
    try {
      final ChatHistory older = await loadOlderChatHistory(
        _fetch,
        known: <TalkMessage>[
          for (final TalkMessage m in current.messages)
            if (m.id == oldest) m,
        ],
        maxPages: 1,
        pageSize: kChatFirstPageSize,
      );
      if (!_active) return;
      // The poll may have brought newer messages meanwhile. A reload that
      // replaced the chat with Talk's newest page leaves this page apart from
      // it: joined, the messages in between would be missing unnoticed.
      final TalkChatState? latest = state.value;
      if (latest == null || oldestMessageId(latest.messages) != oldest) return;
      final List<TalkMessage> merged = mergeChatMessages(
        latest.messages,
        TalkChatPage(messages: older.messages),
      );
      await _publish(merged, canLoadOlder: !older.complete);
    } finally {
      _loadingOlder = false;
    }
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
    // Shown at once. The poll brings it again in its place: it must not
    // continue after it, see [_apply].
    if (!_active) return;
    final TalkChatState? current = state.value;
    if (current == null) return;
    await _publish(
      mergeChatMessages(
        current.messages,
        TalkChatPage(messages: <TalkMessage>[sent]),
      ),
    );
  }

  Future<void> edit(int messageId, String text) async {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final TalkMessage edited = await _talk.run(
      (api, c) => api.edit(c, token, messageId, trimmed),
    );
    if (!_active) return;
    final TalkChatState? current = state.value;
    if (current == null) return;
    await _publish(replaceChatMessage(current.messages, edited));
  }

  Future<void> delete(int messageId) async {
    await _talk.run((api, c) => api.delete(c, token, messageId));
    if (!_active) return;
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
    if (!_active) return;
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
