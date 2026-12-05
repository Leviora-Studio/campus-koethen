// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_metrics.dart';
import '../../l10n/l10n.dart';
import 'contact_card.dart';

String contactFieldLabel(AppLocalizations l10n, ContactField field) =>
    switch (field) {
      ContactField.name => l10n.contactName,
      ContactField.study => l10n.contactStudy,
      ContactField.email => l10n.contactEmail,
      ContactField.phone => l10n.contactPhone,
      ContactField.profile => l10n.contactProfileLink,
      ContactField.webex => l10n.contactWebexLink,
    };

String contactCardLabel(AppLocalizations l10n, ContactCard card) =>
    card.fields[ContactField.name] ??
    card.fields[ContactField.study] ??
    card.fields[ContactField.email] ??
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
