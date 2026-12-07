// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import 'app_notice_frame.dart';

/// Opens [page] over the navigation bar, as a chat or an email opens, and
/// keeps the app-wide notices (test environment) above it.
///
/// For pages that need the whole screen, such as a file preview. A plain
/// `Navigator.of(context).push` from inside a tab stays under the bar.
Future<T?> pushFullScreen<T>(
  BuildContext context,
  Widget page, {
  bool fullscreenDialog = false,
}) => Navigator.of(context, rootNavigator: true).push<T>(
  MaterialPageRoute<T>(
    fullscreenDialog: fullscreenDialog,
    builder: (BuildContext _) => AppNoticeFrame(child: page),
  ),
);
