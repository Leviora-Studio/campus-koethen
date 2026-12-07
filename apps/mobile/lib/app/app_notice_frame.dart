// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/environment/app_environment_repository.dart';
import '../core/network/api_configuration_notice.dart';
import '../core/widgets/test_environment_notice.dart';

/// The app-wide notices above a page: the test-environment disclosure and a
/// missing Campus API address.
///
/// Used by the navigation shell and by the full-screen pages that cover it
/// (a chat, an email), so neither loses the disclosure. Place it where the
/// bottom inset is already settled: under the shell's Scaffold, which has
/// spent it on the navigation bar, or at the top of a full-screen page, which
/// keeps it for its own SafeArea.
class AppNoticeFrame extends ConsumerWidget {
  const AppNoticeFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool discloseUserTestData =
        ref.watch(appEnvironmentProvider).value?.value.userTestData ?? false;
    final bool showApiConfigurationNotice = shouldShowApiConfigurationNotice(
      ref.watch(apiConfigurationProblemProvider),
    );

    // One tree shape whether or not a notice shows, so the page below is not
    // rebuilt from scratch when the environment answer arrives.
    return Column(
      children: <Widget>[
        if (discloseUserTestData) const TestEnvironmentNotice(),
        // A build with no (or a plaintext) Campus API address cannot load
        // anything. Said once at the top rather than as a generic network
        // error on every screen.
        if (showApiConfigurationNotice)
          discloseUserTestData
              ? MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: const ApiConfigurationNotice(),
                )
              : const ApiConfigurationNotice(),
        // The notice has already spent the status bar inset on itself. Left in
        // place, the page below applies its own `SafeArea` to the same inset
        // and opens with a second empty strip.
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: discloseUserTestData || showApiConfigurationNotice,
            child: child,
          ),
        ),
      ],
    );
  }
}
