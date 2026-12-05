// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// Talk's own limits for conversation tags (`ConversationTagService`).
const int kMaxCustomTalkTags = 100;
const int kMaxTalkTagsPerConversation = 20;
const int kMaxTalkTagNameLength = 250;

/// A tag id as Talk issues it: a snowflake, digits only.
final RegExp _tagId = RegExp(r'^\d{1,20}$');

bool isValidTalkTagId(String id) => _tagId.hasMatch(id);

/// What a tag stands for. Talk creates [favorites] and [other] for every
/// account; they cannot be renamed or deleted, only moved and collapsed.
enum TalkTagKind {
  custom('custom'),

  /// Holds the chats marked as favourite.
  favorites('favorites'),

  /// Holds the chats that are neither favourite nor tagged.
  other('other');

  const TalkTagKind(this.value);

  final String value;

  static TalkTagKind? fromValue(Object? value) {
    for (final TalkTagKind kind in values) {
      if (kind.value == value) return kind;
    }
    return null;
  }
}

/// One conversation tag ("Schlagwort") of the signed-in account, stored by
/// Talk on the instance and shown as a section of the chat list
/// (`docs/community-groups.md` § 7.2).
@immutable
class TalkTag {
  const TalkTag({
    required this.id,
    required this.name,
    this.kind = TalkTagKind.custom,
    this.sortOrder = 0,
    this.collapsed = false,
  });

  final String id;

  /// Talk's name; for the built-in tags the app shows its own label.
  final String name;
  final TalkTagKind kind;
  final int sortOrder;
  final bool collapsed;

  bool get isCustom => kind == TalkTagKind.custom;

  TalkTag copyWith({String? name, int? sortOrder, bool? collapsed}) => TalkTag(
    id: id,
    name: name ?? this.name,
    kind: kind,
    sortOrder: sortOrder ?? this.sortOrder,
    collapsed: collapsed ?? this.collapsed,
  );

  @override
  bool operator ==(Object other) =>
      other is TalkTag &&
      other.id == id &&
      other.name == name &&
      other.kind == kind &&
      other.sortOrder == sortOrder &&
      other.collapsed == collapsed;

  @override
  int get hashCode => Object.hash(id, name, kind, sortOrder, collapsed);
}
