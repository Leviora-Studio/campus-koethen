// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'community_folders.dart';
import 'talk_room.dart';
import 'talk_tags.dart';

/// The tabs above the chat list.
enum ChatKind {
  all,
  people,
  groups;

  bool matches(TalkRoom room) => switch (this) {
    ChatKind.all => true,
    ChatKind.people =>
      room.type == TalkRoomType.oneToOne ||
          room.type == TalkRoomType.formerOneToOne,
    ChatKind.groups => room.type.isGroupLike,
  };
}

enum ChatSort {
  activity('activity'),
  name('name'),
  unreadFirst('unread');

  const ChatSort(this.storageValue);

  final String storageValue;

  static ChatSort fromStorage(String? value) {
    for (final ChatSort sort in values) {
      if (sort.storageValue == value) return sort;
    }
    return activity;
  }
}

/// What the filter button sets: order and which chats are shown.
@immutable
class ChatListOptions {
  const ChatListOptions({
    this.sort = ChatSort.activity,
    this.favoritesFirst = true,
    this.unreadOnly = false,
  });

  final ChatSort sort;
  final bool favoritesFirst;
  final bool unreadOnly;

  bool get isDefault => this == const ChatListOptions();

  ChatListOptions copyWith({
    ChatSort? sort,
    bool? favoritesFirst,
    bool? unreadOnly,
  }) => ChatListOptions(
    sort: sort ?? this.sort,
    favoritesFirst: favoritesFirst ?? this.favoritesFirst,
    unreadOnly: unreadOnly ?? this.unreadOnly,
  );

  @override
  bool operator ==(Object other) =>
      other is ChatListOptions &&
      other.sort == sort &&
      other.favoritesFirst == favoritesFirst &&
      other.unreadOnly == unreadOnly;

  @override
  int get hashCode => Object.hash(sort, favoritesFirst, unreadOnly);
}

/// Where chats are listed. Talk keeps archived chats out of the list, in
/// an archive of their own, as on the web.
enum ChatScope {
  /// The chat list: archived chats only turn up in a search, so a search
  /// never misses one.
  list,

  /// The archive: archived chats only.
  archive,

  /// Every chat, for pickers that offer all of them.
  everything;

  bool admits(TalkRoom room, {required bool searching}) => switch (this) {
    ChatScope.list => searching || !room.isArchived,
    ChatScope.archive => room.isArchived,
    ChatScope.everything => true,
  };
}

/// The chats of one tab in [scope], matching [query] by name, in the chosen
/// order.
List<TalkRoom> filterChats(
  Iterable<TalkRoom> rooms, {
  required ChatKind kind,
  required String query,
  required ChatListOptions options,
  ChatScope scope = ChatScope.list,
}) {
  final String needle = query.trim().toLowerCase();
  final List<TalkRoom> result = <TalkRoom>[
    for (final TalkRoom r in rooms)
      if (kind.matches(r) &&
          scope.admits(r, searching: needle.isNotEmpty) &&
          (!options.unreadOnly || r.unreadMessages > 0 || r.unreadMention) &&
          (needle.isEmpty || r.displayName.toLowerCase().contains(needle)))
        r,
  ];
  int byName(TalkRoom a, TalkRoom b) =>
      a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  int byActivity(TalkRoom a, TalkRoom b) {
    final DateTime? x = a.lastActivity, y = b.lastActivity;
    if (x != null && y != null && x != y) return y.compareTo(x);
    if ((x == null) != (y == null)) return x == null ? 1 : -1;
    return byName(a, b);
  }

  bool unread(TalkRoom r) => r.unreadMessages > 0 || r.unreadMention;
  result.sort((TalkRoom a, TalkRoom b) {
    if (options.favoritesFirst && a.isFavorite != b.isFavorite) {
      return a.isFavorite ? -1 : 1;
    }
    return switch (options.sort) {
      ChatSort.activity => byActivity(a, b),
      ChatSort.name => byName(a, b),
      ChatSort.unreadFirst =>
        unread(a) != unread(b) ? (unread(a) ? -1 : 1) : byActivity(a, b),
    };
  });
  return result;
}

