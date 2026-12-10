// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/memory_audio_player.dart';
import '../../../core/prefs/settings_controller.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import '../data/community_catalog_repository.dart';
import '../data/group_picture.dart';
import '../data/photo_location.dart';
import '../data/talk_attachment_picker.dart';
import '../data/voice_recorder.dart';
import '../domain/community_directory.dart';
import '../domain/community_flags.dart';
import '../domain/community_folders.dart';
import '../domain/community_guidelines.dart';
import '../domain/community_tags.dart';
import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_local_store.dart';
import '../domain/talk_message.dart';
import '../domain/talk_permissions.dart';
import '../domain/talk_room.dart';
import '../domain/talk_tags.dart';
import 'community_providers.dart';
import 'talk_chat_memory.dart';
import 'talk_message_search.dart';

/// What the instance supports; checked before any feature is offered.
final FutureProvider<TalkCapabilities> talkCapabilitiesProvider =
    FutureProvider<TalkCapabilities>((Ref ref) async {
      ref.watch(talkSessionGenerationProvider);
      final TalkCapabilities caps = await ref
          .read(talkServiceProvider)
          .run((api, credential) => api.capabilities(credential));
      if (!caps.isAvailable) {
        throw const TalkFailure(TalkFailureKind.featureUnavailable);
      }
      return caps;
    }, retry: (_, _) => null);

/// A group's custom picture, in memory only and keyed by its version, so a
/// new picture is fetched once and nothing is written to disk. `null` shows
/// the generated icon: no custom picture, an emoji (SVG) picture, or a
/// failed load.
final talkAvatarProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({String token, String version})>((
      Ref ref,
      ({String token, String version}) key,
    ) async {
      ref.watch(talkSessionGenerationProvider);
      try {
        final Uint8List? bytes = await ref
            .read(talkServiceProvider)
            .run((api, credential) => api.avatar(credential, key.token));
        ref.keepAlive();
        return bytes;
      } catch (_) {
        return null;
      }
    }, retry: (_, _) => null);

/// The members of a group, for its info screen; fetched while shown.
final talkParticipantsProvider = FutureProvider.autoDispose
    .family<List<TalkParticipant>, String>((Ref ref, String token) {
      ref.watch(talkSessionGenerationProvider);
      return ref
          .read(talkServiceProvider)
          .run((api, credential) => api.participants(credential, token));
    }, retry: (_, _) => null);

/// System photo picker for group pictures; replaced in tests.
final Provider<GroupPicturePicker> groupPicturePickerProvider =
    Provider<GroupPicturePicker>((Ref ref) => const SystemGroupPicturePicker());

/// Reads and removes the location of chosen photos; replaced in tests.
final Provider<PhotoLocationTool> photoLocationToolProvider =
    Provider<PhotoLocationTool>((Ref ref) => const PlatformPhotoLocationTool());

/// The microphone for voice messages; replaced in tests.
final Provider<VoiceRecorder> voiceRecorderProvider = Provider<VoiceRecorder>(
  (Ref ref) => const PlatformVoiceRecorder(),
);

/// Makes a player for one voice message; replaced in tests.
final Provider<AudioPlayback Function()> chatAudioPlayerProvider =
    Provider<AudioPlayback Function()>(
      (Ref ref) =>
          () => MemoryAudioPlayer(
            sessionId:
                'chat-${DateTime.now().microsecondsSinceEpoch}-'
                '${Random().nextInt(1 << 32)}',
          ),
    );

/// System photo and file pickers for chat attachments; replaced in tests.
final Provider<TalkAttachmentPicker> talkAttachmentPickerProvider =
    Provider<TalkAttachmentPicker>(
      (Ref ref) => const SystemTalkAttachmentPicker(),
    );

/// Valid locations and categories, for the create and edit forms.
final FutureProvider<CommunityVocabulary> communityVocabularyProvider =
    FutureProvider<CommunityVocabulary>(
      (Ref ref) => ref.watch(communityCatalogRepositoryProvider).vocabulary(),
      retry: (_, _) => null,
    );

/// The vocabulary of the create form: locations required, categories
/// optional (see [CommunityCatalogRepository.creationVocabulary]).
final FutureProvider<CommunityVocabulary> communityCreationVocabularyProvider =
    FutureProvider<CommunityVocabulary>(
      (Ref ref) =>
          ref.watch(communityCatalogRepositoryProvider).creationVocabulary(),
      retry: (_, _) => null,
    );

