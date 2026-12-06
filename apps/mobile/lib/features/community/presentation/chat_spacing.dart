// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../core/theme/app_dimensions.dart';
import '../domain/chat_look.dart';

/// The spacing behind each [ChatDensity], from the app's spacing scale.
/// Standard is what the chat always had; the other two step around it.
@immutable
class ChatSpacing {
  const ChatSpacing._({
    required this.runGap,
    required this.messageGap,
    required this.bubblePadding,
    required this.rowVertical,
    required this.avatar,
    required this.sectionHeading,
  });

  static const ChatSpacing _comfortable = ChatSpacing._(
    runGap: AppSpacing.lg,
    messageGap: AppSpacing.xs,
    bubblePadding: EdgeInsets.symmetric(
      horizontal: AppSpacing.md + AppSpacing.xxs,
      vertical: AppSpacing.sm + AppSpacing.xxs,
    ),
    rowVertical: AppSpacing.md + AppSpacing.xxs,
    avatar: AppSizes.listAvatar + AppSpacing.sm,
    sectionHeading: AppSpacing.xxl + AppSpacing.md,
  );

  static const ChatSpacing _standard = ChatSpacing._(
    runGap: AppSpacing.md,
    messageGap: AppSpacing.xxs,
    bubblePadding: EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
    rowVertical: AppSpacing.sm + AppSpacing.xxs,
    avatar: AppSizes.listAvatar,
    sectionHeading: AppSpacing.xxl + AppSpacing.xs,
  );

  static const ChatSpacing _compact = ChatSpacing._(
    runGap: AppSpacing.sm,
    messageGap: AppSpacing.xxs,
    bubblePadding: EdgeInsets.symmetric(
      horizontal: AppSpacing.sm + AppSpacing.xxs,
      vertical: AppSpacing.xs + AppSpacing.xxs,
    ),
    rowVertical: AppSpacing.sm,
    avatar: AppSizes.listAvatar - AppSpacing.sm,
    sectionHeading: AppSpacing.xxl,
  );

  static ChatSpacing of(ChatDensity density) => switch (density) {
    ChatDensity.comfortable => _comfortable,
    ChatDensity.standard => _standard,
    ChatDensity.compact => _compact,
  };

  /// Above a run of messages from one sender.
  final double runGap;

  /// Between messages within a run.
  final double messageGap;

  /// Inside a bubble.
  final EdgeInsets bubblePadding;

  /// Above and below a row of the chat list.
  final double rowVertical;

  /// The picture in a row of the chat list.
  final double avatar;

  /// How tall a section heading of the chat list is drawn. Below
  /// [AppSizes.minTouchTarget]: its tap reaches up into the row above, so
  /// the target stays a full finger tall while the list stays tight.
  final double sectionHeading;
}
