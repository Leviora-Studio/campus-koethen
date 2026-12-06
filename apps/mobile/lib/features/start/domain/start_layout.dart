// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';

import '../../../app/app_modules.dart';

/// One block of the Start page.
enum StartBlock {
  shortcuts('shortcuts'),
  today('today'),
  canteenToday('canteen-today'),
  unreadTodos('unread-todos');

  const StartBlock(this.storageValue);

  /// Stable identifier written to local storage, never the enum index.
  final String storageValue;

  static StartBlock? fromStorage(String value) {
    for (final StartBlock block in StartBlock.values) {
      if (block.storageValue == value) return block;
    }
    return null;
  }
}

/// Which blocks the Start page shows, in which order, and which areas its
/// shortcuts open.
///
/// Read through [StartLayout.fromStorage], which repairs instead of failing:
/// unknown ids, duplicates and Start itself as a shortcut are dropped.
@immutable
class StartLayout {
  const StartLayout._({required this.blocks, required this.shortcuts});

  /// The blocks shown, top to bottom.
  final List<StartBlock> blocks;

  /// The areas the shortcuts open, in their order.
  final List<AppModule> shortcuts;

  /// Two rows of four.
  static const int maxShortcuts = 8;

  static const StartLayout defaults = StartLayout._(
    blocks: StartBlock.values,
    shortcuts: <AppModule>[
      AppModule.calendar,
      AppModule.timetable,
      AppModule.canteen,
      AppModule.campusMap,
      AppModule.moodle,
      AppModule.grades,
      AppModule.nextcloud,
      AppModule.todos,
    ],
  );

  /// `null` for a list never stored; an empty list is the user's choice.
  factory StartLayout.fromStorage({
    required List<String>? blocks,
    required List<String>? shortcuts,
  }) => StartLayout._(
    blocks: blocks == null
        ? defaults.blocks
        : _distinct(blocks.map(StartBlock.fromStorage)),
    shortcuts: shortcuts == null
        ? defaults.shortcuts
        : _shortcuts(shortcuts.map(AppModule.fromStorage)),
  );

  static List<T> _distinct<T extends Object>(Iterable<T?> values) =>
      List<T>.unmodifiable(values.whereType<T>().toSet());

  static List<AppModule> _shortcuts(Iterable<AppModule?> modules) =>
      List<AppModule>.unmodifiable(
        _distinct(
          modules,
        ).where((AppModule m) => m != AppModule.start).take(maxShortcuts),
      );

  /// The blocks not shown, in catalogue order.
  List<StartBlock> get hiddenBlocks => StartBlock.values
      .where((StartBlock b) => !blocks.contains(b))
      .toList(growable: false);

  StartLayout withBlocks(Iterable<StartBlock> next) =>
      StartLayout._(blocks: _distinct(next), shortcuts: shortcuts);

  StartLayout withShortcuts(Iterable<AppModule> next) =>
      StartLayout._(blocks: blocks, shortcuts: _shortcuts(next));

  List<String> blocksToStorage() =>
      blocks.map((StartBlock b) => b.storageValue).toList(growable: false);

  List<String> shortcutsToStorage() =>
      shortcuts.map((AppModule m) => m.storageValue).toList(growable: false);

  @override
  bool operator ==(Object other) =>
      other is StartLayout &&
      listEquals(other.blocks, blocks) &&
      listEquals(other.shortcuts, shortcuts);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(blocks), Object.hashAll(shortcuts));
}