/// The published guidelines for one locale, or null for the built-in text.
final communityGuidelinesProvider = FutureProvider.autoDispose
    .family<CommunityGuidelines?, String>(
      (Ref ref, String locale) =>
          ref.watch(communityCatalogRepositoryProvider).guidelines(locale),
    );

// --------------------------------------------------------------------------
// My chats
// --------------------------------------------------------------------------

class TalkRoomsState {
  const TalkRoomsState({required this.rooms, this.fromCache = false});

  final List<TalkRoom> rooms;

  /// Talk could not be reached; these are the last rooms seen.
  final bool fromCache;
}

bool _mayUseCache(TalkFailure failure) => switch (failure.kind) {
  TalkFailureKind.notConnected ||
  TalkFailureKind.sessionExpired ||
  TalkFailureKind.secureStorageUnavailable => false,
  _ => true,
};

/// How often the open chat list asks Talk for news. An open chat has its
/// own long poll; without a push service, this keeps the other chats current.
const Duration kTalkRoomsLiveInterval = Duration(seconds: 5);

/// How often the rest of the app does, for unread counts elsewhere.
const Duration kTalkRoomsBackgroundInterval = Duration(seconds: 30);

class TalkRoomsController extends AsyncNotifier<TalkRoomsState> {
  bool _syncing = false;

  /// Whether chats are being got ready now, and the newest list to get ready
  /// after that round: the list is asked for every few seconds, and on a
  /// slow network rounds would otherwise pile up.
  bool _preparing = false;
  ({Ref ref, List<TalkRoom> rooms})? _nextPreparation;

  void _keepChatsReady(List<TalkRoom> rooms) {
    _nextPreparation = (ref: ref, rooms: rooms);
    if (_preparing) return;
    _preparing = true;
    unawaited(() async {
      try {
        for (
          ({Ref ref, List<TalkRoom> rooms})? next = _nextPreparation;
          next != null;
          next = _nextPreparation
        ) {
          _nextPreparation = null;
          await keepTalkChatsReady(next.ref, next.rooms);
        }
      } finally {
        _preparing = false;
      }
    }());
  }

