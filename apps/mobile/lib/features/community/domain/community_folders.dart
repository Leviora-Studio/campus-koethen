// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'community_flags.dart';
import 'talk_room.dart';
import 'talk_tags.dart';

/// A section ("Abschnitt") of the chat list: one of Talk's conversation
/// tags (§ 7.2). The code keeps the older name "folder".
@immutable
class ChatFolder {
  const ChatFolder({
    required this.id,
    required this.name,
    this.kind = TalkTagKind.custom,
  });

  final String id;

  /// Talk's name; the UI labels the built-in sections itself.
  final String name;
  final TalkTagKind kind;

  bool get isCustom => kind == TalkTagKind.custom;

  @override
  bool operator ==(Object other) =>
      other is ChatFolder &&
      other.id == id &&
      other.name == name &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, name, kind);
}

enum ChatFolderFailure { emptyName, nameTooLong, duplicateName, tooMany }

class ChatFolderException implements Exception {
  const ChatFolderException(this.reason);

  final ChatFolderFailure reason;

  @override
  String toString() => 'ChatFolderException(${reason.name})';
}

/// The sections as the chat list shows them, read from Talk's tags and the
/// tag ids of each chat.
///
/// Talk keeps the tags per account on the instance, so they are the same in
/// Talk on the web. Besides the account's own tags Talk has two built-in
/// ones: "favorites" (the chats with a star) and "other" (chats neither
/// favourite nor tagged). Both can be moved and collapsed, not renamed or
/// deleted. Immutable.
@immutable
class ChatFolders {
  const ChatFolders({
    this.folders = const <ChatFolder>[],
    this.assignments = const <String, Set<String>>{},
    this.collapsed = const <String>{},
    this.available = true,
  });

  /// No tags loaded (yet).
  static const ChatFolders empty = ChatFolders();

  /// The instance has no conversation tags: no sections at all.
  static const ChatFolders unavailable = ChatFolders(available: false);

  /// Kept below Talk's 250 so a name fits a section heading.
  static const int maxNameLength = 60;

  /// Id of an "other" section Talk did not list (an old answer); it can be
  /// shown but not collapsed or moved on the server.
  static const String unfiledId = '';

  /// Every section in display order, built-in ones included.
  final List<ChatFolder> folders;

  /// Talk token → ids of its custom sections. Never holds an empty set.
  final Map<String, Set<String>> assignments;

  /// Ids of collapsed sections.
  final Set<String> collapsed;

  /// Whether the instance offers conversation tags.
  final bool available;

  factory ChatFolders.fromTalk(List<TalkTag> tags, Iterable<TalkRoom> rooms) {
    final List<TalkTag> sorted = List<TalkTag>.of(tags)
      ..sort((TalkTag a, TalkTag b) => a.sortOrder.compareTo(b.sortOrder));
    final List<ChatFolder> folders = <ChatFolder>[
      for (final TalkTag t in sorted)
        ChatFolder(id: t.id, name: t.name, kind: t.kind),
      if (!sorted.any((TalkTag t) => t.kind == TalkTagKind.other))
        const ChatFolder(id: unfiledId, name: '', kind: TalkTagKind.other),
    ];
    final Set<String> customIds = <String>{
      for (final TalkTag t in sorted)
        if (t.isCustom) t.id,
    };
    return ChatFolders(
      folders: List<ChatFolder>.unmodifiable(folders),
      assignments: Map<String, Set<String>>.unmodifiable(<String, Set<String>>{
        for (final TalkRoom room in rooms)
          if (room.tagIds.any(customIds.contains))
            room.token: Set<String>.unmodifiable(
              room.tagIds.where(customIds.contains),
            ),
      }),
      collapsed: Set<String>.unmodifiable(<String>{
        for (final TalkTag t in sorted)
          if (t.collapsed) t.id,
      }),
    );
  }

  /// The account's own sections, in display order.
  List<ChatFolder> get custom => <ChatFolder>[
    for (final ChatFolder f in folders)
      if (f.isCustom) f,
  ];

  /// The list is split into sections once a custom one holds a chat. An
  /// unused tag is not shown in the list.
  bool get hasSections => assignments.isNotEmpty;

  ChatFolder? folder(String id) {
    for (final ChatFolder f in folders) {
      if (f.id == id) return f;
    }
    return null;
  }

  /// The custom sections of [token], in section order.
  List<String> foldersOf(String token) {
    final Set<String> ids = assignments[token] ?? const <String>{};
    return <String>[
      for (final ChatFolder f in folders)
        if (ids.contains(f.id)) f.id,
    ];
  }

  bool isCollapsed(String id) => collapsed.contains(id);

