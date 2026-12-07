// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Finds a tooltip by its message, like `find.byTooltip`.
///
/// `find.byTooltip` finds a tooltip that is excluded from semantics only as
/// the deprecated `package:flutter/material.dart` Tooltip. The app builds the
/// one from `material_ui`, a different class, so such tooltips went unfound.
Finder findTooltip(Pattern message) => find.byWidgetPredicate((Widget widget) {
  if (widget is! Tooltip) return false;
  final String text = widget.message ?? widget.richMessage?.toPlainText() ?? '';
  return message is RegExp ? message.hasMatch(text) : text == message;
}, description: 'tooltip "$message"');
