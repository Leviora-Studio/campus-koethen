// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'app_document.dart';
import 'document_share_service.dart';

/// Shares [document] through [service] and says so when that did not work.
///
/// A share writes a copy to the temporary folder first, which fails on a full
/// disk, and the share sheet itself can refuse. A button that calls
/// [DocumentShareService.share] directly drops that failure as an unhandled
/// error, and the person tapping it sees nothing happen.
Future<void> shareDocument(
  BuildContext context,
  DocumentShareService service,
  AppDocument document,
) async {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final String failed = context.l10n.documentShareFailed;
  try {
    await service.share(document);
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(failed)));
  }
}
