// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_metrics.dart';
import '../../l10n/l10n.dart';
import 'contact_card.dart';

const contactContentWidth = 560.0;

String contactFieldLabel(AppLocalizations l10n, ContactField field) =>
    switch (field) {
      ContactField.name => l10n.contactName,
      ContactField.study => l10n.contactStudy,
      ContactField.email => l10n.contactEmail,
      ContactField.phone => l10n.contactPhone,
      ContactField.webex => l10n.contactWebexLink,
    };

String contactCardLabel(AppLocalizations l10n, ContactCard card) =>
    card.fields[ContactField.name] ??
    card.fields[ContactField.study] ??
    card.fields[ContactField.email] ??
    card.fields[ContactField.phone] ??
    card.fields[ContactField.webex] ??
    l10n.contactUnnamed;

Future<T?> pushContactPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<T>(builder: (_) => page));

Future<bool> confirmContactAction(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class ContactBody extends StatelessWidget {
  const ContactBody({super.key, required this.children, this.eager = false});

  final List<Widget> children;
  final bool eager;

  @override
  Widget build(BuildContext context) {
    final padding = EdgeInsets.fromLTRB(
      context.metrics.screenPadding,
      AppSpacing.md,
      context.metrics.screenPadding,
      AppSpacing.xxl,
    );
    final items = [
      for (final (index, child) in children.indexed) ...[
        if (index > 0) const SizedBox(height: AppSpacing.sm),
        child,
      ],
    ];
    return eager
        ? SingleChildScrollView(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: items,
            ),
          )
        : ListView(padding: padding, children: items);
  }
}

class ContactCardPanel extends StatelessWidget {
  const ContactCardPanel({
    super.key,
    required this.card,
    this.picture,
    this.label,
  });

  final ContactCard card;
  final Uint8List? picture;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final details = [
      for (final field in const [
        ContactField.email,
        ContactField.phone,
        ContactField.webex,
      ])
        if (card.fields[field] case final value?) (field: field, value: value),
    ];
    return Card(
      margin: EdgeInsets.zero,
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: colors.primary,
            child: ContactCardFace(card: card, picture: picture, label: label),
          ),
          if (details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
                vertical: AppSpacing.lg,
              ),
              child: Column(
                children: [
                  for (final (index, detail) in details.indexed) ...[
                    if (index > 0) const SizedBox(height: AppSpacing.lg),
                    _ContactCardDetail(
                      field: detail.field,
                      value: detail.value,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The front of a card fits in the collection and expands in the detail view.
class ContactCardFace extends StatelessWidget {
  const ContactCardFace({
    super.key,
    required this.card,
    this.picture,
    this.label,
    this.compact = false,
  });

  final ContactCard card;
  final Uint8List? picture;
  final String? label;
  final bool compact;

  static const _portraitSize = 56.0;

  static double compactHeight(BuildContext context) =>
      AppSpacing.xl * 2 +
      _portraitSize +
      AppSpacing.lg +
      AppSpacing.xs +
      MediaQuery.textScalerOf(context).scale(112);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final study = card.fields[ContactField.study];
    final title =
        card.fields[ContactField.name] ??
        (compact
            ? contactCardLabel(context.l10n, card)
            : label ?? context.l10n.contactUnnamed);
    final titleStyle = theme.textTheme.headlineSmall?.copyWith(
      color: colors.onPrimary,
      fontWeight: FontWeight.w800,
    );
    final captionStyle = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onPrimary,
    );
    return CustomPaint(
      painter: _ContactCardArtwork(
        colors.onSurface.withValues(
          alpha: MediaQuery.highContrastOf(context) ? 0 : .18,
        ),
        Directionality.of(context),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _ContactPortrait(picture: picture, size: _portraitSize),
                if (label != null && label != title) ...[
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      label!,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                if (compact)
                  Icon(AppIcons.chevron_right, color: colors.onPrimary),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (compact)
                  Text(
                    title,
                    style: titleStyle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )
                else
                  Semantics(
                    header: true,
                    child: SelectableText(title, style: titleStyle),
                  ),
                if (study != null && study != title) ...[
                  const SizedBox(height: AppSpacing.xs),
                  if (compact)
                    Text(
                      study,
                      style: captionStyle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    )
                  else
                    SelectableText(study, style: captionStyle),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ContactCardArtwork extends CustomPainter {
  const _ContactCardArtwork(this.color, this.direction);

  final Color color;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(
      direction == TextDirection.ltr ? size.width : 0,
      -AppSpacing.xxl,
    );
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = AppSizes.rule;
    for (final radius in [
      AppSpacing.xxxl,
      AppSpacing.xxxl * 1.5,
      AppSpacing.xxxl * 2,
      AppSpacing.xxxl * 2.5,
    ]) {
      canvas.drawCircle(center, radius, line);
    }
  }

  @override
  bool shouldRepaint(_ContactCardArtwork oldDelegate) =>
      oldDelegate.color != color || oldDelegate.direction != direction;
}

class _ContactPortrait extends StatelessWidget {
  const _ContactPortrait({required this.picture, required this.size});

  final Uint8List? picture;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = Icon(AppIcons.person_outline, color: colors.primary);
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.onPrimary,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxs),
        child: SizedBox.square(
          dimension: size - AppSpacing.xxs * 2,
          child: ClipOval(
            child: switch (picture) {
              final bytes? => Image.memory(
                bytes,
                fit: BoxFit.cover,
                semanticLabel: context.l10n.contactPicture,
                errorBuilder: (_, _, _) => fallback,
              ),
              null => fallback,
            },
          ),
        ),
      ),
    );
  }
}

class _ContactCardDetail extends StatelessWidget {
  const _ContactCardDetail({required this.field, required this.value});

  final ContactField field;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          switch (field) {
            ContactField.email => AppIcons.mail_outline,
            ContactField.phone => AppIcons.phone_outlined,
            ContactField.webex => AppIcons.videocam_outlined,
            _ => AppIcons.person_outline,
          },
          color: theme.colorScheme.onSurfaceVariant,
          size: AppSizes.iconSmall,
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                contactFieldLabel(context.l10n, field),
                style: theme.textTheme.labelLarge,
              ),
              SelectableText(value),
            ],
          ),
        ),
      ],
    );
  }
}

class ContactPicture extends StatelessWidget {
  const ContactPicture(this.bytes, {super.key});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: Image.memory(
        bytes,
        width: 128,
        height: 128,
        fit: BoxFit.cover,
        semanticLabel: context.l10n.contactPicture,
        errorBuilder: (context, _, _) =>
            Text(context.l10n.contactInvalidPicture),
      ),
    ),
  );
}

class ContactStatus extends StatelessWidget {
  const ContactStatus(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Semantics(liveRegion: true, child: Text(text));
}
