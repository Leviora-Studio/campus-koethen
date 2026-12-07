// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/theme/app_colors.dart';
import 'package:campus_koethen/core/theme/app_motion.dart';
import 'package:campus_koethen/core/theme/app_theme.dart';
import 'package:campus_koethen/core/theme/appearance_preferences.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a chat colour swaps the accent and keeps everything else', () {
    final ThemeData base = AppTheme.dark(motion: AppMotion.suppressed);
    final ThemeData chat = AppTheme.withAccent(base, AccentScheme.green);

    expect(
      chat.extension<AppColors>(),
      AppColors.forScheme(AccentScheme.green, Brightness.dark),
    );
    expect(chat.extension<AppMotion>(), same(AppMotion.suppressed));
    // The same instance every time, so a rebuild runs no theme animation.
    expect(AppTheme.withAccent(base, AccentScheme.green), same(chat));
  });

  test('the stronger contrast stays on', () {
    final ThemeData base = AppTheme.highContrastLight();
    final ThemeData chat = AppTheme.withAccent(base, AccentScheme.violet);

    expect(chat.extension<AppColors>()!.highContrast, isTrue);
    expect(chat.brightness, Brightness.light);
  });
}
