// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import 'community_folders.dart';
import 'talk_room.dart';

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
    this.showArchived = false,
    this.unreadOnly = false,
  });

  final ChatSort sort;
  final bool favoritesFirst;
  final bool showArchived;
  final bool unreadOnly;

  bool get isDefault => this == const ChatListOptions();

  ChatListOptions copyWith({
    ChatSort? sort,
    bool? favoritesFirst,
    bool? showArchived,
    bool? unreadOnly,
  }) => ChatListOptions(
    sort: sort ?? this.sort,
    favoritesFirst: favoritesFirst ?? this.favoritesFirst,
    showArchived: showArchived ?? this.showArchived,
    unreadOnly: unreadOnly ?? this.unreadOnly,
  );

  @override
  bool operator ==(Object other) =>
      other is ChatListOptions &&
      other.sort == sort &&
      other.favoritesFirst == favoritesFirst &&
      other.showArchived == showArchived &&
      other.unreadOnly == unreadOnly;

  @override
  int get hashCode =>
      Object.hash(sort, favoritesFirst, showArchived, unreadOnly);
}

/// The chats of one tab, matching [query] by name, in the chosen order.
List<TalkRoom> filterChats(
  Iterable<TalkRoom> rooms, {
  required ChatKind kind,
  required String query,
  required ChatListOptions options,
}) {
  final String needle = query.trim().toLowerCase();
  final List<TalkRoom> result = <TalkRoom>[
    for (final TalkRoom r in rooms)
      if (kind.matches(r) &&
          (options.showArchived || !r.isArchived) &&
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

/// How many chats of [kind] have something unread (archived ones excluded).
int unreadChatCount(Iterable<TalkRoom> rooms, ChatKind kind) => rooms
    .where(
      (TalkRoom r) =>
          kind.matches(r) &&
          !r.isArchived &&
          (r.unreadMessages > 0 || r.unreadMention),
    )
    .length;

/// One section of the list as shown: a user section, "Weitere Chats"
/// ([ChatFolders.unfiledId]) or, without any sections, the plain list
/// (`id == null`).
@immutable
class ChatSectionView {
  const ChatSectionView({
    required this.id,
    required this.name,
    required this.rooms,
    required this.collapsed,
  });

  final String? id;

  /// `null` for "Weitere Chats" and the plain list; the UI names them.
  final String? name;
  final List<TalkRoom> rooms;
  final bool collapsed;

  bool get showsHeading => id != null;
  bool get isUserSection => id != null && id != ChatFolders.unfiledId;
}

/// Splits [rooms] (already filtered and sorted) into sections.
///
/// [narrowed] — a tab, a search or "only unread" is active: sections left
/// without chats disappear. In the plain view an empty section stays so it
/// can be filled.
List<ChatSectionView> buildChatSections({
  required List<TalkRoom> rooms,
  required ChatFolders folders,
  required bool narrowed,
}) {
  if (folders.folders.isEmpty) {
    return <ChatSectionView>[
      ChatSectionView(id: null, name: null, rooms: rooms, collapsed: false),
    ];
  }
  final Map<String, TalkRoom> byToken = <String, TalkRoom>{
    for (final TalkRoom r in rooms) r.token: r,
  };
  final Map<String?, List<String>> grouped = folders.group(byToken.keys);
  List<TalkRoom> resolve(String? id) => <TalkRoom>[
    for (final String token in grouped[id] ?? const <String>[]) byToken[token]!,
  ];
  final List<ChatSectionView> result = <ChatSectionView>[
    for (final ChatFolder f in folders.folders)
      ChatSectionView(
        id: f.id,
        name: f.name,
        rooms: resolve(f.id),
        collapsed: folders.isCollapsed(f.id),
      ),
  ];
  final List<TalkRoom> unfiled = resolve(null);
  return <ChatSectionView>[
    for (final ChatSectionView s in result)
      if (!narrowed || s.rooms.isNotEmpty) s,
    if (unfiled.isNotEmpty)
      ChatSectionView(
        id: ChatFolders.unfiledId,
        name: null,
        rooms: unfiled,
        collapsed: folders.isCollapsed(ChatFolders.unfiledId),
      ),
  ];
}
