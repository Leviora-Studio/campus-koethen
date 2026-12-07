// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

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
    // Form fields get the form gap to whatever is next to them; the rest
    // of a card body stays compact.
    bool field(Widget w) => w is TextFormField || w is TextField;
    final items = [
      for (final (index, child) in children.indexed) ...[
        if (index > 0)
          SizedBox(
            height: field(child) || field(children[index - 1])
                ? AppSpacing.fieldGap
                : AppSpacing.sm,
          ),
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
    this.own = false,
    this.onEmail,
    this.onWebex,
    this.onTap,
  });

  final ContactCard card;
  final Uint8List? picture;
  final bool own;
  final VoidCallback? onEmail;
  final VoidCallback? onWebex;

  /// Makes the whole card one button, as the own card is while still empty:
  /// tapping it opens the editor.
  final VoidCallback? onTap;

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
    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ContactIdentity(
          card: card,
          picture: picture,
          own: own,
          selectable: onTap == null,
        ),
        if (details.isNotEmpty)
          Padding(
            // The same inset as the name above, so the card reads as one
            // column.
            padding: EdgeInsets.symmetric(
              horizontal: own ? AppSpacing.xl : AppSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, detail) in details.indexed) ...[
                  if (index > 0) const Divider(height: AppSizes.hairline),
                  _ContactCardDetail(
                    field: detail.field,
                    value: detail.value,
                    onTap: switch (detail.field) {
                      ContactField.email => onEmail,
                      ContactField.webex => onWebex,
                      _ => null,
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
    return Card(
      margin: EdgeInsets.zero,
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: switch (onTap) {
        final tap? => Semantics(
          button: true,
          hint: context.l10n.contactEdit,
          child: InkWell(onTap: tap, child: content),
        ),
        null => content,
      },
    );
  }
}

class _ContactIdentity extends StatelessWidget {
  const _ContactIdentity({
    required this.card,
    required this.picture,
    required this.own,
    required this.selectable,
  });

  final ContactCard card;
  final Uint8List? picture;
  final bool own;

  /// Plain text inside a tappable card: selectable text would take the tap.
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final study = card.fields[ContactField.study];
    final name = card.fields[ContactField.name];
    final title =
        name ??
        study ??
        (own ? context.l10n.contactSetUpOwnCard : context.l10n.contactUnnamed);
    final ink = own ? colors.surface : colors.onPrimaryContainer;
    final titleStyle =
        (own ? theme.textTheme.headlineMedium : theme.textTheme.titleLarge)
            ?.copyWith(color: ink, fontWeight: FontWeight.w800);
    return ColoredBox(
      color: own ? colors.onSurface : colors.primaryContainer,
      child: Stack(
        children: [
          if (own)
            PositionedDirectional(
              top: 0,
              bottom: 0,
              end: 0,
              width: AppSpacing.xxxl * 2,
              child: CustomPaint(
                painter: _OwnCardArtwork(
                  accent: colors.primary,
                  highlight: colors.primaryContainer,
                  direction: Directionality.of(context),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.all(own ? AppSpacing.xl : AppSpacing.lg),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: selectable
                            ? SelectableText(title, style: titleStyle)
                            : Text(title, style: titleStyle),
                      ),
                      if (study != null && study != title) ...[
                        const SizedBox(height: AppSpacing.xs),
                        (selectable ? SelectableText.new : Text.new)(
                          study,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: ink,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.lg),
                ContactPortrait(
                  picture: picture,
                  name: name,
                  size: own ? AppSpacing.xxl * 2 : AppSpacing.xxxl,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OwnCardArtwork extends CustomPainter {
  const _OwnCardArtwork({
    required this.accent,
    required this.highlight,
    required this.direction,
  });

  final Color accent;
  final Color highlight;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final solid = Path()
      ..moveTo(size.width * .75, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * .24, size.height)
      ..close();
    canvas.drawPath(solid, Paint()..color = accent);
    final stripe = Path()
      ..moveTo(size.width * .90, 0)
      ..lineTo(size.width * .96, 0)
      ..lineTo(size.width * .45, size.height)
      ..lineTo(size.width * .39, size.height)
      ..close();
    canvas.drawPath(stripe, Paint()..color = highlight.withValues(alpha: .35));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OwnCardArtwork oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.highlight != highlight ||
      oldDelegate.direction != direction;
}

class ContactPortrait extends StatelessWidget {
  const ContactPortrait({
    super.key,
    required this.picture,
    this.name,
    this.size = AppSizes.listAvatar,
  });

  final Uint8List? picture;
  final String? name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final initial = name?.characters.firstOrNull;
    final fallback = ExcludeSemantics(
      child: initial == null
          ? Icon(AppIcons.person_outline, color: colors.primary)
          : Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  initial.toUpperCase(),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.primary,
                  ),
                ),
              ),
            ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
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
  const _ContactCardDetail({
    required this.field,
    required this.value,
    this.onTap,
  });

  final ContactField field;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            contactFieldLabel(l10n, field),
            style: theme.textTheme.labelMedium,
          ),
          if (onTap == null)
            SelectableText(value)
          else
            Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                decoration: TextDecoration.underline,
              ),
            ),
        ],
      ),
    );
    return onTap == null
        ? content
        : Semantics(
            button: true,
            onTapHint: field == ContactField.webex
                ? l10n.contactOpenWebex
                : l10n.contactWriteEmail,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppRadius.badge),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSizes.minTouchTarget,
                ),
                child: content,
              ),
            ),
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