  /// The trimmed name, or a [ChatFolderException] when it is empty, too long
  /// or taken by another custom section.
  String checkName(String name, {String? exceptId}) {
    final String trimmed = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) {
      throw const ChatFolderException(ChatFolderFailure.emptyName);
    }
    if (trimmed.length > maxNameLength) {
      throw const ChatFolderException(ChatFolderFailure.nameTooLong);
    }
    final String lower = trimmed.toLowerCase();
    if (folders.any(
      (ChatFolder f) =>
          f.isCustom && f.id != exceptId && f.name.toLowerCase() == lower,
    )) {
      throw const ChatFolderException(ChatFolderFailure.duplicateName);
    }
    return trimmed;
  }

  /// [checkName] for a new section, within Talk's limit of custom tags.
  String checkNew(String name) {
    if (custom.length >= kMaxCustomTalkTags) {
      throw const ChatFolderException(ChatFolderFailure.tooMany);
    }
    return checkName(name);
  }

  /// The order of every tag after moving [id] one place, or null at an end.
  List<String>? orderAfterMove(String id, {required bool up}) {
    final List<String> ids = <String>[
      for (final ChatFolder f in folders)
        if (f.id != unfiledId) f.id,
    ];
    final int from = ids.indexOf(id);
    final int to = up ? from - 1 : from + 1;
    if (from < 0 || to < 0 || to >= ids.length) return null;
    ids.insert(to, ids.removeAt(from));
    return ids;
  }

  @override
  bool operator ==(Object other) {
    if (other is! ChatFolders ||
        other.available != available ||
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
    available,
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

/// The sections earlier versions kept only on this device, read once to
/// move them to Talk's tags and then deleted.
@immutable
class LocalChatSections {
  const LocalChatSections._(
    this.names,
    this._byToken,
    this.collapsedNames,
    this.unfiledCollapsed,
  );

  /// Section names in their old order.
  final List<String> names;
  final Map<String, List<String>> _byToken;

  /// Talk tokens that sat in at least one section.
  Iterable<String> get tokens => _byToken.keys;

  final Set<String> collapsedNames;

  /// "Weitere Chats" was collapsed.
  final bool unfiledCollapsed;

  List<String> namesOf(String token) => _byToken[token] ?? const <String>[];

  /// Decodes the old cache entry (versions 1 and 2); anything malformed is
  /// dropped. Null when there is nothing to move.
  static LocalChatSections? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? version = json['v'];
    if (version != 1 && version != 2) return null;
    final Map<String, String> nameOf = <String, String>{};
    final Object? rawFolders = json['folders'];
    if (rawFolders is List) {
      for (final Object? raw in rawFolders.take(kMaxCustomTalkTags)) {
        if (raw is! Map) continue;
        final Object? id = raw['id'];
        final Object? name = raw['name'];
        if (id is! String || id.isEmpty || id.length > 64 || name is! String) {
          continue;
        }
        final String trimmed = name.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (trimmed.isEmpty ||
            trimmed.length > ChatFolders.maxNameLength ||
            nameOf.containsKey(id) ||
            nameOf.values.any(
              (String n) => n.toLowerCase() == trimmed.toLowerCase(),
            )) {
          continue;
        }
        nameOf[id] = trimmed;
      }
    }
    if (nameOf.isEmpty) return null;
    final List<String> order = nameOf.keys.toList();
    final Map<String, List<String>> byToken = <String, List<String>>{};
    final Object? rawAssignments = json['assignments'];
    if (rawAssignments is Map) {
      for (final MapEntry<Object?, Object?> entry in rawAssignments.entries) {
        final Object? token = entry.key;
        if (token is! String || !isValidTalkToken(token)) continue;
        final Object? value = entry.value;
        final Set<Object?> ids = value is List
            ? value.take(kMaxCustomTalkTags).toSet()
            : <Object?>{value};
        final List<String> names = <String>[
          for (final String id in order)
            if (ids.contains(id)) nameOf[id]!,
        ];
        if (names.isNotEmpty) byToken[token] = names;
      }
    }
    final Object? rawCollapsed = json['collapsed'];
    final Set<Object?> collapsed = rawCollapsed is List
        ? rawCollapsed.take(kMaxCustomTalkTags + 1).toSet()
        : const <Object?>{};
    return LocalChatSections._(
      List<String>.unmodifiable(nameOf.values),
      Map<String, List<String>>.unmodifiable(byToken),
      Set<String>.unmodifiable(<String>{
        for (final MapEntry<String, String> e in nameOf.entries)
          if (collapsed.contains(e.key)) e.value,
      }),
      collapsed.contains(ChatFolders.unfiledId),
    );
  }
}
