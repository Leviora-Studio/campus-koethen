// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/documents/app_document.dart';
import '../../../core/documents/document_share_service.dart';
import '../../../core/documents/share_document_action.dart';
import '../../../core/documents/document_viewer_screen.dart';
import '../../../core/images/bounded_image.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../l10n/l10n.dart';
import '../domain/mail_failure.dart';
import '../domain/mail_image_source.dart';
import '../domain/mail_message.dart';
import 'mail_error_messages.dart';

const DocumentShareService _shareService = DocumentShareService();

AppDocument _asDocument(MailAttachment a) => AppDocument(
  filename: a.filename,
  mediaType: a.mediaType,
  bytes: a.bytes!,
  sizeBytes: a.sizeBytes,
);

/// One attachment in the message detail.
///
/// Always a single row. A downloaded image shows as a small thumbnail in
/// the row's badge; tapping any attachment opens it full size in the shared
/// [DocumentViewerScreen].
class MailAttachmentView extends StatefulWidget {
  const MailAttachmentView({
    required this.attachment,
    this.onDownload,
    super.key,
  });

  final MailAttachment attachment;
  final Future<MailAttachment> Function()? onDownload;

  @override
  State<MailAttachmentView> createState() => _MailAttachmentViewState();
}

class _MailAttachmentViewState extends State<MailAttachmentView> {
  late MailAttachment _attachment = widget.attachment;
  bool _downloading = false;

  @override
  void didUpdateWidget(MailAttachmentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment != widget.attachment) {
      _attachment = widget.attachment;
    }
  }

  Future<void> _open() async {
    final AppLocalizations l10n = context.l10n;
    if (_attachment.bytes == null) {
      final Future<MailAttachment> Function()? download = widget.onDownload;
      if (download == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.mailAttachmentDownloadFailed)),
        );
        return;
      }
      if (_downloading) return;
      setState(() => _downloading = true);
      try {
        final MailAttachment loaded = await download();
        if (loaded.bytes == null) {
          throw const MailFailure(MailFailureKind.protocol);
        }
        if (!mounted) return;
        setState(() => _attachment = loaded);
      } catch (error) {
        if (!mounted) return;
        final String message = error is MailFailure
            ? mailFailureMessage(l10n, error)
            : l10n.mailAttachmentDownloadFailed;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
        return;
      } finally {
        if (mounted) setState(() => _downloading = false);
      }
    }
    if (!mounted) return;
    unawaited(openDocumentViewer(context, _asDocument(_attachment)));
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final int? size = _attachment.sizeBytes;
    final String subtitle = <String>[
      mailAttachmentTypeLabel(_attachment),
      if (size != null)
        humanFileSize(
          size,
          locale: Localizations.localeOf(context).languageCode,
        ),
    ].join(' · ');

    final Widget tile = ListTile(
      leading: _FileBadge(attachment: _attachment),
      title: Text(
        _attachment.filename,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(subtitle, style: text.bodySmall),
      onTap: _downloading ? null : _open,
      trailing: _attachment.bytes == null
          ? _downloading
                ? const SizedBox(
                    width: AppSizes.icon,
                    height: AppSizes.icon,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    onPressed: _open,
                    tooltip: l10n.mailAttachmentDownload,
                    icon: const Icon(AppIcons.download_outlined),
                  )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  onPressed: () => shareDocument(
                    context,
                    _shareService,
                    _asDocument(_attachment),
                  ),
                  tooltip: l10n.mailAttachmentShare,
                  icon: const Icon(AppIcons.ios_share),
                ),
              ],
            ),
    );

    final AppColors colors = context.colors;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: colors.outline, width: AppSizes.hairline),
      ),
      child: tile,
    );
  }
}

/// The short type of an attachment as people know it — "PDF", "DOCX",
/// "PNG" — taken from the file name, else from the media type.
String mailAttachmentTypeLabel(MailAttachment attachment) {
  final String name = attachment.filename.trim();
  final int dot = name.lastIndexOf('.');
  if (dot > 0 && dot < name.length - 1 && name.length - dot <= 6) {
    return name.substring(dot + 1).toUpperCase();
  }
  final String type = attachment.mediaType.toLowerCase();
  final int slash = type.indexOf('/');
  final String sub = (slash < 0 ? type : type.substring(slash + 1))
      .replaceFirst(RegExp(r'^(?:vnd\.|x-)'), '');
  final String clean = sub.split(RegExp(r'[;+.]')).first.trim();
  return clean.isEmpty || clean == 'octet-stream'
      ? attachment.mediaType
      : clean.toUpperCase();
}

/// A square plate with the file type's icon, or a small thumbnail of a
/// downloaded image.
class _FileBadge extends StatelessWidget {
  const _FileBadge({required this.attachment});

  final MailAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    Widget icon(IconData data) =>
        Icon(data, size: AppSizes.iconSmall, color: colors.onPrimaryContainer);
    final Uint8List? bytes = attachment.isImage ? attachment.bytes : null;
    // A picture too large to decode for a thumbnail keeps its icon.
    final Uint8List? thumbnail = bytes != null && mailThumbnailAllowed(bytes)
        ? bytes
        : null;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: AppSizes.listAvatar,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.badge),
          child: ColoredBox(
            color: colors.primaryContainer,
            child: thumbnail != null
                ? Image(
                    image: boundedMemoryImage(
                      thumbnail,
                      cacheWidth: _thumbnailPixels(context),
                      maxPixels: mailThumbnailPixelLimit(thumbnail),
                    ),
                    fit: BoxFit.cover,
                    errorBuilder: (
                      BuildContext context,
                      Object error,
                      StackTrace? stackTrace,
                    ) => icon(AppIcons.broken_image_outlined),
                  )
                : icon(
                    attachment.isImage
                        ? AppIcons.image_outlined
                        : attachment.mediaType.toLowerCase() ==
                              'application/pdf'
                        ? AppIcons.description_outlined
                        : AppIcons.insert_drive_file_outlined,
                  ),
          ),
        ),
      ),
    );
  }

  /// Decodes the thumbnail at the size it is shown, not at full size.
  static int _thumbnailPixels(BuildContext context) =>
      (AppSizes.listAvatar * MediaQuery.devicePixelRatioOf(context)).ceil();
}
