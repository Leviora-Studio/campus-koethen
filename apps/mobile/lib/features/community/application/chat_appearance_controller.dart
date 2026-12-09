// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/prefs/key_value_store.dart';
import '../../../core/prefs/preference_keys.dart';
import '../../../core/prefs/settings_controller.dart';
import '../data/chat_wallpaper_files.dart';
import '../domain/chat_look.dart';
import 'community_providers.dart';

final Provider<ChatWallpaperFiles> chatWallpaperFilesProvider =
    Provider<ChatWallpaperFiles>((Ref ref) => DeviceChatWallpaperFiles());

final Provider<ChatWallpaperPicker> chatWallpaperPickerProvider =
    Provider<ChatWallpaperPicker>(
      (Ref ref) => const GalleryChatWallpaperPicker(),
    );

/// The chat settings for all chats: how tightly the list and the messages
/// are set, and the look every chat has unless it has its own.
@immutable
class ChatAppearance {
  const ChatAppearance({
    this.listDensity = ChatDensity.standard,
    this.messageDensity = ChatDensity.standard,
    this.look = const ChatLook(),
  });

  final ChatDensity listDensity;
  final ChatDensity messageDensity;
  final ChatLook look;

  ChatAppearance copyWith({
    ChatDensity? listDensity,
    ChatDensity? messageDensity,
    ChatLook? look,
  }) => ChatAppearance(
    listDensity: listDensity ?? this.listDensity,
    messageDensity: messageDensity ?? this.messageDensity,
    look: look ?? this.look,
  );

  @override
  bool operator ==(Object other) =>
      other is ChatAppearance &&
      other.listDensity == listDensity &&
      other.messageDensity == messageDensity &&
      other.look == look;

  @override
  int get hashCode => Object.hash(listDensity, messageDensity, look);
}

/// Small scalar settings, so SharedPreferences: they name no chat. An own
/// picture is stored by its random file id.
class ChatAppearanceController extends Notifier<ChatAppearance> {
  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  @override
  ChatAppearance build() {
    ref.watch(keyValueStoreProvider);
    ref.listen<int>(preferencesResetGenerationProvider, (_, _) {
      state = _read();
      Future<void>.microtask(() async {
        try {
          await ref.read(chatLooksProvider.future);
          await ref.read(chatLooksProvider.notifier).cleanUp();
        } catch (_) {}
      });
    });
    return _read();
  }

  ChatAppearance _read() => ChatAppearance(
    listDensity: ChatDensity.fromStorage(
      _store.getString(PreferenceKeys.chatsListDensity),
    ),
    messageDensity: ChatDensity.fromStorage(
      _store.getString(PreferenceKeys.chatsMessageDensity),
    ),
    look: ChatLook(
      wallpaper:
          ChatWallpaper.fromStorage(
            _store.getString(PreferenceKeys.chatsWallpaper),
          ) ??
          const NoWallpaper(),
      colour:
          ChatColour.fromStorage(
            _store.getString(PreferenceKeys.chatsColour),
          ) ??
          const ChatColour.app(),
    ),
  );

  Future<void> setListDensity(ChatDensity density) async {
    state = state.copyWith(listDensity: density);
    await _store.setString(
      PreferenceKeys.chatsListDensity,
      density.storageValue,
    );
  }

  Future<void> setMessageDensity(ChatDensity density) async {
    state = state.copyWith(messageDensity: density);
    await _store.setString(
      PreferenceKeys.chatsMessageDensity,
      density.storageValue,
    );
  }

  Future<void> setColour(ChatColour colour) async {
    state = state.copyWith(
      look: ChatLook(wallpaper: state.look.wallpaper, colour: colour),
    );
    await _store.setString(PreferenceKeys.chatsColour, colour.storageValue);
  }

  Future<void> setWallpaper(ChatWallpaper wallpaper) async {
    state = state.copyWith(
      look: ChatLook(wallpaper: wallpaper, colour: state.look.colour),
    );
    await _store.setString(
      PreferenceKeys.chatsWallpaper,
      wallpaper.storageValue,
    );
    await ref.read(chatLooksProvider.notifier).cleanUp();
  }

