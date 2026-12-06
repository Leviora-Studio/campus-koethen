// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// The parts of `ocs.data.capabilities.spreed` the app decides on.
///
/// A missing feature hides the action that needs it instead of failing
/// (`docs/community-groups.md` § 6.3, checked on start).
@immutable
class TalkCapabilities {
  const TalkCapabilities({
    required this.features,
    this.descriptionLength = 2000,
    this.chatMaxLength = 32000,
    this.canCreate = true,
    this.attachmentsAllowed = true,
    this.attachmentsFolder = '/Talk',
    this.notificationsAvailable = false,
    this.hasUserStatus = false,
    this.userStatusEmoji = false,
    this.userStatusBusy = false,
  });

  /// No Talk at all on the instance.
  static const TalkCapabilities none = TalkCapabilities(features: <String>{});

  final Set<String> features;
  final int descriptionLength;
  final int chatMaxLength;
  final bool canCreate;
  final bool attachmentsAllowed;
  final String attachmentsFolder;
  final bool notificationsAvailable;

  /// Nextcloud's `user_status` app is on: the own status can be set and the
  /// status of others is shown.
  final bool hasUserStatus;

  /// Status messages may carry an emoji (`supports_emoji`).
  final bool userStatusEmoji;

  /// "Busy" is a state of its own (`supports_busy`, Nextcloud 30+).
  final bool userStatusBusy;

  bool has(String feature) => features.contains(feature);

  bool get isAvailable => features.isNotEmpty;
  bool get canListOpenRooms => has('listable-rooms');
  bool get canEditDescription => has('room-description');
  bool get canSetDefaultPermissions => has('conversation-permissions');
  bool get hasReactPermission => has('react-permission');
  bool get canSetAvatar => has('avatar');
  bool get canCreateGroups => canCreate && has('listable-rooms');
  bool get canReact => has('reactions');
  bool get canEditMessages => has('edit-messages');
  bool get canDeleteMessages => has('delete-messages');
  bool get canReply => has('chat-replies');
  bool get canSetReadMarker => has('chat-read-marker');
  bool get canSendSilently => has('silent-send');
  bool get canRemind => has('remind-me-later');

  /// Talk tells how far everyone has read (`X-Chat-Last-Common-Read`).
  bool get hasReadStatus => has('chat-read-status');
  bool get canFavorite => has('favorites');
  bool get canArchive => has('archived-conversations-v2');

  /// Sections of the chat list as Talk's own conversation tags.
  bool get canTagConversations => has('conversation-tags');
  bool get canSetNotificationLevel => has('notification-levels');
  bool get canShareFiles => attachmentsAllowed && has('chat-v2');

  @override
  bool operator ==(Object other) =>
      other is TalkCapabilities &&
      other.features.length == features.length &&
      other.features.containsAll(features) &&
      other.descriptionLength == descriptionLength &&
      other.chatMaxLength == chatMaxLength &&
      other.canCreate == canCreate &&
      other.attachmentsAllowed == attachmentsAllowed &&
      other.attachmentsFolder == attachmentsFolder &&
      other.notificationsAvailable == notificationsAvailable &&
      other.hasUserStatus == hasUserStatus &&
      other.userStatusEmoji == userStatusEmoji &&
      other.userStatusBusy == userStatusBusy;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(features),
    descriptionLength,
    chatMaxLength,
    canCreate,
    attachmentsAllowed,
    attachmentsFolder,
    notificationsAvailable,
    hasUserStatus,
    userStatusEmoji,
    userStatusBusy,
  );
}
