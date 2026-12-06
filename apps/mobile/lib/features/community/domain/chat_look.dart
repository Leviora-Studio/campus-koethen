// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:ui' show Brightness;

import 'package:meta/meta.dart';

import '../../../core/theme/appearance_preferences.dart';
import 'community_flags.dart';

/// How tightly the chat list or a chat is set.
enum ChatDensity {
  comfortable('comfortable'),
  standard('standard'),
  compact('compact');

  const ChatDensity(this.storageValue);

  final String storageValue;

  static ChatDensity fromStorage(String? value) {
    for (final ChatDensity d in values) {
      if (d.storageValue == value) return d;
    }
    return standard;
  }
}

/// A wallpaper that ships with the app, in a light and a dark version.
/// Square ones are seamless patterns and repeat; the others fill the
/// screen and are cropped to it.
@immutable
class ChatWallpaperPreset {
  const ChatWallpaperPreset(this.id, {required this.tiled, this.faint = false});

  /// File name stem, such as `01-doodles`.
  final String id;
  final bool tiled;

  /// Drawn in fine strokes barely off the plain ground; shown with its
  /// motifs strengthened so it reads as a pattern at all.
  final bool faint;

  String asset(Brightness brightness) =>
      'assets/chat_wallpapers/$id-'
      '${brightness == Brightness.dark ? 'dark' : 'light'}.webp';

  @override
  bool operator ==(Object other) =>
      other is ChatWallpaperPreset && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The bundled set, in the order the picker shows it: calm patterns,
/// calm full pictures, the subject patterns, then the bold pictures.
const List<ChatWallpaperPreset> chatWallpaperPresets = <ChatWallpaperPreset>[
  ChatWallpaperPreset('01-doodles', tiled: true, faint: true),
  ChatWallpaperPreset('02-confetti', tiled: true, faint: true),
  ChatWallpaperPreset('03-botanical', tiled: true, faint: true),
  ChatWallpaperPreset('04-paper', tiled: true, faint: true),
  ChatWallpaperPreset('05-science', tiled: true, faint: true),
  ChatWallpaperPreset('06-gradient', tiled: false, faint: true),
  ChatWallpaperPreset('07-waves', tiled: false, faint: true),
  ChatWallpaperPreset('08-contours', tiled: false, faint: true),
  ChatWallpaperPreset('12-informatik', tiled: true, faint: true),
  ChatWallpaperPreset('13-ingenieurwesen', tiled: true, faint: true),
  ChatWallpaperPreset('14-biotechnologie', tiled: true, faint: true),
  ChatWallpaperPreset('15-architektur-vermessung', tiled: true, faint: true),
  ChatWallpaperPreset('16-design', tiled: true, faint: true),
  ChatWallpaperPreset('17-wirtschaft', tiled: true, faint: true),
  ChatWallpaperPreset('18-oekotrophologie', tiled: true, faint: true),
  ChatWallpaperPreset('09-mesh', tiled: false),
  ChatWallpaperPreset('10-sky', tiled: false),
  ChatWallpaperPreset('11-leaves', tiled: false),
  ChatWallpaperPreset('19-tiere', tiled: false),
  ChatWallpaperPreset('20-architektur', tiled: false),
  ChatWallpaperPreset('21-autos', tiled: false),
];

/// The background of a chat.
@immutable
sealed class ChatWallpaper {
  const ChatWallpaper();

  String get storageValue;

  /// `null` when absent or not understood, so the caller falls back.
  static ChatWallpaper? fromStorage(String? value) {
    if (value == null) return null;
    if (value == 'none') return const NoWallpaper();
    if (value.startsWith('preset:')) {
      final String id = value.substring('preset:'.length);
      for (final ChatWallpaperPreset p in chatWallpaperPresets) {
        if (p.id == id) return PresetWallpaper(p);
      }
      return null;
    }
    if (value.startsWith('custom:')) {
      final String id = value.substring('custom:'.length);
      return isCustomWallpaperId(id) ? CustomWallpaper(id) : null;
    }
    return null;
  }
}

/// The plain chat background of the app.
final class NoWallpaper extends ChatWallpaper {
  const NoWallpaper();

  @override
  String get storageValue => 'none';

  @override
  bool operator ==(Object other) => other is NoWallpaper;

  @override
  int get hashCode => 0;
}

final class PresetWallpaper extends ChatWallpaper {
  const PresetWallpaper(this.preset);

  final ChatWallpaperPreset preset;

