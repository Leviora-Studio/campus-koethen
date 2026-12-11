// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
import '../community/application/community_controllers.dart';
import 'contact_card.dart';
import 'contact_card_providers.dart';
import 'contact_card_store.dart';
import 'contact_card_widgets.dart';
import 'contact_collection_screen.dart';
import 'contact_image_publications_screen.dart';
import 'contact_preview_screen.dart';
import 'contact_scan_screen.dart';
import 'contact_share_screen.dart';

class ContactCardScreen extends ConsumerStatefulWidget {
  const ContactCardScreen({super.key});

  @override
  ConsumerState<ContactCardScreen> createState() => _ContactCardScreenState();
}

class _ContactCardScreenState extends ConsumerState<ContactCardScreen> {
  Future<void> _scan() async {
    final card = await pushContactPage<ContactCard>(
      context,
      const ContactScanScreen(),
    );
    if (!mounted || card == null) return;
    await pushContactPage<void>(context, ContactPreviewScreen(card: card));
  }

  Future<void> _edit(ContactProfile profile) =>
      pushContactPage<void>(context, _ContactEditor(profile: profile));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = ref.watch(contactProfileProvider);
    final contacts = ref.watch(savedContactsProvider);
    return ScreenScaffold(
      title: l10n.contactCardTitle,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contactContentWidth),
          child: ContactBody(
            children: [
              if (profile.asData?.value case final data?) ...[
                ContactCardPanel(
                  card: data.card,
                  picture: data.picture,
                  own: true,
                  // Still empty, the card itself is the way to fill it in.
                  onTap: data.card.fields.isEmpty ? () => _edit(data) : null,
                ),
                _OwnCardActions(
                  onEdit: () => _edit(data),
                  onShare: () => pushContactPage<void>(
                    context,
                    ContactShareScreen(profile: data),
                  ),
                ),
              ],
              if (profile.isLoading) const LinearProgressIndicator(),
              OutlinedButton.icon(
                onPressed: _scan,
                icon: const Icon(AppIcons.qr_code_scanner),
                label: Text(l10n.contactScan),
              ),
              const SizedBox(height: AppSpacing.xs),
              _ContactDestination(
                title: l10n.contactSaved,
                subtitle: switch (contacts.asData?.value.length) {
                  final count? => l10n.contactSavedCount(count),
                  null => null,
                },
                icon: AppIcons.style_outlined,
                onOpen: () => pushContactPage<void>(
                  context,
                  ContactCollectionScreen(onScan: _scan),
                ),
              ),
              _ContactDestination(
                title: l10n.contactViewPublications,
                icon: AppIcons.image_outlined,
                onOpen: () => pushContactPage<void>(
                  context,
                  const ContactImagePublicationsScreen(),
                ),
              ),
              if (profile.hasError) ...[
                ContactStatus(l10n.contactStorageFailed),
                OutlinedButton(
                  onPressed: () => ref.invalidate(contactProfileProvider),
                  child: Text(l10n.actionRetry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OwnCardActions extends StatelessWidget {
  const _OwnCardActions({required this.onEdit, required this.onShare});

  final VoidCallback onEdit;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final share = FilledButton.icon(
      onPressed: onShare,
      // A QR code, not the share sheet's icon: sharing shows a code to scan.
      icon: const Icon(AppIcons.qr_code),
      label: Text(l10n.contactShare),
    );
    final edit = OutlinedButton.icon(
      onPressed: onEdit,
      icon: const Icon(AppIcons.edit_outlined),
      label: Text(l10n.contactEdit),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 320 ||
            MediaQuery.textScalerOf(context).scale(16) > 19) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              share,
              const SizedBox(height: AppSpacing.xs),
              edit,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: edit),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: share),
          ],
        );
      },
    );
  }
}

/// Two lines of text and the icon box, with room above and below.
const double _destinationHeight = AppSpacing.xxxl + AppSpacing.xl;

class _ContactDestination extends StatelessWidget {
  const _ContactDestination({
    required this.title,
    required this.icon,
    required this.onOpen,
    this.subtitle,
  });

  final String title;
  final IconData icon;
  final VoidCallback onOpen;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onOpen,
        leading: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadius.badge),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Icon(icon, color: colors.onPrimaryContainer),
          ),
        ),
        title: Text(title, style: theme.textTheme.titleMedium),
        subtitle: switch (subtitle) {
          final value? => Text(value),
          null => null,
        },
        trailing: const Icon(AppIcons.chevron_right),
        iconColor: colors.primary,
        minVerticalPadding: AppSpacing.md,
        // Each destination is as tall as one with a second line, so the
        // icon box never presses against the edge of a one-line tile.
        minTileHeight: _destinationHeight,
      ),
    );
  }
}

class _ContactEditor extends ConsumerStatefulWidget {
  const _ContactEditor({required this.profile});

  final ContactProfile profile;

  @override
  ConsumerState<_ContactEditor> createState() => _ContactEditorState();
}

class _ContactEditorState extends ConsumerState<_ContactEditor> {
  final _form = GlobalKey<FormState>();
  late final _controllers = {
    for (final field in ContactField.values)
      field: TextEditingController(text: widget.profile.card.fields[field]),
  };
  late Uint8List? _picture = widget.profile.picture;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPicture() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final picture = await ref
          .read(groupPicturePickerProvider)
          .pickGroupPicture();
      if (mounted && picture != null) setState(() => _picture = picture);
    } catch (_) {
      if (mounted) {
        setState(() => _message = context.l10n.contactInvalidPicture);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final card = ContactCard({
        for (final entry in _controllers.entries)
          if (entry.value.text.trim().isNotEmpty)
            entry.key: entry.value.text.trim(),
      });
      await ref.read(contactCardStoreProvider).saveProfile((
        card: card,
        picture: _picture,
      ));
      if (!mounted) return;
      ref.invalidate(contactProfileProvider);
      Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _message = context.l10n.contactStorageFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ScreenScaffold(
      title: l10n.contactEdit,
      body: Form(
        key: _form,
        child: ContactBody(
          eager: true,
          children: [
            Text(l10n.contactOptional),
            for (final entry in _controllers.entries)
              TextFormField(
                controller: entry.value,
                enabled: !_busy,
                maxLength: entry.key.maxLength,
                keyboardType: switch (entry.key) {
                  ContactField.email => TextInputType.emailAddress,
                  ContactField.phone => TextInputType.phone,
                  ContactField.webex => TextInputType.url,
                  _ => TextInputType.text,
                },
                decoration: InputDecoration(
                  labelText: contactFieldLabel(l10n, entry.key),
                ),
                validator: (input) {
                  final value = input?.trim() ?? '';
                  if (value.isEmpty || entry.key.accepts(value)) return null;
                  return switch (entry.key) {
                    ContactField.webex => l10n.contactInvalidField,
                    _ => l10n.contactInvalidValue,
                  };
                },
              ),
            if (_picture case final picture?) ContactPicture(picture),
            OutlinedButton(
              onPressed: _busy ? null : _pickPicture,
              child: Text(l10n.contactChoosePicture),
            ),
            if (_picture != null)
              OutlinedButton(
                onPressed: _busy ? null : () => setState(() => _picture = null),
                child: Text(l10n.contactRemovePicture),
              ),
            if (_message case final message?) ContactStatus(message),
            if (_busy) const LinearProgressIndicator(),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(l10n.contactSaveProfile),
            ),
          ],
        ),
      ),
    );
  }
}
