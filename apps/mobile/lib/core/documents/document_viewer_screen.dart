// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../app/full_screen_route.dart';
import '../../l10n/l10n.dart';
import '../images/bounded_image.dart';
import '../text/unbroken_runs.dart';
import '../theme/app_dimensions.dart';
import 'app_document.dart';
import 'document_share_service.dart';
import 'share_document_action.dart';
import '../widgets/screen_scaffold.dart';

/// Opens [document] in a [DocumentViewerScreen] over the navigation bar,
/// wherever it comes from (Nextcloud, mail, Moodle, chat, …).
Future<void> openDocumentViewer(
  BuildContext context,
  AppDocument document, {
  bool allowSharing = true,
}) => pushFullScreen<void>(
  context,
  DocumentViewerScreen(document: document, allowSharing: allowSharing),
);

/// Full-screen in-app viewer for a downloaded [AppDocument]: images (zoomable),
/// PDFs (native renderer, no WebView), plain text; anything else offers a
/// share/save action. Source-agnostic — it depends on neither mail nor Moodle
/// domain types, only [AppDocument].
class DocumentViewerScreen extends StatefulWidget {
  const DocumentViewerScreen({
    required this.document,
    this.shareService = const DocumentShareService(),
    this.allowSharing = true,
    this.actions = const <Widget>[],
    super.key,
  });

  final AppDocument document;
  final DocumentShareService shareService;

  /// Whether the document may leave the app.
  ///
  /// Off for anything reachable only through a secret token — a committee
  /// receipt embeds the same token as the status link, so sharing the PDF
  /// would hand over access to the whole case. The viewer then shows the
  /// document and offers no way out of it.
  final bool allowSharing;
  final List<Widget> actions;

  @override
  State<DocumentViewerScreen> createState() => _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends State<DocumentViewerScreen> {
  // pdfrx uses this for its local document cache. Do not pass a downloaded
  // filename here: mail subjects and application receipt names may be private.
  final String _pdfSourceName =
      'local-${DateTime.now().microsecondsSinceEpoch}.pdf';

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppDocument doc = widget.document;

    return ScreenScaffold(
      title: safeDocumentFilename(doc.filename),
      compactTitle: true,
      singleLineTitle: true,
      actions: <Widget>[
        ...widget.actions,
        if (widget.allowSharing)
          IconButton(
            onPressed: () => shareDocument(context, widget.shareService, doc),
            tooltip: l10n.documentShare,
            icon: const Icon(AppIcons.ios_share),
          ),
      ],
      body: _body(context, l10n, doc),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n, AppDocument doc) {
    if (doc.isImage) {
      return InteractiveViewer(
        maxScale: 5,
        child: Center(
          // Opened on purpose, so as large as a phone camera's photo — but
          // no picture that only declares that many pixels.
          child: Image(
            image: openedImage(doc.bytes),
            errorBuilder: (_, _, _) =>
                _Centered(text: l10n.documentPreviewUnavailable),
          ),
        ),
      );
    }
    if (doc.isPdf) {
      return PdfViewer.data(
        doc.bytes,
        sourceName: _pdfSourceName,
        params: const PdfViewerParams(
          annotationRenderingMode:
              PdfAnnotationRenderingMode.annotationAndForms,
        ),
      );
    }
    if (doc.isText) {
      final ({String text, bool cut}) preview = textPreview(doc.bytes);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SelectableText(
              breakUnbrokenRuns(preview.text),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (preview.cut) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.documentTextTruncated,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      );
    }
    // Unsupported format: a safe share/open alternative.
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              AppIcons.description_outlined,
              size: AppSizes.illustrationIcon,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(l10n.documentPreviewUnavailable, textAlign: TextAlign.center),
            if (widget.allowSharing) ...<Widget>[
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: () =>
                    shareDocument(context, widget.shareService, doc),
                icon: const Icon(AppIcons.ios_share),
                label: Text(l10n.documentShare),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Text(text, textAlign: TextAlign.center),
      ),
    );
  }
}

/// The most bytes of a text file the viewer lays out: a quarter of a
/// mebibyte, a hundred pages.
///
/// A text file comes from anyone who can send a mail attachment or share a
/// file, and all of it is laid out at once in one paragraph. Five mebibytes
/// of prose take seconds; a run with no place to break, minutes. Whoever
/// needs the rest shares the file to an app made for it.
const int maxTextPreviewBytes = 256 * 1024;

/// The beginning of [bytes] as text, at most [maxTextPreviewBytes] of them
/// and never cut inside a character, and whether anything was left out.
({String text, bool cut}) textPreview(Uint8List bytes) {
  if (bytes.length <= maxTextPreviewBytes) {
    return (text: utf8.decode(bytes, allowMalformed: true), cut: false);
  }
  int end = maxTextPreviewBytes;
  // A UTF-8 character is at most four bytes: up to three continuation bytes
  // after the one that starts it.
  for (int i = 0; i < 3 && (bytes[end] & 0xC0) == 0x80; i++) {
    end--;
  }
  return (
    text: utf8.decode(
      Uint8List.sublistView(bytes, 0, end),
      allowMalformed: true,
    ),
    cut: true,
  );
}
