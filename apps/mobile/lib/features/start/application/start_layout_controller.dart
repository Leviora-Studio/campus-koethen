// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_modules.dart';
import '../../../core/prefs/key_value_store.dart';
import '../../../core/prefs/preference_keys.dart';
import '../../../core/prefs/settings_controller.dart';
import '../domain/start_layout.dart';

/// Reads and writes the [StartLayout]. Three short string lists in the
/// key-value store; a preferences reset brings back the defaults.
class StartLayoutController extends Notifier<StartLayout> {
  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  @override
  StartLayout build() {
    ref.watch(preferencesResetGenerationProvider);
    return StartLayout.fromStorage(
      blocks: _store.getStringList(PreferenceKeys.startBlocks),
      shortcuts: _store.getStringList(PreferenceKeys.startShortcuts),
      counts: _store.getStringList(PreferenceKeys.startCounts),
    );
  }

  /// Shows a hidden block at the end, or hides a shown one.
  Future<void> setBlockShown(StartBlock block, bool shown) {
    final List<StartBlock> blocks = state.blocks
        .where((StartBlock b) => b != block)
        .toList();
    if (shown) blocks.add(block);
    return _saveBlocks(state.withBlocks(blocks));
  }

  /// Moves a shown block by [delta] places, clamped to the list.
  Future<void> moveBlock(StartBlock block, int delta) async {
    final List<StartBlock> blocks = state.blocks.toList();
    final int from = blocks.indexOf(block);
    if (from == -1) return;
    final int to = (from + delta).clamp(0, blocks.length - 1);
    if (to == from) return;
    blocks
      ..removeAt(from)
      ..insert(to, block);
    await _saveBlocks(state.withBlocks(blocks));
  }

  /// Adds [module] at the end of the shortcuts, or removes it.
  Future<void> setShortcut(AppModule module, bool shown) async {
    final List<AppModule> shortcuts = state.shortcuts
        .where((AppModule m) => m != module)
        .toList();
    if (shown) shortcuts.add(module);
    await _saveShortcuts(shortcuts);
  }

  /// Puts a chosen shortcut at place [to], clamped to the list.
  Future<void> moveShortcut(AppModule module, int to) async {
    final List<AppModule> shortcuts = state.shortcuts.toList();
    if (!shortcuts.remove(module)) return;
    shortcuts.insert(to.clamp(0, shortcuts.length), module);
    await _saveShortcuts(shortcuts);
  }

  /// Shows or hides one count of "Ungelesen & Aufgaben".
  Future<void> setCountShown(StartCount count, bool shown) async {
    state = state.withCounts(<StartCount>[
      ...state.counts.where((StartCount c) => c != count),
      if (shown) count,
    ]);
    await _store.setStringList(
      PreferenceKeys.startCounts,
      state.countsToStorage(),
    );
  }

  Future<void> _saveShortcuts(List<AppModule> next) async {
    state = state.withShortcuts(next);
    await _store.setStringList(
      PreferenceKeys.startShortcuts,
      state.shortcutsToStorage(),
    );
  }

  Future<void> _saveBlocks(StartLayout next) async {
    state = next;
    await _store.setStringList(
      PreferenceKeys.startBlocks,
      next.blocksToStorage(),
    );
  }
}

final NotifierProvider<StartLayoutController, StartLayout> startLayoutProvider =
    NotifierProvider<StartLayoutController, StartLayout>(
      StartLayoutController.new,
    );
