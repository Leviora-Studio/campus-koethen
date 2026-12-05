// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// A personal folder for chats. Exists only on this device (§ 7.2).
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

/// The folders and which chat (by Talk token) sits in which folder.
///
/// Immutable; every operation returns a new value. A chat without an
/// assignment is "without folder". Stored only in the encrypted Talk cache.
@immutable
class ChatFolders {
  const ChatFolders({
    this.folders = const <ChatFolder>[],
    this.assignments = const <String, String>{},
  });

  static const ChatFolders empty = ChatFolders();
  static const int maxNameLength = 60;
  static const int maxFolders = 50;

  final List<ChatFolder> folders;

  /// Talk token → folder id.
  final Map<String, String> assignments;

  String? folderOf(String token) => assignments[token];

  ChatFolders create(String name, {required String id}) {
    if (folders.length >= maxFolders) {
      throw const ChatFolderException(ChatFolderFailure.tooMany);
    }
    final String checked = _checkName(name, exceptId: null);
    return ChatFolders(
      folders: List<ChatFolder>.unmodifiable(<ChatFolder>[
        ...folders,
        ChatFolder(id: id, name: checked),
      ]),
      assignments: assignments,
    );
  }

  ChatFolders rename(String id, String name) {
    final String checked = _checkName(name, exceptId: id);
    return ChatFolders(
      folders: List<ChatFolder>.unmodifiable(<ChatFolder>[
        for (final ChatFolder folder in folders)
          folder.id == id ? ChatFolder(id: id, name: checked) : folder,
      ]),
      assignments: assignments,
    );
  }

  /// Deletes the folder; its chats go back to "without folder".
  ChatFolders delete(String id) => ChatFolders(
    folders: List<ChatFolder>.unmodifiable(
      folders.where((ChatFolder f) => f.id != id),
    ),
    assignments: Map<String, String>.unmodifiable(
      Map<String, String>.of(assignments)
        ..removeWhere((String _, String folder) => folder == id),
    ),
  );

  /// Puts a chat into a folder, or back to "without folder" with `null`.
  ChatFolders assign(String token, String? folderId) {
    final Map<String, String> next = Map<String, String>.of(assignments);
    if (folderId == null || !folders.any((ChatFolder f) => f.id == folderId)) {
      next.remove(token);
    } else {
      next[token] = folderId;
    }
    return ChatFolders(
      folders: folders,
      assignments: Map<String, String>.unmodifiable(next),
    );
  }

  /// Forgets chats that are no longer among [memberTokens] (left/deleted).
  ChatFolders prune(Set<String> memberTokens) {
    if (assignments.keys.every(memberTokens.contains)) return this;
    return ChatFolders(
      folders: folders,
      assignments: Map<String, String>.unmodifiable(
        Map<String, String>.of(assignments)..removeWhere(
          (String token, String _) => !memberTokens.contains(token),
        ),
      ),
    );
  }

  /// Groups [tokens] by folder id; `null` is "without folder".
  Map<String?, List<String>> group(Iterable<String> tokens) {
    final Map<String?, List<String>> result = <String?, List<String>>{
      for (final ChatFolder folder in folders) folder.id: <String>[],
      null: <String>[],
    };
    for (final String token in tokens) {
      result[assignments[token]]!.add(token);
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
    'v': 1,
    'folders': <Object?>[
      for (final ChatFolder f in folders)
        <String, Object?>{'id': f.id, 'name': f.name},
    ],
    'assignments': assignments,
  };

  /// Decodes cached folders; anything malformed is dropped, never thrown.
  static ChatFolders fromJson(Object? json) {
    if (json is! Map || json['v'] != 1) return empty;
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
        if (result.folders.any((ChatFolder f) => f.id == id)) continue;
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
        final Object? folder = entry.value;
        if (token is String && token.length <= 64 && folder is String) {
          result = result.assign(token, folder);
        }
      }
    }
    return result;
  }

  @override
  bool operator ==(Object other) {
    if (other is! ChatFolders ||
        other.folders.length != folders.length ||
        other.assignments.length != assignments.length) {
      return false;
    }
    for (var i = 0; i < folders.length; i++) {
      if (other.folders[i] != folders[i]) return false;
    }
    return assignments.entries.every(
      (MapEntry<String, String> e) => other.assignments[e.key] == e.value,
    );
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(folders),
    Object.hashAllUnordered(
      assignments.entries.map(
        (MapEntry<String, String> e) => Object.hash(e.key, e.value),
      ),
    ),
  );
}