  @override
  Future<TalkRoomsState> build() async {
    ref.watch(talkSessionGenerationProvider);
    try {
      final List<TalkRoom> rooms = await ref
          .read(talkServiceProvider)
          .run((api, credential) => api.rooms(credential));
      await ref.read(talkLocalStoreProvider).writeRooms(rooms);
      _keepChatsReady(rooms);
      return TalkRoomsState(rooms: List<TalkRoom>.unmodifiable(rooms));
    } catch (error) {
      final TalkFailure failure = talkFailureOf(error);
      if (_mayUseCache(failure)) {
        final List<TalkRoom>? cached = await ref
            .read(talkLocalStoreProvider)
            .readRooms();
        if (cached != null) {
          return TalkRoomsState(rooms: cached, fromCache: true);
        }
      }
      throw failure;
    }
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  /// Empties the list before another Talk session begins, see
  /// `TalkAccountController`.
  void forgetSession() {
    state = const AsyncData<TalkRoomsState>(
      TalkRoomsState(rooms: <TalkRoom>[]),
    );
  }

  /// Asks Talk for the list again in place: no loading state, and a failure
  /// leaves what is shown untouched. Overlapping calls are dropped.
  Future<void> sync() async {
    if (_syncing || state.isLoading || !state.hasValue) return;
    _syncing = true;
    final int generation = ref.read(talkSessionGenerationProvider);
    try {
      final List<TalkRoom> rooms = await ref
          .read(talkServiceProvider)
          .run((api, credential) => api.rooms(credential));
      if (!ref.mounted ||
          ref.read(talkSessionGenerationProvider) != generation ||
          state.isLoading) {
        return;
      }
      state = AsyncData<TalkRoomsState>(
        TalkRoomsState(rooms: List<TalkRoom>.unmodifiable(rooms)),
      );
      await ref.read(talkLocalStoreProvider).writeRooms(rooms);
      _keepChatsReady(rooms);
    } catch (_) {
      // The next round tries again; a pull-to-refresh shows the failure.
    } finally {
      _syncing = false;
    }
  }

  /// Takes over a chat as Talk answered it (e.g. with new tags).
  Future<void> replaceRoom(TalkRoom room) => _replace(room.token, (_) => room);

  Future<void> _replace(
    String token,
    TalkRoom Function(TalkRoom) change,
  ) async {
    final TalkRoomsState? current = state.value;
    if (current == null) return;
    final List<TalkRoom> rooms = List<TalkRoom>.unmodifiable(<TalkRoom>[
      for (final TalkRoom r in current.rooms) r.token == token ? change(r) : r,
    ]);
    state = AsyncData<TalkRoomsState>(
      TalkRoomsState(rooms: rooms, fromCache: current.fromCache),
    );
    await ref.read(talkLocalStoreProvider).writeRooms(rooms);
  }

  Future<void> leave(String token) async {
    await ref
        .read(talkServiceProvider)
        .run((api, credential) => api.leave(credential, token));
    await _forget(token);
  }

  /// Deletes the group for every member; only offered when Talk allows it.
  Future<void> delete(String token) async {
    await ref
        .read(talkServiceProvider)
        .run((api, credential) => api.deleteRoom(credential, token));
    await _forget(token);
  }

  /// Opens the one-to-one chat with [userId] and puts it into the list.
  Future<TalkRoom> startDirectChat(String userId) async {
    final TalkRoom room = await ref
        .read(talkServiceProvider)
        .run((api, credential) => api.createOneToOne(credential, userId));
    final TalkRoomsState? current = state.value;
    if (current == null) {
      // No list yet: one room is not the list, and writing it would replace
      // every cached chat. The list asked for now already holds this one.
      ref.invalidateSelf();
      return room;
    }
    final List<TalkRoom> rooms = <TalkRoom>[
      room,
      for (final TalkRoom r in current.rooms)
        if (r.token != room.token) r,
    ];
    state = AsyncData<TalkRoomsState>(
      TalkRoomsState(rooms: rooms, fromCache: current.fromCache),
    );
    await ref.read(talkLocalStoreProvider).writeRooms(rooms);
    return room;
  }

  /// Uploads an already prepared square PNG (see `prepareGroupPicture`).
  Future<void> setAvatar(String token, Uint8List png) async {
    final TalkRoom updated = await ref
        .read(talkServiceProvider)
        .run((api, credential) => api.setAvatar(credential, token, png));
    await _replace(token, (_) => updated);
  }

  Future<void> removeAvatar(String token) async {
    final TalkRoom updated = await ref
        .read(talkServiceProvider)
        .run((api, credential) => api.deleteAvatar(credential, token));
    await _replace(token, (_) => updated);
  }

  Future<void> _forget(String token) async {
    ref.invalidate(communityDirectoryProvider);
    ref.read(talkChatMemoryProvider).remove(token);
    ref.read(talkSearchIndexProvider).invalidate(token);
    await ref.read(talkLocalStoreProvider).deleteMessages(token);
    final TalkRoomsState? current = state.value;
    if (current == null) {
      // As in [startDirectChat]: an empty list would replace the cache.
      ref.invalidateSelf();
      return;
    }
    final List<TalkRoom> rooms = <TalkRoom>[
      for (final TalkRoom r in current.rooms)
        if (r.token != token) r,
    ];
    state = AsyncData<TalkRoomsState>(TalkRoomsState(rooms: rooms));
    await ref.read(talkLocalStoreProvider).writeRooms(rooms);
  }

  Future<void> setFavorite(String token, bool favorite) async {
    await ref
        .read(talkServiceProvider)
        .run((api, c) => api.setFavorite(c, token, favorite));
    await _replace(token, (TalkRoom r) => r.copyWith(isFavorite: favorite));
  }

  Future<void> setArchived(String token, bool archived) async {
    await ref
        .read(talkServiceProvider)
        .run((api, c) => api.setArchived(c, token, archived));
    await _replace(token, (TalkRoom r) => r.copyWith(isArchived: archived));
  }

  Future<void> setNotificationLevel(
    String token,
    TalkNotificationLevel level,
  ) async {
    await ref
        .read(talkServiceProvider)
        .run((api, c) => api.setNotificationLevel(c, token, level));
    await _replace(token, (TalkRoom r) => r.copyWith(notificationLevel: level));
  }

  /// Called by an open chat after it set the read marker.
  void markRead(String token, int messageId) {
    final TalkRoomsState? current = state.value;
    if (current == null) return;
    state = AsyncData<TalkRoomsState>(
      TalkRoomsState(
        fromCache: current.fromCache,
        rooms: <TalkRoom>[
          for (final TalkRoom r in current.rooms)
            r.token == token
                ? r.copyWith(
                    unreadMessages: 0,
                    unreadMention: false,
                    lastReadMessage: messageId,
                  )
                : r,
        ],
      ),
    );
  }
}

final AsyncNotifierProvider<TalkRoomsController, TalkRoomsState>
talkRoomsControllerProvider =
    AsyncNotifierProvider<TalkRoomsController, TalkRoomsState>(
      TalkRoomsController.new,
      retry: (_, _) => null,
    );

// --------------------------------------------------------------------------
// Sections: Talk's conversation tags
// --------------------------------------------------------------------------

/// The account's conversation tags as last read from Talk.
class TalkTagsState {
  const TalkTagsState({
    this.tags = const <TalkTag>[],
    this.available = true,
    this.fromCache = false,
  });

