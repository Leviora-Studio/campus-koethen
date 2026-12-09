// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/core/theme/appearance_preferences.dart';
import 'package:campus_koethen/features/community/application/chat_appearance_controller.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_talk.dart';

void main() {
  late InMemoryKeyValueStore prefs;
  late InMemoryTalkLocalStore talk;
  late FakeChatWallpaperFiles files;
  late FakeChatWallpaperPicker picker;

  setUp(() {
    prefs = InMemoryKeyValueStore();
    talk = InMemoryTalkLocalStore();
    files = FakeChatWallpaperFiles();
    picker = FakeChatWallpaperPicker();
  });

  ProviderContainer container() {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(prefs),
        talkLocalStoreProvider.overrideWithValue(talk),
        chatWallpaperFilesProvider.overrideWithValue(files),
        chatWallpaperPickerProvider.overrideWithValue(picker),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('starts plain: standard density, app colour, no wallpaper', () {
    final ChatAppearance a = container().read(chatAppearanceProvider);
    expect(a.listDensity, ChatDensity.standard);
    expect(a.messageDensity, ChatDensity.standard);
    expect(a.look, const ChatLook());
  });

  test('keeps density, colour and wallpaper across starts', () async {
    final ChatAppearanceController c = container().read(
      chatAppearanceProvider.notifier,
    );
    await c.setListDensity(ChatDensity.compact);
    await c.setMessageDensity(ChatDensity.comfortable);
    await c.setColour(const ChatColour(AccentScheme.green));
    await c.setWallpaper(PresetWallpaper(chatWallpaperPresets[2]));
    final ChatAppearance again = container().read(chatAppearanceProvider);
    expect(again.listDensity, ChatDensity.compact);
    expect(again.messageDensity, ChatDensity.comfortable);
    expect(again.look.colour, const ChatColour(AccentScheme.green));
    expect(again.look.wallpaper, PresetWallpaper(chatWallpaperPresets[2]));
  });

  test('resetting local preferences restores the plain look', () async {
    final ProviderContainer c = container();
    await c
        .read(chatAppearanceProvider.notifier)
        .setListDensity(ChatDensity.compact);
    await c.read(settingsProvider.notifier).resetLocalPreferences();
    expect(c.read(chatAppearanceProvider), const ChatAppearance());
  });

  test(
    'resetting local preferences removes orphaned custom wallpaper files',
    () async {
      final ProviderContainer c = container();
      picker.next = Uint8List.fromList(<int>[4, 5, 6]);
      await c.read(chatAppearanceProvider.notifier).useOwnPicture();
      expect(files.saved, hasLength(1));

      await c.read(settingsProvider.notifier).resetLocalPreferences();
      await pumpEventQueue();

      expect(
        c.read(chatAppearanceProvider).look.wallpaper,
        const NoWallpaper(),
      );
      expect(files.saved, isEmpty);
    },
  );

  test('an own picture is stored as a file and used for all chats', () async {
    final ProviderContainer c = container();
    picker.next = Uint8List.fromList(<int>[1, 2, 3]);
    expect(
      await c.read(chatAppearanceProvider.notifier).useOwnPicture(),
      isTrue,
    );
    final ChatWallpaper w = c.read(chatAppearanceProvider).look.wallpaper;
    expect(w, isA<CustomWallpaper>());
    expect(files.saved[(w as CustomWallpaper).fileId], <int>[1, 2, 3]);

    // A cancelled picker changes nothing.
    picker.next = null;
    expect(
      await c.read(chatAppearanceProvider.notifier).useOwnPicture(),
      isFalse,
    );
    expect(c.read(chatAppearanceProvider).look.wallpaper, w);

    // Replaced, the old file goes.
    await c
        .read(chatAppearanceProvider.notifier)
        .setWallpaper(const NoWallpaper());
    await pumpEventQueue();
    expect(files.saved, isEmpty);
  });

  group('per chat', () {
    test('a chat has its own look on top of all chats\'', () async {
      final ProviderContainer c = container();
      await c
          .read(chatAppearanceProvider.notifier)
          .setColour(const ChatColour(AccentScheme.blue));
      await c.read(chatLooksProvider.future);
      await c
          .read(chatLooksProvider.notifier)
          .set(
            'demo1234',
            ChatLookOverride(
              wallpaper: PresetWallpaper(chatWallpaperPresets.first),
            ),
          );
      final ChatLook look = c.read(chatLookProvider('demo1234'));
      expect(look.wallpaper, PresetWallpaper(chatWallpaperPresets.first));
      expect(look.colour, const ChatColour(AccentScheme.blue));
      expect(
        c.read(chatLookProvider('demo5678')).wallpaper,
        const NoWallpaper(),
      );
      // Kept in the encrypted Talk cache, not in the small settings.
      expect(talk.looks?['demo1234'], isNotNull);
    });

    test('back to "like all chats" removes the chat\'s entry', () async {
      final ProviderContainer c = container();
      await c.read(chatLooksProvider.future);
      final ChatLooksController looks = c.read(chatLooksProvider.notifier);
      await looks.set(
        'demo1234',
        const ChatLookOverride(colour: ChatColour(AccentScheme.amber)),
      );
      await looks.set('demo1234', const ChatLookOverride());
      expect(talk.looks, isEmpty);
    });

    test('an own picture per chat; disconnecting Talk removes it', () async {
      final ProviderContainer c = container();
      await c.read(chatLooksProvider.future);
      picker.next = Uint8List.fromList(<int>[9]);
      expect(
        await c.read(chatLooksProvider.notifier).useOwnPicture('demo1234'),
        isTrue,
      );
      expect(files.saved, hasLength(1));
      expect(
        c.read(chatLookProvider('demo1234')).wallpaper,
        isA<CustomWallpaper>(),
      );

      await talk.wipe();
      c.read(talkSessionGenerationProvider.notifier).advance();
      await c.read(chatLooksProvider.future);
      await pumpEventQueue();
      expect(files.saved, isEmpty);
      expect(
        c.read(chatLookProvider('demo1234')).wallpaper,
        const NoWallpaper(),
      );
    });

    test('a cache that cannot be read never removes pictures', () async {
      files.saved['0123456789abcdef0123456789abcdef'] = Uint8List(1);
      talk.failLooks = true;
      final ProviderContainer c = container();
      await c.read(chatLooksProvider.future);
      await pumpEventQueue();
      expect(files.saved, hasLength(1));
    });
  });
}
