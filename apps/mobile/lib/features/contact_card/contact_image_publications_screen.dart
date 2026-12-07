// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
import 'contact_card_providers.dart';
import 'contact_card_widgets.dart';
import 'contact_image_service.dart';

class ContactImagePublicationsScreen extends ConsumerStatefulWidget {
  const ContactImagePublicationsScreen({super.key});

  @override
  ConsumerState<ContactImagePublicationsScreen> createState() =>
      _ContactImagePublicationsScreenState();
}

class _ContactImagePublicationsScreenState
    extends ConsumerState<ContactImagePublicationsScreen> {
  bool _removing = false;
  String? _failedRemoval;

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
    final publications = ref.watch(contactImagePublicationsProvider);
    return ScreenScaffold(
      title: l10n.contactPublications,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contactContentWidth),
          child: ContactBody(
            children: [
              if (_removing) const LinearProgressIndicator(),
              if (_failedRemoval case final failure?) ContactStatus(failure),
              ...publications.when(
                data: (entries) => [
                  if (entries.isEmpty)
                    ContactStatus(l10n.contactPublicationsEmpty)
                  else
                    _entries(context, entries),
                ],
                error: (_, _) => [
                  ContactStatus(l10n.contactStorageFailed),
                  OutlinedButton(
                    onPressed: () =>
                        ref.invalidate(contactImagePublicationsProvider),
                    child: Text(l10n.actionRetry),
                  ),
                ],
                loading: () => [const LinearProgressIndicator()],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entries(BuildContext context, List<ContactImageRecord> entries) {
    final l10n = context.l10n;
    final dates = MaterialLocalizations.of(context);
    final now = DateTime.now();
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (index, record) in entries.indexed) ...[
            if (index > 0) const Divider(height: AppSizes.hairline),
            ListTile(
              minTileHeight: AppSizes.minTouchTarget,
              minVerticalPadding: AppSpacing.xs,
              leading: const Icon(AppIcons.image_outlined),
              title: Text(switch (record.expiry) {
                final expiry? when !expiry.isDue(now) =>
                  l10n.contactImageExpiry(dates.formatMediumDate(expiry.date)),
                _ => l10n.contactRemovePending,
              }),
              trailing: IconButton(
                onPressed: _removing ? null : () => _remove(record),
                tooltip: l10n.contactEndShare,
                icon: const Icon(AppIcons.link_off),
                constraints: const BoxConstraints.tightFor(
                  width: AppSizes.minTouchTarget,
                  height: AppSizes.minTouchTarget,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