  /// The instance has no conversation tags.
  static const TalkTagsState unavailable = TalkTagsState(available: false);

  /// In Talk's order.
  final List<TalkTag> tags;
  final bool available;

  /// Talk could not be reached; these are the last tags seen.
  final bool fromCache;

  TalkTagsState withTags(List<TalkTag> next) => TalkTagsState(
    tags: List<TalkTag>.unmodifiable(
      List<TalkTag>.of(next)
        ..sort((TalkTag a, TalkTag b) => a.sortOrder.compareTo(b.sortOrder)),
    ),
    available: available,
    fromCache: fromCache,
  );
}

/// Sections ("Abschnitte") are Talk's own conversation tags (§ 7.2): Talk
/// keeps them per account on the instance, so they are the same on every
/// device and in Talk on the web. This controller holds the tags; which chat
/// sits where comes with each chat ([TalkRoom.tagIds]), see
/// [chatFoldersProvider].
///
/// Sections of earlier versions lived only on this device. They are moved
/// to Talk once — tags matched by name, a chat's existing tags kept — and
/// deleted locally only after everything arrived.
class ChatFoldersController extends AsyncNotifier<TalkTagsState> {
  /// Empties the sections before another Talk session begins, see
  /// `TalkAccountController`.
  void forgetSession() {
    state = const AsyncData<TalkTagsState>(TalkTagsState());
  }

  @override
  Future<TalkTagsState> build() async {
    ref.watch(talkSessionGenerationProvider);
    final TalkLocalStore local = ref.read(talkLocalStoreProvider);
    try {
      final TalkCapabilities caps = await ref.read(
        talkCapabilitiesProvider.future,
      );
      if (!caps.canTagConversations) return TalkTagsState.unavailable;
      List<TalkTag> tags = await _run((api, c) => api.tags(c));
      tags = await _moveLocalSections(tags);
      await local.writeTags(tags);
      return const TalkTagsState().withTags(tags);
    } catch (error) {
      final TalkFailure failure = talkFailureOf(error);
      if (_mayUseCache(failure)) {
        final List<TalkTag>? cached = await local.readTags();
        if (cached != null) {
          return const TalkTagsState(fromCache: true).withTags(cached);
        }
      }
      throw failure;
    }
  }

  Future<T> _run<T>(
    Future<T> Function(TalkApi api, NextcloudCredential credential) call,
  ) => ref.read(talkServiceProvider).run(call);

  TalkRoomsController get _rooms =>
      ref.read(talkRoomsControllerProvider.notifier);

  /// The sections with every chat's tags, once both are loaded.
  Future<ChatFolders> _folders() async {
    final TalkTagsState tags = await future;
    if (!tags.available) {
      throw const TalkFailure(TalkFailureKind.featureUnavailable);
    }
    final TalkRoomsState rooms = await ref.read(
      talkRoomsControllerProvider.future,
    );
    return ChatFolders.fromTalk(tags.tags, rooms.rooms);
  }

  Future<void> _setTags(List<TalkTag> tags) async {
    final TalkTagsState next = (state.value ?? const TalkTagsState()).withTags(
      tags,
    );
    state = AsyncData<TalkTagsState>(next);
    await ref.read(talkLocalStoreProvider).writeTags(next.tags);
  }

  List<TalkTag> get _tags => state.value?.tags ?? const <TalkTag>[];