  /// Lets the person pick a picture for all chats. `false` when cancelled.
  Future<bool> useOwnPicture() async {
    final Uint8List? bytes = await ref.read(chatWallpaperPickerProvider).pick();
    if (bytes == null || bytes.isEmpty) return false;
    final String id = await ref.read(chatWallpaperFilesProvider).save(bytes);
    await setWallpaper(CustomWallpaper(id));
    return true;
  }
}

final NotifierProvider<ChatAppearanceController, ChatAppearance>
chatAppearanceProvider =
    NotifierProvider<ChatAppearanceController, ChatAppearance>(
      ChatAppearanceController.new,
    );

/// Each chat's own look, kept with the other Talk data in the encrypted
/// cache, because it names the chats. Logging out of Talk wipes it with
/// the cache; the next build then removes the pictures nobody uses.
class ChatLooksController extends AsyncNotifier<Map<String, ChatLookOverride>> {
  /// Whether the cache could be read: only then may pictures be removed.
  bool _readable = false;

  @override
  Future<Map<String, ChatLookOverride>> build() async {
    ref.watch(talkSessionGenerationProvider);
    ref.watch(preferencesResetGenerationProvider);
    final Map<String, ChatLookOverride>? looks = await ref
        .read(talkLocalStoreProvider)
        .readChatLooks();
    _readable = looks != null;
    final Map<String, ChatLookOverride> result =
        looks ?? <String, ChatLookOverride>{};
    if (_readable) {
      // After the first frame of this state, so the clean-up sees it.
      Future<void>.microtask(() => _cleanUp(result));
    }
    return result;
  }

  /// Sets a chat's own look; an empty one goes back to all chats' look.
  Future<void> set(String token, ChatLookOverride own) async {
    final Map<String, ChatLookOverride> looks = <String, ChatLookOverride>{
      ...?state.value,
    };
    if (own.isEmpty) {
      looks.remove(token);
    } else {
      looks[token] = own;
    }
    state = AsyncData<Map<String, ChatLookOverride>>(looks);
    await ref.read(talkLocalStoreProvider).writeChatLooks(looks);
    _readable = true;
    await _cleanUp(looks);
  }

  /// Lets the person pick a picture for one chat. `false` when cancelled.
  Future<bool> useOwnPicture(String token) async {
    final Uint8List? bytes = await ref.read(chatWallpaperPickerProvider).pick();
    if (bytes == null || bytes.isEmpty) return false;
    final String id = await ref.read(chatWallpaperFilesProvider).save(bytes);
    final ChatLookOverride? current = state.value?[token];
    await set(
      token,
      ChatLookOverride(wallpaper: CustomWallpaper(id), colour: current?.colour),
    );
    return true;
  }

  /// Removes own pictures no chat uses any more.
  Future<void> cleanUp() async {
    final Map<String, ChatLookOverride>? looks = state.value;
    if (looks != null) await _cleanUp(looks);
  }

  Future<void> _cleanUp(Map<String, ChatLookOverride> looks) async {
    if (!_readable) return;
    try {
      await ref
          .read(chatWallpaperFilesProvider)
          .keepOnly(
            customWallpapersInUse(ref.read(chatAppearanceProvider).look, looks),
          );
    } catch (_) {
      // Tried again at the next change or start.
    }
  }
}

final AsyncNotifierProvider<ChatLooksController, Map<String, ChatLookOverride>>
chatLooksProvider =
    AsyncNotifierProvider<ChatLooksController, Map<String, ChatLookOverride>>(
      ChatLooksController.new,
    );

/// One chat's own choices, `null` without any.
final chatLookOverrideProvider = Provider.family<ChatLookOverride?, String>(
  (Ref ref, String token) => ref.watch(chatLooksProvider).value?[token],
);

/// How one chat looks: all chats' look with its own choices on top.
final chatLookProvider = Provider.family<ChatLook, String>(
  (Ref ref, String token) => ref
      .watch(chatAppearanceProvider)
      .look
      .withOverride(ref.watch(chatLookOverrideProvider(token))),
);
