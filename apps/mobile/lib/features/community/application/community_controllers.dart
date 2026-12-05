// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/memory_audio_player.dart';
import '../../../core/prefs/settings_controller.dart';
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
import '../domain/talk_capabilities.dart';
import '../domain/talk_failure.dart';
import '../domain/talk_message.dart';
import '../domain/talk_permissions.dart';
import '../domain/talk_room.dart';
import 'community_providers.dart';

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

class TalkRoomsController extends AsyncNotifier<TalkRoomsState> {
  @override
  Future<TalkRoomsState> build() async {
    ref.watch(talkSessionGenerationProvider);
    try {
      final List<TalkRoom> rooms = await ref
          .read(talkServiceProvider)
          .run((api, credential) => api.rooms(credential));
      await ref.read(talkLocalStoreProvider).writeRooms(rooms);
      await _pruneFolders(rooms);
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

  Future<void> _pruneFolders(List<TalkRoom> rooms) => ref
      .read(chatFoldersControllerProvider.notifier)
      .prune(<String>{for (final TalkRoom r in rooms) r.token});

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
    final List<TalkRoom> rooms = <TalkRoom>[
      room,
      for (final TalkRoom r in current?.rooms ?? const <TalkRoom>[])
        if (r.token != room.token) r,
    ];
    state = AsyncData<TalkRoomsState>(
      TalkRoomsState(rooms: rooms, fromCache: current?.fromCache ?? false),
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
    final List<TalkRoom> rooms = <TalkRoom>[
      for (final TalkRoom r in state.value?.rooms ?? const <TalkRoom>[])
        if (r.token != token) r,
    ];
    state = AsyncData<TalkRoomsState>(TalkRoomsState(rooms: rooms));
    await ref.read(talkLocalStoreProvider).writeRooms(rooms);
    await _pruneFolders(rooms);
    ref.invalidate(communityDirectoryProvider);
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
// Local folders
// --------------------------------------------------------------------------

final Random _random = Random.secure();

String _newFolderId() => List<String>.generate(
  12,
  (_) => _random.nextInt(36).toRadixString(36),
).join();

/// Sections ("Abschnitte") exist only on this device, in the encrypted
/// cache (§ 7.2).
class ChatFoldersController extends AsyncNotifier<ChatFolders> {
  @override
  Future<ChatFolders> build() {
    ref.watch(talkSessionGenerationProvider);
    return ref.read(talkLocalStoreProvider).readFolders();
  }

  Future<void> _save(ChatFolders Function(ChatFolders) change) async {
    final ChatFolders next = change(await future);
    state = AsyncData<ChatFolders>(next);
    await ref.read(talkLocalStoreProvider).writeFolders(next);
  }

  /// Throws [ChatFolderException] for an invalid name.
  Future<String> create(String name) async {
    final String id = _newFolderId();
    await _save((ChatFolders f) => f.create(name, id: id));
    return id;
  }

  Future<void> rename(String id, String name) =>
      _save((ChatFolders f) => f.rename(id, name));

  Future<void> delete(String id) => _save((ChatFolders f) => f.delete(id));

  Future<void> add(String token, String folderId) =>
      _save((ChatFolders f) => f.add(token, folderId));

  Future<void> remove(String token, String folderId) =>
      _save((ChatFolders f) => f.remove(token, folderId));

  Future<void> setMembership(String token, Iterable<String> folderIds) =>
      _save((ChatFolders f) => f.setMembership(token, folderIds));

  /// Puts every chat in [tokens] into the section and takes all others out.
  Future<void> setChats(String folderId, Set<String> tokens) =>
      _save((ChatFolders f) {
        var next = f;
        final Set<String> all = <String>{...f.assignments.keys, ...tokens};
        for (final String token in all) {
          next = tokens.contains(token)
              ? next.add(token, folderId)
              : next.remove(token, folderId);
        }
        return next;
      });

  Future<void> move(String id, {required bool up}) =>
      _save((ChatFolders f) => f.move(id, up: up));

  Future<void> toggleCollapsed(String id) =>
      _save((ChatFolders f) => f.toggleCollapsed(id));

  Future<void> setAllCollapsed(bool value) =>
      _save((ChatFolders f) => f.setAllCollapsed(value));

  Future<void> prune(Set<String> memberTokens) async {
    final ChatFolders current = await future;
    final ChatFolders next = current.prune(memberTokens);
    if (next.assignments.length == current.assignments.length) return;
    state = AsyncData<ChatFolders>(next);
    await ref.read(talkLocalStoreProvider).writeFolders(next);
  }
}

final AsyncNotifierProvider<ChatFoldersController, ChatFolders>
chatFoldersControllerProvider =
    AsyncNotifierProvider<ChatFoldersController, ChatFolders>(
      ChatFoldersController.new,
    );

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
        final List<Object?> results =
            await Future.wait<Object?>(<Future<Object?>>[
              ref
                  .read(talkServiceProvider)
                  .run((api, credential) => api.listedRooms(credential)),
              ref.read(talkRoomsControllerProvider.future),
              catalog.flags(),
              catalog.directoryVocabulary(),
            ]);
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