  /// Throws [ChatFolderException] for an invalid name or Talk's limit.
  Future<String> create(String name) async {
    final String checked = (await _folders()).checkNew(name);
    final TalkTag tag = await _run((api, c) => api.createTag(c, checked));
    // Talk moves "other" behind a new tag; read the order back.
    final List<TalkTag> tags = await _run((api, c) => api.tags(c));
    await _setTags(<TalkTag>[
      ...tags,
      if (!tags.any((TalkTag t) => t.id == tag.id)) tag,
    ]);
    return tag.id;
  }

  Future<void> rename(String id, String name) async {
    final String checked = (await _folders()).checkName(name, exceptId: id);
    final TalkTag tag = await _run((api, c) => api.renameTag(c, id, checked));
    await _setTags(<TalkTag>[
      for (final TalkTag t in _tags) t.id == id ? tag : t,
    ]);
  }

  /// Talk takes the tag off every chat as well.
  Future<void> delete(String id) async {
    await _folders();
    await _run((api, c) => api.deleteTag(c, id));
    await _setTags(_tags.where((TalkTag t) => t.id != id).toList());
    for (final TalkRoom room
        in ref.read(talkRoomsControllerProvider).value?.rooms ??
            const <TalkRoom>[]) {
      if (room.tagIds.contains(id)) {
        await _rooms.replaceRoom(
          room.copyWith(
            tagIds: room.tagIds.where((String t) => t != id).toList(),
          ),
        );
      }
    }
  }

  /// Puts a chat into exactly [folderIds] (own sections only).
  Future<void> setMembership(String token, Iterable<String> folderIds) async {
    final ChatFolders folders = await _folders();
    final Set<String> wanted = folderIds.toSet();
    final List<String> ids = <String>[
      for (final ChatFolder f in folders.custom)
        if (wanted.contains(f.id)) f.id,
    ];
    if (ids.length > kMaxTalkTagsPerConversation) {
      throw const ChatFolderException(ChatFolderFailure.tooMany);
    }
    final TalkRoom room = await _run(
      (api, c) => api.setRoomTags(c, token, ids),
    );
    await _rooms.replaceRoom(room);
  }

  Future<void> add(String token, String folderId) async {
    final ChatFolders folders = await _folders();
    await setMembership(token, <String>{...folders.foldersOf(token), folderId});
  }

  Future<void> remove(String token, String folderId) async {
    final ChatFolders folders = await _folders();
    await setMembership(
      token,
      folders.foldersOf(token).where((String id) => id != folderId),
    );
  }

  /// Puts every chat in [tokens] into the section and takes all others out.
  Future<void> setChats(String folderId, Set<String> tokens) async {
    final ChatFolders folders = await _folders();
    final TalkRoomsState rooms = await ref.read(
      talkRoomsControllerProvider.future,
    );
    for (final TalkRoom room in rooms.rooms) {
      final List<String> current = folders.foldersOf(room.token);
      final bool inside = current.contains(folderId);
      if (inside == tokens.contains(room.token)) continue;
      await setMembership(
        room.token,
        inside
            ? current.where((String id) => id != folderId)
            : <String>[...current, folderId],
      );
    }
  }

  Future<void> move(String id, {required bool up}) async {
    final List<String>? order = (await _folders()).orderAfterMove(id, up: up);
    if (order == null) return;
    await _setTags(await _run((api, c) => api.reorderTags(c, order)));
  }

  /// Puts the tags into [order], which must name every tag Talk listed
  /// exactly once (the built-in ones and unused ones included).
  Future<void> reorder(List<String> order) async {
    final Set<String> known = <String>{
      for (final ChatFolder f in (await _folders()).folders)
        if (f.id != ChatFolders.unfiledId) f.id,
    };
    if (order.length != known.length || !known.containsAll(order)) {
      throw ArgumentError.value(order, 'order', 'must name every tag once');
    }
    await _setTags(await _run((api, c) => api.reorderTags(c, order)));
  }

  Future<void> toggleCollapsed(String id) async {
    final TalkTag? tag = _tags.where((TalkTag t) => t.id == id).firstOrNull;
    if (tag == null) return;
    await _collapse(<TalkTag>[tag], !tag.collapsed);
  }

  /// Collapses or expands every section, the built-in ones included.
  Future<void> setAllCollapsed(bool value) => _collapse(_tags, value);

