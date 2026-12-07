// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:campus_koethen/core/theme/appearance_preferences.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';

import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';

void main() {
  const String customId = '0123456789abcdef0123456789abcdef';

  group('wallpaper', () {
    test('round-trips its stored form', () {
      for (final ChatWallpaper w in <ChatWallpaper>[
        const NoWallpaper(),
        PresetWallpaper(chatWallpaperPresets.first),
        const CustomWallpaper(customId),
      ]) {
        expect(ChatWallpaper.fromStorage(w.storageValue), w);
      }
    });

    test('unknown or malformed values are no choice at all', () {
      for (final String? bad in <String?>[
        null,
        '',
        'preset:99-nope',
        'custom:../../etc',
        'custom:ABC',
        'something',
      ]) {
        expect(ChatWallpaper.fromStorage(bad), isNull, reason: bad);
      }
    });

    test('every preset is bundled in light and dark', () {
      for (final ChatWallpaperPreset p in chatWallpaperPresets) {
        for (final Brightness b in Brightness.values) {
          expect(File(p.asset(b)).existsSync(), isTrue, reason: p.asset(b));
        }
      }
      // Square patterns repeat, the others fill the screen.
      expect(chatWallpaperPresets.where((p) => p.tiled), isNotEmpty);
      expect(chatWallpaperPresets.where((p) => !p.tiled), isNotEmpty);
    });
  });

  group('colour', () {
    test('app accent or a family; anything else is no choice', () {
      expect(ChatColour.fromStorage('app'), const ChatColour.app());
      expect(
        ChatColour.fromStorage('green'),
        const ChatColour(AccentScheme.green),
      );
      expect(const ChatColour(AccentScheme.violet).storageValue, 'violet');
      expect(ChatColour.fromStorage('pinkish'), isNull);
      expect(ChatColour.fromStorage(null), isNull);
    });
  });

  test('density falls back to standard', () {
    expect(ChatDensity.fromStorage('compact'), ChatDensity.compact);
    expect(ChatDensity.fromStorage('nope'), ChatDensity.standard);
    expect(ChatDensity.fromStorage(null), ChatDensity.standard);
  });

  group('a chat\'s own look', () {
    final ChatLook global = ChatLook(
      wallpaper: PresetWallpaper(chatWallpaperPresets.first),
      colour: const ChatColour(AccentScheme.blue),
    );

    test('without own choices the chat looks like all chats', () {
      expect(global.withOverride(null), global);
      expect(global.withOverride(const ChatLookOverride()), global);
    });

    test('own choices replace one part each', () {
      final ChatLook own = global.withOverride(
        const ChatLookOverride(wallpaper: NoWallpaper()),
      );
      expect(own.wallpaper, const NoWallpaper());
      expect(own.colour, const ChatColour(AccentScheme.blue));
      expect(
        global
            .withOverride(const ChatLookOverride(colour: ChatColour.app()))
            .colour,
        const ChatColour.app(),
      );
    });

    test('own pictures in use are known, so others can be removed', () {
      expect(
        customWallpapersInUse(
          const ChatLook(wallpaper: CustomWallpaper(customId)),
          <String, ChatLookOverride>{
            'demo1234': const ChatLookOverride(
              wallpaper: CustomWallpaper('fedcba9876543210fedcba9876543210'),
            ),
            'demo5678': const ChatLookOverride(colour: ChatColour.app()),
          },
        ),
        <String>{customId, 'fedcba9876543210fedcba9876543210'},
      );
    });

    test('overrides round-trip; broken entries are dropped', () {
      final Map<String, ChatLookOverride> looks = <String, ChatLookOverride>{
        'demo1234': const ChatLookOverride(
          wallpaper: CustomWallpaper(customId),
          colour: ChatColour(AccentScheme.amber),
        ),
        'demo5678': const ChatLookOverride(colour: ChatColour.app()),
      };
      expect(decodeChatLooks(encodeChatLooks(looks)), looks);
      expect(
        decodeChatLooks(<String, Object?>{
          'demo1234': <String, Object?>{'w': 'custom:../x', 'c': 'blue'},
          '../bad': <String, Object?>{'c': 'blue'},
          'demo9999': 'nonsense',
        }),
        <String, ChatLookOverride>{
          'demo1234': const ChatLookOverride(
            colour: ChatColour(AccentScheme.blue),
          ),
        },
      );
      expect(decodeChatLooks('nonsense'), isEmpty);
    });
  });
}