  @override
  String get storageValue => 'preset:${preset.id}';

  @override
  bool operator ==(Object other) =>
      other is PresetWallpaper && other.preset == preset;

  @override
  int get hashCode => preset.hashCode;
}

/// A picture the person chose, kept as a file on this device only.
final class CustomWallpaper extends ChatWallpaper {
  const CustomWallpaper(this.fileId);

  /// Random file name; never derived from a chat, so it tells nothing.
  final String fileId;

  @override
  String get storageValue => 'custom:$fileId';

  @override
  bool operator ==(Object other) =>
      other is CustomWallpaper && other.fileId == fileId;

  @override
  int get hashCode => fileId.hashCode;
}

final RegExp _customId = RegExp(r'^[a-f0-9]{32}$');

bool isCustomWallpaperId(String id) => _customId.hasMatch(id);

/// The colour of a chat: the app's accent or one family chosen for it.
@immutable
class ChatColour {
  const ChatColour(AccentScheme this.scheme);
  const ChatColour.app() : scheme = null;

  /// `null` follows the app's accent.
  final AccentScheme? scheme;

  String get storageValue => scheme?.storageValue ?? 'app';

  static ChatColour? fromStorage(String? value) {
    if (value == 'app') return const ChatColour.app();
    for (final AccentScheme s in AccentScheme.values) {
      if (s.storageValue == value) return ChatColour(s);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is ChatColour && other.scheme == scheme;

  @override
  int get hashCode => scheme.hashCode;
}

/// What a chat looks like: background and colour.
@immutable
class ChatLook {
  const ChatLook({
    this.wallpaper = const NoWallpaper(),
    this.colour = const ChatColour.app(),
  });

  final ChatWallpaper wallpaper;
  final ChatColour colour;

  /// This look with one chat's own choices on top.
  ChatLook withOverride(ChatLookOverride? own) => ChatLook(
    wallpaper: own?.wallpaper ?? wallpaper,
    colour: own?.colour ?? colour,
  );

  @override
  bool operator ==(Object other) =>
      other is ChatLook &&
      other.wallpaper == wallpaper &&
      other.colour == colour;

  @override
  int get hashCode => Object.hash(wallpaper, colour);
}

/// One chat's own choices; a `null` part follows the look of all chats.
@immutable
class ChatLookOverride {
  const ChatLookOverride({this.wallpaper, this.colour});

  final ChatWallpaper? wallpaper;
  final ChatColour? colour;

  bool get isEmpty => wallpaper == null && colour == null;

  @override
  bool operator ==(Object other) =>
      other is ChatLookOverride &&
      other.wallpaper == wallpaper &&
      other.colour == colour;

  @override
  int get hashCode => Object.hash(wallpaper, colour);
}

/// The own pictures still in use; any other file can go.
Set<String> customWallpapersInUse(
  ChatLook global,
  Map<String, ChatLookOverride> chats,
) => <String>{
  if (global.wallpaper case CustomWallpaper(:final String fileId)) fileId,
  for (final ChatLookOverride o in chats.values)
    if (o.wallpaper case CustomWallpaper(:final String fileId)) fileId,
};

/// The per-chat looks as kept in the encrypted Talk cache (they name the
/// chats, so they never go to SharedPreferences).
Map<String, Object?> encodeChatLooks(
  Map<String, ChatLookOverride> looks,
) => <String, Object?>{
  for (final MapEntry<String, ChatLookOverride> e in looks.entries)
    if (!e.value.isEmpty)
      e.key: <String, Object?>{
        if (e.value.wallpaper case final ChatWallpaper w) 'w': w.storageValue,
        if (e.value.colour case final ChatColour c) 'c': c.storageValue,
      },
};

Map<String, ChatLookOverride> decodeChatLooks(Object? json) {
  if (json is! Map) return <String, ChatLookOverride>{};
  final Map<String, ChatLookOverride> looks = <String, ChatLookOverride>{};
  for (final MapEntry<Object?, Object?> e in json.entries) {
    final Object? token = e.key;
    final Object? value = e.value;
    if (token is! String || !isValidTalkToken(token) || value is! Map) {
      continue;
    }
    final Object? w = value['w'];
    final Object? c = value['c'];
    final ChatLookOverride own = ChatLookOverride(
      wallpaper: ChatWallpaper.fromStorage(w is String ? w : null),
      colour: ChatColour.fromStorage(c is String ? c : null),
    );
    if (!own.isEmpty) looks[token] = own;
  }
  return looks;
}