  /// Shown at once and undone when Talk refuses.
  Future<void> _collapse(List<TalkTag> which, bool value) async {
    final List<TalkTag> before = _tags;
    final Set<String> ids = <String>{
      for (final TalkTag t in which)
        if (t.collapsed != value) t.id,
    };
    if (ids.isEmpty) return;
    await _setTags(<TalkTag>[
      for (final TalkTag t in before)
        ids.contains(t.id) ? t.copyWith(collapsed: value) : t,
    ]);
    try {
      for (final String id in ids) {
        await _run((api, c) => api.setTagCollapsed(c, id, value));
      }
    } catch (_) {
      await _setTags(before);
      rethrow;
    }
  }

  /// Moves the sections of earlier versions to Talk; returns the tags as
  /// they are afterwards. Any failure keeps the local sections for the next
  /// start — the move is repeatable, so nothing is created twice.
  Future<List<TalkTag>> _moveLocalSections(List<TalkTag> tags) async {
    final TalkLocalStore local = ref.read(talkLocalStoreProvider);
    final LocalChatSections? old = await local.readLocalSections();
    if (old == null) return tags;
    try {
      final TalkRoomsState rooms = await ref.read(
        talkRoomsControllerProvider.future,
      );
      // Cached chats may carry old tags; merging onto them could drop some.
      if (rooms.fromCache) return tags;
      List<TalkTag> current = List<TalkTag>.of(tags);
      final Map<String, String> idOf = <String, String>{};
      for (final String name in old.names) {
        final TalkTag? existing = current
            .where(
              (TalkTag t) =>
                  t.isCustom && t.name.toLowerCase() == name.toLowerCase(),
            )
            .firstOrNull;
        if (existing != null) {
          idOf[name] = existing.id;
        } else if (current.where((TalkTag t) => t.isCustom).length <
            kMaxCustomTalkTags) {
          final TalkTag created = await _run(
            (api, c) => api.createTag(c, name),
          );
          current.add(created);
          idOf[name] = created.id;
        }
      }
      for (final String token in old.tokens) {
        final TalkRoom? room = rooms.rooms
            .where((TalkRoom r) => r.token == token)
            .firstOrNull;
        if (room == null) continue;
        final List<String> wanted = <String>[
          ...room.tagIds,
          for (final String name in old.namesOf(token))
            if (idOf[name] case final String id when !room.tagIds.contains(id))
              id,
        ].take(kMaxTalkTagsPerConversation).toList();
        if (wanted.length == room.tagIds.length) continue;
        final TalkRoom updated = await _run(
          (api, c) => api.setRoomTags(c, token, wanted),
        );
        await _rooms.replaceRoom(updated);
      }
      final Set<String> collapse = <String>{
        for (final String name in old.collapsedNames) ?idOf[name],
        if (old.unfiledCollapsed)
          for (final TalkTag t in current)
            if (t.kind == TalkTagKind.other) t.id,
      };
      for (final TalkTag t in current) {
        if (collapse.contains(t.id) && !t.collapsed) {
          await _run((api, c) => api.setTagCollapsed(c, t.id, true));
        }
      }
      current = await _run((api, c) => api.tags(c));
      await local.deleteLocalSections();
      return current;
    } catch (_) {
      return tags;
    }
  }
}

final AsyncNotifierProvider<ChatFoldersController, TalkTagsState>
chatFoldersControllerProvider =
    AsyncNotifierProvider<ChatFoldersController, TalkTagsState>(
      ChatFoldersController.new,
      retry: (_, _) => null,
    );

/// The sections as the chat list shows them: Talk's tags plus the tags of
/// every chat. Empty while either is loading.
final Provider<AsyncValue<ChatFolders>> chatFoldersProvider =
    Provider<AsyncValue<ChatFolders>>((Ref ref) {
      final List<TalkRoom> rooms =
          ref.watch(talkRoomsControllerProvider).value?.rooms ??
          const <TalkRoom>[];
      return ref
          .watch(chatFoldersControllerProvider)
          .whenData(
            (TalkTagsState tags) => tags.available
                ? ChatFolders.fromTalk(tags.tags, rooms)
                : ChatFolders.unavailable,
          );
    });

// --------------------------------------------------------------------------
// Directory
// --------------------------------------------------------------------------

class CommunityDirectoryData {
  const CommunityDirectoryData({
    required this.entries,
    required this.vocabulary,
    required this.flags,
  });

