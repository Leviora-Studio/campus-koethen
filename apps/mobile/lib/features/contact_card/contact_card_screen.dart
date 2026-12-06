// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:flutter/material.dart';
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
import 'contact_image_service.dart';
import 'contact_preview_screen.dart';
import 'contact_scan_screen.dart';
import 'contact_share_screen.dart';

class ContactCardScreen extends ConsumerStatefulWidget {
  const ContactCardScreen({super.key});

  @override
  ConsumerState<ContactCardScreen> createState() => _ContactCardScreenState();
}

class _ContactCardScreenState extends ConsumerState<ContactCardScreen> {
  bool _removing = false;
  String? _failedRemoval;

  Future<void> _scan() async {
    final card = await pushContactPage<ContactCard>(
      context,
      const ContactScanScreen(),
    );
    if (!mounted || card == null) return;
    await pushContactPage<void>(context, ContactPreviewScreen(card: card));
  }

  Future<void> _remove(ContactImageRecord record) async {
    if (_removing) return;
    final l10n = context.l10n;
    if (!await confirmContactAction(
          context,
          title: l10n.contactEndShare,
          message: l10n.contactEndShareBody,
          action: l10n.contactEndShare,
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      _removing = true;
      _failedRemoval = null;
    });
    try {
      await ref.read(contactImageServiceProvider).remove(record);
    } catch (_) {
      if (mounted) setState(() => _failedRemoval = l10n.contactRemoveFailed);
    } finally {
      if (mounted) {
        ref.invalidate(contactImagePublicationsProvider);
        setState(() => _removing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = ref.watch(contactProfileProvider);
    final contacts = ref.watch(savedContactsProvider);
    final publications = ref.watch(contactImagePublicationsProvider);
    final heading = Theme.of(context).textTheme.titleLarge;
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
                  label: l10n.contactOwnCard,
                ),
                _OwnCardActions(
                  onEdit: () => pushContactPage<void>(
                    context,
                    _ContactEditor(profile: data),
                  ),
                  onShare: () => pushContactPage<void>(
                    context,
                    ContactShareScreen(profile: data),
                  ),
                ),
              ],
              if (profile.isLoading || _removing)
                const LinearProgressIndicator(),
              OutlinedButton.icon(
                onPressed: _scan,
                icon: const Icon(AppIcons.qr_code_scanner),
                label: Text(l10n.contactScan),
              ),
              const SizedBox(height: AppSpacing.xs),
              _CollectionEntry(
                count: contacts.asData?.value.length,
                onOpen: () => pushContactPage<void>(
                  context,
                  ContactCollectionScreen(onScan: _scan),
                ),
              ),
              if (profile.hasError || publications.hasError) ...[
                ContactStatus(l10n.contactStorageFailed),
                OutlinedButton(
                  onPressed: () {
                    ref.invalidate(contactProfileProvider);
                    ref.invalidate(contactImagePublicationsProvider);
                  },
                  child: Text(l10n.actionRetry),
                ),
              ],
              if (_failedRemoval case final failure?) ContactStatus(failure),
              if (publications.asData?.value case final entries?
                  when entries.isNotEmpty) ...[
                Text(l10n.contactPublications, style: heading),
                for (final record in entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      record.expiry == null ||
                              record.expiry!.isDue(DateTime.now())
                          ? l10n.contactRemovePending
                          : l10n.contactImageExpiry(
                              MaterialLocalizations.of(
                                context,
                              ).formatMediumDate(record.expiry!.date),
                            ),
                    ),
                    subtitle: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _removing ? null : () => _remove(record),
                        child: Text(l10n.contactEndShare),
                      ),
                    ),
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
      icon: const Icon(AppIcons.ios_share),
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

class _CollectionEntry extends StatelessWidget {
  const _CollectionEntry({required this.count, required this.onOpen});

  final int? count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.primaryContainer,
      borderRadius: BorderRadius.circular(AppRadius.card),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onOpen,
        leading: const Icon(AppIcons.style_outlined),
        title: Text(
          l10n.contactSaved,
          style: theme.textTheme.titleMedium?.copyWith(
            color: colors.onPrimaryContainer,
          ),
        ),
        subtitle: switch (count) {
          final value? => Text(l10n.contactSavedCount(value)),
          null => null,
        },
        trailing: const Icon(AppIcons.chevron_right),
        iconColor: colors.onPrimaryContainer,
        textColor: colors.onPrimaryContainer,
        minVerticalPadding: AppSpacing.md,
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
