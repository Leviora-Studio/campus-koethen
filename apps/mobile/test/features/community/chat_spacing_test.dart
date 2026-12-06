// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/theme/app_dimensions.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';
import 'package:campus_koethen/features/community/presentation/chat_spacing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ChatSpacing comfortable = ChatSpacing.of(ChatDensity.comfortable);
  final ChatSpacing standard = ChatSpacing.of(ChatDensity.standard);
  final ChatSpacing compact = ChatSpacing.of(ChatDensity.compact);

  test('standard keeps the spacing the chat had before', () {
    expect(standard.runGap, AppSpacing.md);
    expect(standard.messageGap, AppSpacing.xxs);
    expect(standard.bubblePadding.horizontal, 2 * AppSpacing.md);
    expect(standard.bubblePadding.vertical, 2 * AppSpacing.sm);
    expect(standard.rowVertical, AppSpacing.sm + AppSpacing.xxs);
    expect(standard.avatar, AppSizes.listAvatar);
  });

  test('each step is tighter than the one before', () {
    for (final (ChatSpacing loose, ChatSpacing tight)
        in <(ChatSpacing, ChatSpacing)>[
          (comfortable, standard),
          (standard, compact),
        ]) {
      expect(loose.runGap, greaterThan(tight.runGap));
      expect(loose.messageGap, greaterThanOrEqualTo(tight.messageGap));
      expect(
        loose.bubblePadding.vertical,
        greaterThan(tight.bubblePadding.vertical),
      );
      expect(loose.rowVertical, greaterThan(tight.rowVertical));
      expect(loose.avatar, greaterThan(tight.avatar));
    }
  });

  test('even the compact list keeps rows a finger can hit', () {
    for (final ChatDensity d in ChatDensity.values) {
      final ChatSpacing s = ChatSpacing.of(d);
      expect(
        s.avatar + 2 * s.rowVertical,
        greaterThanOrEqualTo(AppSizes.minTouchTarget),
      );
    }
  });
}