  final List<CommunityDirectoryEntry> entries;
  final CommunityVocabulary vocabulary;
  final CommunityGroupFlags flags;
}

/// § 7.1: open and own rooms from Talk plus locations, categories and flags
/// from the Campus API, loaded in parallel and combined on the device.
final FutureProvider<CommunityDirectoryData> communityDirectoryProvider =
    FutureProvider<CommunityDirectoryData>((Ref ref) async {
      ref.watch(talkSessionGenerationProvider);
      final CommunityCatalogRepository catalog = ref.read(
        communityCatalogRepositoryProvider,
      );
      try {
        final List<Object?> results = await Future.wait<Object?>(
          <Future<Object?>>[
            ref
                .read(talkServiceProvider)
                .run((api, credential) => api.listedRooms(credential)),
            ref.read(talkRoomsControllerProvider.future),
            catalog.flags(),
            catalog.directoryVocabulary(),
          ],
        );
        final List<TalkRoom> listed = results[0]! as List<TalkRoom>;
        final TalkRoomsState own = results[1]! as TalkRoomsState;
        final CommunityGroupFlags flags = results[2]! as CommunityGroupFlags;
        final CommunityVocabulary vocabulary =
            results[3]! as CommunityVocabulary;
        return CommunityDirectoryData(
          entries: buildCommunityDirectory(
            listed: listed,
            own: own.rooms,
            flags: flags,
            vocabulary: vocabulary,
          ),
          vocabulary: vocabulary,
          flags: flags,
        );
      } catch (error) {
        throw talkFailureOf(error);
      }
    }, retry: (_, _) => null);

/// Filter state of the directory; the location starts as the preferred one.
class CommunityDirectoryFilterController
    extends Notifier<CommunityDirectoryFilter> {
  @override
  CommunityDirectoryFilter build() => CommunityDirectoryFilter(
    locationSlug: ref.read(settingsProvider).campusSite?.storageValue,
  );

  void update(CommunityDirectoryFilter filter) => state = filter;
}

final communityDirectoryFilterProvider =
    NotifierProvider.autoDispose<
      CommunityDirectoryFilterController,
      CommunityDirectoryFilter
    >(CommunityDirectoryFilterController.new);

// --------------------------------------------------------------------------
// Join, create, edit
// --------------------------------------------------------------------------

/// A group was created in Talk, but its description, tags or directory
/// visibility could not be set afterwards. Retrying the creation would make
/// a second group; the moderator completes this one instead.
class CommunityGroupIncomplete implements Exception {
  const CommunityGroupIncomplete({required this.room, required this.cause});

  final TalkRoom room;
  final Object cause;
}

class CommunityGroupService {
  const CommunityGroupService(this._ref);

  final Ref _ref;

  TalkService get _talk => _ref.read(talkServiceProvider);

  void _refreshLists() {
    _ref.invalidate(talkRoomsControllerProvider);
    _ref.invalidate(communityDirectoryProvider);
  }

  Future<TalkRoom> join(String token) async {
    if (!isValidTalkToken(token)) {
      throw const TalkFailure(TalkFailureKind.notFound);
    }
    final TalkRoom room = await _talk.run((api, c) => api.join(c, token));
    _refreshLists();
    return room;
  }

  /// § 7.4. Everything is validated before Talk is asked to create the
  /// conversation, so an invalid form never leaves an orphaned group.
  Future<TalkRoom> create({
    required String name,
    required String description,
    required bool inDirectory,
    required CommunityTagSelection selection,
    required CommunityVocabulary vocabulary,
    Uint8List? picture,
  }) async {
    final String trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const TalkFailure(TalkFailureKind.invalidResponse);
    }
    final TalkCapabilities caps = await _ref.read(
      talkCapabilitiesProvider.future,
    );
    if (!caps.canCreateGroups) {
      throw const TalkFailure(TalkFailureKind.featureUnavailable);
    }
    final String text = _descriptionFor(
      description,
      inDirectory: inDirectory,
      selection: selection,
      vocabulary: vocabulary,
      maxLength: caps.descriptionLength,
    );
    final TalkRoom room = await _talk.run(
      (api, c) => api.createGroup(c, trimmedName),
    );
    try {
      if (caps.canSetDefaultPermissions) {
        final int permissions = TalkPermissions.communityDefault(
          reactPermission: caps.hasReactPermission,
        );
        await _talk.run(
          (api, c) => api.setDefaultPermissions(c, room.token, permissions),
        );
      }
      if (text.isNotEmpty) {
        await _talk.run((api, c) => api.setDescription(c, room.token, text));
      }
      if (inDirectory) {
        await _talk.run((api, c) => api.setListable(c, room.token, 1));
      }
      if (picture != null && caps.canSetAvatar) {
        await _talk.run((api, c) => api.setAvatar(c, room.token, picture));
      }
    } catch (error) {
      // The room exists in Talk now. Offering "create" again would make a
      // second one, so the caller learns which room is left incomplete.
      _refreshLists();
      throw CommunityGroupIncomplete(room: room, cause: error);
    }
    _refreshLists();
    return room.copyWith(description: text, listable: inDirectory ? 1 : 0);
  }

