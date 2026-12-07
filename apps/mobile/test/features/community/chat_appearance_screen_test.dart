// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/theme/app_dimensions.dart';
import 'package:campus_koethen/core/theme/appearance_preferences.dart';
import 'package:campus_koethen/features/community/application/chat_appearance_controller.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';
import 'package:campus_koethen/features/community/presentation/chat_appearance_screen.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_talk.dart';
import '../../support/pump_app.dart';
import '../../support/tooltip_finder.dart';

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

  List<Override> overrides() => <Override>[
    talkLocalStoreProvider.overrideWithValue(talk),
    chatWallpaperFilesProvider.overrideWithValue(files),
    chatWallpaperPickerProvider.overrideWithValue(picker),
  ];

  Future<ProviderContainer> pump(WidgetTester tester, {String? token}) async {
    final ProviderContainer c = await pumpScreen(
      tester,
      ChatAppearanceScreen(token: token),
      overrides: overrides(),
      keyValueStore: prefs,
    );
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      AppSpacing.xxxl,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Whether the choice read out as [label] is marked chosen.
  bool selected(WidgetTester tester, String label) => tester
      .getSemantics(find.bySemanticsLabel(label).first)
      .flagsCollection
      .isSelected
      .toBoolOrNull()!;

  /// Whether the background tile [label] is marked chosen.
  bool tileSelected(WidgetTester tester, String label) => tester
      .getSemantics(findTooltip(label))
      .flagsCollection
      .isSelected
      .toBoolOrNull()!;

  testWidgets('sets spacing, colour and background for all chats', (
    WidgetTester tester,
  ) async {
    final ProviderContainer c = await pump(tester);
    expect(find.text('Darstellung'), findsOneWidget);

    await tapVisible(tester, find.text('Kompakt').first);
    await tapVisible(tester, find.text('Großzügig').last);
    await tapVisible(tester, find.bySemanticsLabel('Grün'));
    expect(selected(tester, 'Grün'), isTrue);
    await tapVisible(tester, findTooltip('Wellen'));

    final ChatAppearance a = c.read(chatAppearanceProvider);
    expect(a.listDensity, ChatDensity.compact);
    expect(a.messageDensity, ChatDensity.comfortable);
    expect(a.look.colour, const ChatColour(AccentScheme.green));
    expect(a.look.wallpaper, PresetWallpaper(chatWallpaperPresets[6]));
    expect(prefs.getString(PreferenceKeys.chatsWallpaper), 'preset:07-waves');
    expect(tileSelected(tester, 'Wellen'), isTrue);
    expect(tileSelected(tester, 'Ohne'), isFalse);
  });

  testWidgets('one chat follows all chats until it gets its own look', (
    WidgetTester tester,
  ) async {
    final ProviderContainer c = await pump(tester, token: 'demober1');
    expect(find.text('Darstellung dieses Chats'), findsOneWidget);
    // Spacing is for all chats only.
    expect(find.text('Kompakt'), findsNothing);
    expect(selected(tester, 'Wie alle Chats'), isTrue);

    await tapVisible(tester, findTooltip('Koiteich'));
    expect(
      c.read(chatLookOverrideProvider('demober1')),
      ChatLookOverride(wallpaper: PresetWallpaper(chatWallpaperPresets[18])),
    );
    expect(talk.looks, contains('demober1'));
    // All chats keep theirs.
    expect(c.read(chatAppearanceProvider).look, const ChatLook());

    expect(tileSelected(tester, 'Koiteich'), isTrue);
    await tapVisible(tester, findTooltip('Wie alle Chats'));
    expect(tileSelected(tester, 'Wie alle Chats'), isTrue);
    expect(c.read(chatLookOverrideProvider('demober1')), isNull);
    expect(talk.looks, isNot(contains('demober1')));
  });

  testWidgets('an own picture stays on the device and can be cancelled', (
    WidgetTester tester,
  ) async {
    final ProviderContainer c = await pump(tester);

    await tapVisible(tester, findTooltip('Eigenes Bild'));
    expect(c.read(chatAppearanceProvider).look.wallpaper, const NoWallpaper());
    expect(files.saved, isEmpty);

    picker.next = Uint8List.fromList(<int>[1, 2, 3]);
    await tapVisible(tester, findTooltip('Eigenes Bild'));
    final ChatWallpaper chosen = c.read(chatAppearanceProvider).look.wallpaper;
    expect(chosen, isA<CustomWallpaper>());
    expect(files.saved.keys, <String>[(chosen as CustomWallpaper).fileId]);
    expect(tileSelected(tester, 'Eigenes Bild'), isTrue);
    expect(find.text('Eigene Bilder bleiben auf diesem Gerät.'), findsNothing);
    expect(find.textContaining('nicht hochgeladen'), findsOneWidget);
  });

  test('every bundled background has a name of its own in both languages', () {
    for (final Locale locale in AppLocalizations.supportedLocales) {
      final AppLocalizations l10n = lookupAppLocalizations(locale);
      final Set<String> names = <String>{
        for (final ChatWallpaperPreset p in chatWallpaperPresets)
          chatWallpaperName(l10n, p),
      };
      expect(names, hasLength(chatWallpaperPresets.length));
      expect(names, isNot(contains(l10n.chatWallpaper)));
    }
  });
}