/// What the archive entry above the chat list shows: how many chats are
/// archived and how many of them have something unread.
({int count, int unread}) archiveSummary(Iterable<TalkRoom> rooms) {
  int count = 0, unread = 0;
  for (final TalkRoom r in rooms.where((TalkRoom r) => r.isArchived)) {
    count++;
    if (r.unreadMessages > 0 || r.unreadMention) unread++;
  }
  return (count: count, unread: unread);
}

/// How many chats of [kind] have something unread (archived ones excluded).
int unreadChatCount(Iterable<TalkRoom> rooms, ChatKind kind) => rooms
    .where(
      (TalkRoom r) =>
          kind.matches(r) &&
          !r.isArchived &&
          (r.unreadMessages > 0 || r.unreadMention),
    )
    .length;

/// One section of the list as shown: one of Talk's tags or, without any
/// own tag, the plain list (`id == null`).
@immutable
class ChatSectionView {
  const ChatSectionView({
    required this.id,
    required this.name,
    required this.rooms,
    required this.collapsed,
    this.kind,
  });

  final String? id;

  /// The name of an own section; `null` for the built-in ones and the plain
  /// list, which the UI names.
  final String? name;
  final List<TalkRoom> rooms;
  final bool collapsed;

  /// `null` for the plain list.
  final TalkTagKind? kind;

  bool get showsHeading => id != null;
  bool get isUserSection => kind == TalkTagKind.custom;
}

/// Splits [rooms] (already filtered and sorted) into sections the way Talk
/// on the web does: "favorites" holds the chats with a star, each own tag
/// its chats (a chat can sit in several), "other" the chats neither
/// favourite nor tagged. While no own tag holds a chat the list stays one
/// list.
///
/// A section without chats in [rooms] is not shown: an own tag nobody uses
/// keeps its place in Talk's order and comes back once a chat is added
/// ("Schlagworte verwalten" lists it meanwhile).
List<ChatSectionView> buildChatSections({
  required List<TalkRoom> rooms,
  required ChatFolders folders,
}) {
  if (!folders.hasSections) {
    return <ChatSectionView>[
      ChatSectionView(id: null, name: null, rooms: rooms, collapsed: false),
    ];
  }
  List<TalkRoom> roomsOf(ChatFolder f) => <TalkRoom>[
    for (final TalkRoom r in rooms)
      if (_holds(f, r, folders)) r,
  ];
  return <ChatSectionView>[
    for (final ChatFolder f in folders.folders)
      if (roomsOf(f) case final List<TalkRoom> inside when inside.isNotEmpty)
        ChatSectionView(
          id: f.id,
          name: f.isCustom ? f.name : null,
          kind: f.kind,
          rooms: inside,
          collapsed: folders.isCollapsed(f.id),
        ),
  ];
}

/// Whether section [f] holds [room], as Talk on the web sorts them.
bool _holds(ChatFolder f, TalkRoom room, ChatFolders folders) =>
    switch (f.kind) {
      TalkTagKind.favorites => room.isFavorite,
      TalkTagKind.other =>
        !room.isFavorite && folders.foldersOf(room.token).isEmpty,
      TalkTagKind.custom =>
        folders.assignments[room.token]?.contains(f.id) ?? false,
    };

/// Section id → how many of [rooms] it holds, every section listed, unused
/// ones with 0. Archived chats are not counted, as the list hides them.
Map<String, int> chatCountsBySection(
  Iterable<TalkRoom> rooms,
  ChatFolders folders,
) => <String, int>{
  for (final ChatFolder f in folders.folders)
    f.id: rooms
        .where((TalkRoom r) => !r.isArchived && _holds(f, r, folders))
        .length,
};