  /// Moderators rewrite the tag block (§ 7.4, last paragraph).
  Future<void> updateTags(
    TalkRoom room,
    CommunityTagSelection selection,
    CommunityVocabulary vocabulary,
  ) async {
    if (!room.isModerator) {
      throw const TalkFailure(TalkFailureKind.permissionDenied);
    }
    final TalkCapabilities caps = await _ref.read(
      talkCapabilitiesProvider.future,
    );
    final String text = _descriptionFor(
      room.description,
      inDirectory: true,
      selection: selection,
      vocabulary: vocabulary,
      maxLength: caps.descriptionLength,
    );
    await _talk.run((api, c) => api.setDescription(c, room.token, text));
    _refreshLists();
  }

  /// Moderators change the group's own text; the tag block stays.
  Future<void> updateDescription(TalkRoom room, String text) async {
    if (!room.isModerator) {
      throw const TalkFailure(TalkFailureKind.permissionDenied);
    }
    final TalkCapabilities caps = await _ref.read(
      talkCapabilitiesProvider.future,
    );
    final String next = replaceCommunityDescriptionText(room.description, text);
    if (next.length > caps.descriptionLength) {
      throw const TalkFailure(TalkFailureKind.descriptionTooLong);
    }
    await _talk.run((api, c) => api.setDescription(c, room.token, next));
    _refreshLists();
  }

  Future<List<TalkUserSuggestion>> searchUsers(String term) {
    final String trimmed = term.trim();
    if (trimmed.length < 2) {
      return Future<List<TalkUserSuggestion>>.value(
        const <TalkUserSuggestion>[],
      );
    }
    return _talk.run((api, c) => api.searchUsers(c, trimmed));
  }

  /// Adds [userId] to the group and makes them a moderator, so the group
  /// is not orphaned when its creator leaves.
  Future<void> addModerator(String token, String userId) async {
    await _talk.run((api, c) => api.addParticipant(c, token, userId));
    final List<TalkParticipant> people = await _talk.run(
      (api, c) => api.participants(c, token),
    );
    final TalkParticipant? person = people
        .where((TalkParticipant p) => p.actorType == 'users')
        .where((TalkParticipant p) => p.actorId == userId)
        .firstOrNull;
    if (person == null) throw const TalkFailure(TalkFailureKind.notFound);
    if (!person.isModerator) {
      await _talk.run(
        (api, c) => api.promoteModerator(c, token, person.attendeeId),
      );
    }
  }

  static String _descriptionFor(
    String description, {
    required bool inDirectory,
    required CommunityTagSelection selection,
    required CommunityVocabulary vocabulary,
    required int maxLength,
  }) {
    if (!inDirectory) {
      final String text = stripCommunityTagBlock(description);
      if (text.length > maxLength) {
        throw const TalkFailure(TalkFailureKind.descriptionTooLong);
      }
      return text;
    }
    try {
      return writeCommunityDescription(
        description,
        selection: selection,
        vocabulary: vocabulary,
        maxLength: maxLength,
      );
    } on CommunityDescriptionException catch (e) {
      throw TalkFailure(switch (e.reason) {
        CommunityDescriptionFailure.noLocation => TalkFailureKind.noLocation,
        CommunityDescriptionFailure.tooLong =>
          TalkFailureKind.descriptionTooLong,
      });
    }
  }
}

final Provider<CommunityGroupService> communityGroupServiceProvider =
    Provider<CommunityGroupService>((Ref ref) => CommunityGroupService(ref));
