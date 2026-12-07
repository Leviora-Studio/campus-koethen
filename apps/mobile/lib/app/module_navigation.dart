// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/prefs/settings_controller.dart';
import 'app_modules.dart';

/// Opens [module] from anywhere in the app: a module on the bar is switched
/// to, as its tab would; any other is pushed, as "More" does, so going back
/// returns to where the reader came from.
void openAppModule(BuildContext context, WidgetRef ref, AppModule module) {
  final GoRouter router = GoRouter.of(context);
  if (ref.read(settingsProvider).navigation.contains(module)) {
    router.go(module.route);
  } else {
    router.push(module.route);
  }
}
