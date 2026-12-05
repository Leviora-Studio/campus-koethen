// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// A personal section ("Abschnitt") of the chat list. Exists only on this
/// device (§ 7.2). The code keeps the older name "folder".
@immutable
class ChatFolder {
  const ChatFolder({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is ChatFolder && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

enum ChatFolderFailure { emptyName, nameTooLong, duplicateName, tooMany }

class ChatFolderException implements Exception {
  const ChatFolderException(this.reason);

  final ChatFolderFailure reason;

  @override
  String toString() => 'ChatFolderException(${reason.name})';
}

/// The sections, their order, which chats (by Talk token) sit in which
/// sections, and which sections are collapsed.
///
/// Immutable; every operation returns a new value. A chat can sit in several
/// sections; a chat in none is shown under "Weitere Chats". Stored only in
/// the encrypted Talk cache.
@immutable
class ChatFolders {
  const ChatFolders({
    this.folders = const <ChatFolder>[],
    this.assignments = const <String, Set<String>>{},
    this.collapsed = const <String>{},
  });

  static const ChatFolders empty = ChatFolders();
  static const int maxNameLength = 60;
  static const int maxFolders = 50;

  /// Key of the built-in "Weitere Chats" section in [collapsed].
  static const String unfiledId = '';

  /// In display order.
  final List<ChatFolder> folders;

  /// Talk token → ids of its sections. Never holds an empty set.
  final Map<String, Set<String>> assignments;

  /// Ids of collapsed sections, [unfiledId] included.
  final Set<String> collapsed;

  bool _exists(String id) => folders.any((ChatFolder f) => f.id == id);

  /// The sections of [token], in section order.
  List<String> foldersOf(String token) {
    final Set<String> ids = assignments[token] ?? const <String>{};
    return <String>[
      for (final ChatFolder f in folders)
        if (ids.contains(f.id)) f.id,
    ];
  }

  bool isCollapsed(String id) => collapsed.contains(id);

  ChatFolders _copy({
    List<ChatFolder>? folders,
    Map<String, Set<String>>? assignments,
    Set<String>? collapsed,
  }) => ChatFolders(
    folders: folders == null
        ? this.folders
        : List<ChatFolder>.unmodifiable(folders),
    assignments: assignments == null
        ? this.assignments
        : Map<String, Set<String>>.unmodifiable(<String, Set<String>>{
            for (final MapEntry<String, Set<String>> e in assignments.entries)
              if (e.value.isNotEmpty) e.key: Set<String>.unmodifiable(e.value),
          }),
    collapsed: collapsed == null
        ? this.collapsed
        : Set<String>.unmodifiable(collapsed),
  );

  Map<String, Set<String>> _mutableAssignments() => <String, Set<String>>{
    for (final MapEntry<String, Set<String>> e in assignments.entries)
      e.key: Set<String>.of(e.value),
  };

  ChatFolders create(String name, {required String id}) {
    if (folders.length >= maxFolders) {
      throw const ChatFolderException(ChatFolderFailure.tooMany);
    }
    final String checked = _checkName(name, exceptId: null);
    return _copy(
      folders: <ChatFolder>[
        ...folders,
        ChatFolder(id: id, name: checked),
      ],
    );
  }

  ChatFolders rename(String id, String name) {
    final String checked = _checkName(name, exceptId: id);
    return _copy(
      folders: <ChatFolder>[
        for (final ChatFolder folder in folders)
          folder.id == id ? ChatFolder(id: id, name: checked) : folder,
      ],
    );
  }

  /// Deletes the section; chats only in it go back to "Weitere Chats".
  ChatFolders delete(String id) => _copy(
    folders: folders.where((ChatFolder f) => f.id != id).toList(),
    assignments: _mutableAssignments()
      ..forEach((String _, Set<String> ids) => ids.remove(id)),
    collapsed: Set<String>.of(collapsed)..remove(id),
  );

  /// Adds a chat to a section; an unknown section changes nothing.
  ChatFolders add(String token, String folderId) {
    if (!_exists(folderId)) return this;
    return _copy(
      assignments: _mutableAssignments()
        ..putIfAbsent(token, () => <String>{}).add(folderId),
    );
  }

  ChatFolders remove(String token, String folderId) =>
      _copy(assignments: _mutableAssignments()..[token]?.remove(folderId));

  /// Puts a chat into exactly [folderIds]; unknown ids are ignored.
  ChatFolders setMembership(String token, Iterable<String> folderIds) => _copy(
    assignments: _mutableAssignments()
      ..[token] = <String>{
        for (final String id in folderIds)
          if (_exists(id)) id,
      },
  );

  /// Moves a section one place up or down; the ends stay where they are.
  ChatFolders move(String id, {required bool up}) {
    final int from = folders.indexWhere((ChatFolder f) => f.id == id);
    final int to = up ? from - 1 : from + 1;
    if (from < 0 || to < 0 || to >= folders.length) return this;
    final List<ChatFolder> next = List<ChatFolder>.of(folders);
    final ChatFolder moved = next.removeAt(from);
    next.insert(to, moved);
    return _copy(folders: next);
  }

  ChatFolders toggleCollapsed(String id) {
    final Set<String> next = Set<String>.of(collapsed);
    if (!next.remove(id)) next.add(id);
    return _copy(collapsed: next);
  }

  /// Collapses or expands every section, "Weitere Chats" included.
  ChatFolders setAllCollapsed(bool value) => _copy(
    collapsed: value
        ? <String>{unfiledId, for (final ChatFolder f in folders) f.id}
        : const <String>{},
  );

  /// Forgets chats that are no longer among [memberTokens] (left/deleted).
  ChatFolders prune(Set<String> memberTokens) {
    if (assignments.keys.every(memberTokens.contains)) return this;
    return _copy(
      assignments: _mutableAssignments()
        ..removeWhere(
          (String token, Set<String> _) => !memberTokens.contains(token),
        ),
    );
  }

  /// Groups [tokens] by section id, keeping their order; `null` holds the
  /// chats in no section. A chat appears once in each of its sections.
  Map<String?, List<String>> group(Iterable<String> tokens) {
    final Map<String?, List<String>> result = <String?, List<String>>{
      for (final ChatFolder folder in folders) folder.id: <String>[],
      null: <String>[],
    };
    for (final String token in tokens) {
      final List<String> ids = foldersOf(token);
      if (ids.isEmpty) {
        result[null]!.add(token);
      } else {
        for (final String id in ids) {
          result[id]!.add(token);
        }
      }
    }
    return result;
  }

  String _checkName(String name, {required String? exceptId}) {
    final String trimmed = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) {
      throw const ChatFolderException(ChatFolderFailure.emptyName);
    }
    if (trimmed.length > maxNameLength) {
      throw const ChatFolderException(ChatFolderFailure.nameTooLong);
    }
    final String lower = trimmed.toLowerCase();
    if (folders.any(
      (ChatFolder f) => f.id != exceptId && f.name.toLowerCase() == lower,
    )) {
      throw const ChatFolderException(ChatFolderFailure.duplicateName);
    }
    return trimmed;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'v': 2,
    'folders': <Object?>[
      for (final ChatFolder f in folders)
        <String, Object?>{'id': f.id, 'name': f.name},
    ],
    'assignments': <String, Object?>{
      for (final String token in assignments.keys) token: foldersOf(token),
    },
    'collapsed': collapsed.toList(),
  };

  /// Decodes cached sections; anything malformed is dropped, never thrown.
  /// Version 1 put each chat into at most one folder.
  static ChatFolders fromJson(Object? json) {
    if (json is! Map) return empty;
    final Object? version = json['v'];
    if (version != 1 && version != 2) return empty;
    var result = empty;
    final Object? rawFolders = json['folders'];
    if (rawFolders is List) {
      for (final Object? raw in rawFolders.take(maxFolders)) {
        if (raw is! Map) continue;
        final Object? id = raw['id'];
        final Object? name = raw['name'];
        if (id is! String || id.isEmpty || id.length > 64 || name is! String) {
          continue;
        }
        if (result._exists(id)) continue;
        try {
          result = result.create(name, id: id);
        } on ChatFolderException {
          continue;
        }
      }
    }
    final Object? rawAssignments = json['assignments'];
    if (rawAssignments is Map) {
      for (final MapEntry<Object?, Object?> entry in rawAssignments.entries) {
        final Object? token = entry.key;
        if (token is! String || token.length > 64) continue;
        final Object? value = entry.value;
        final Iterable<Object?> ids = value is List
            ? value.take(maxFolders)
            : <Object?>[value];
        for (final Object? id in ids) {
          if (id is String) result = result.add(token, id);
        }
      }
    }
    final Object? rawCollapsed = json['collapsed'];
    if (rawCollapsed is List) {
      result = result._copy(
        collapsed: <String>{
          for (final Object? id in rawCollapsed.take(maxFolders + 1))
            if (id is String && (id == unfiledId || result._exists(id))) id,
        },
      );
    }
    return result;
  }

  @override
  bool operator ==(Object other) {
    if (other is! ChatFolders ||
        other.folders.length != folders.length ||
        other.assignments.length != assignments.length ||
        other.collapsed.length != collapsed.length ||
        !other.collapsed.containsAll(collapsed)) {
      return false;
    }
    for (var i = 0; i < folders.length; i++) {
      if (other.folders[i] != folders[i]) return false;
    }
    return assignments.entries.every((MapEntry<String, Set<String>> e) {
      final Set<String>? theirs = other.assignments[e.key];
      return theirs != null &&
          theirs.length == e.value.length &&
          theirs.containsAll(e.value);
    });
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(folders),
    Object.hashAllUnordered(
      assignments.entries.map(
        (MapEntry<String, Set<String>> e) =>
            Object.hash(e.key, Object.hashAllUnordered(e.value)),
      ),
    ),
    Object.hashAllUnordered(collapsed),
  );
}
