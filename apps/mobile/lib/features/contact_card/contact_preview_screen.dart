// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_routes.dart';
import '../../core/theme/app_dimensions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
import '../community/data/group_picture.dart';
import '../mail/presentation/compose_draft.dart';
import '../nextcloud/domain/nextcloud_contact_image.dart';
import 'contact_card.dart';
import 'contact_card_providers.dart';
import 'contact_card_store.dart';
import 'contact_card_widgets.dart';
import 'contact_chat.dart';
import 'contact_image_service.dart';

class ContactPreviewScreen extends ConsumerStatefulWidget {
  const ContactPreviewScreen({
    super.key,
    required this.card,
    this.savedId,
    this.category,
  });

  final ContactCard card;
  final String? savedId;
  final String? category;

  @override
  ConsumerState<ContactPreviewScreen> createState() =>
      _ContactPreviewScreenState();
}

class _ContactPreviewScreenState extends ConsumerState<ContactPreviewScreen> {
  String? _savedId;
  String? _category;
  Uint8List? _picture;
  bool _savedPicture = false;
  bool _busy = false;
  bool _offerTalkLogin = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _savedId = widget.savedId;
    _category = widget.category;
    if (_savedId case final id?) {
      _busy = true;
      unawaited(_restorePicture(id));
    }
  }

  Future<void> _restorePicture(String id) async {
    try {
      final picture = await ref.read(contactCardStoreProvider).readPicture(id);
      if (!mounted) return;
      setState(() {
        _picture = picture;
        _savedPicture = picture != null;
      });
    } catch (_) {
      if (mounted) setState(() => _message = context.l10n.contactStorageFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run(() async {
    final id = _savedId ?? newContactCardId();
    await ref
        .read(contactCardStoreProvider)
        .saveContact(id, widget.card, _picture);
    if (!mounted) return;
    ref.invalidate(savedContactsProvider);
    ref.invalidate(savedContactPictureProvider(id));
    setState(() {
      _savedId = id;
      _savedPicture = _picture != null;
      _message = context.l10n.contactSavedLocally;
    });
  }, context.l10n.contactStorageFailed);

  Future<void> _delete(String id) async {
    final l10n = context.l10n;
    if (!await confirmContactAction(
          context,
          title: l10n.contactDelete,
          message: l10n.contactDeleteBody,
          action: l10n.contactDelete,
        ) ||
        !mounted) {
      return;
    }
    await _run(() async {
      await ref.read(contactCardStoreProvider).deleteContact(id);
      if (!mounted) return;
      ref.invalidate(savedContactsProvider);
      ref.invalidate(savedContactPictureProvider(id));
      Navigator.pop(context);
    }, l10n.contactStorageFailed);
  }

  Future<void> _loadImage(String url) => _run(() async {
    final link = publicContactImageUri(url);
    if (link == null) throw const FormatException();
    final bytes = await ref.read(contactImageServiceProvider).download(link);
    // Verify that the PNG decodes and keep a fresh, metadata-free copy.
    final picture = await prepareGroupPicture(bytes);
    if (mounted) setState(() => _picture = picture);
  }, context.l10n.contactImageUnavailable);

  Future<void> _editCategory(String id) async {
    final contacts = ref.read(savedContactsProvider).asData?.value ?? [];
    final label = await showDialog<String>(
      context: context,
      builder: (context) => _CategoryDialog(
        initial: _category,
        suggestions: contactCategories(contacts),
      ),
    );
    if (!mounted || label == null) return;
    await _run(() async {
      await ref.read(contactCardStoreProvider).setCategory(id, label);
      if (!mounted) return;
      ref.invalidate(savedContactsProvider);
      setState(() => _category = label.isEmpty ? null : label);
    }, context.l10n.contactStorageFailed);
  }

  void _writeEmail(String email) {
    unawaited(
      context.push(AppRoutes.mailCompose, extra: ComposeDraft(to: [email])),
    );
  }

  Future<void> _openLink(String url) => _run(() async {
    if (!await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    )) {
      throw const FormatException();
    }
  }, context.l10n.contactOpenError);

  Future<void> _chat(String id) async {
    await _run(() async {
      final result = await ref.read(contactChatActionProvider)(id);
      if (!mounted) return;
      final l10n = context.l10n;
      switch (result) {
        case ContactChatOpened(:final token):
          unawaited(context.push(AppRoutes.communityChat(token)));
        case ContactChatNeedsLogin():
          setState(() {
            _offerTalkLogin = true;
            _message = l10n.contactChatNeedsLogin;
          });
        case ContactChatFailure.self:
          setState(() => _message = l10n.contactChatSelf);
        case ContactChatFailure.invalid || ContactChatFailure.unavailable:
          setState(() => _message = l10n.contactChatFailed);
      }
    }, context.l10n.contactChatFailed);
  }

  Future<void> _run(Future<void> Function() action, String failure) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _offerTalkLogin = false;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _message = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final card = widget.card;
    final email = card.fields[ContactField.email];
    // The compose field splits commas and semicolons into recipients.
    // Previously saved cards can still display these characters as text.
    final writeEmail = email != null && !RegExp(r'[,;]').hasMatch(email)
        ? () => _writeEmail(email)
        : null;
    final webex = card.fields[ContactField.webex];
    final talk = card.talkId;
    final openWebex = webex == null || _busy ? null : () => _openLink(webex);
    final actions = <_ContactAction>[
      if (writeEmail != null)
        (
          label: l10n.contactWriteEmail,
          icon: AppIcons.mail_outline,
          onPressed: writeEmail,
        ),
      if (talk != null)
        (
          label: l10n.contactChat,
          icon: AppIcons.forum_outlined,
          onPressed: _busy ? null : () => _chat(talk),
        ),
      if (webex != null)
        (
          label: l10n.contactOpenWebex,
          icon: AppIcons.videocam_outlined,
          onPressed: openWebex,
        ),
    ];
    return ScreenScaffold(
      title: _savedId == null ? l10n.contactPreview : l10n.contactUnnamed,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contactContentWidth),
          child: ContactBody(
            children: [
              ContactCardPanel(
                card: card,
                picture: _picture,
                onEmail: writeEmail,
                onWebex: openWebex,
              ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: _ContactActions(actions),
                ),
              if (card.imageLink case final url? when _picture == null)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _loadImage(url),
                  icon: const Icon(AppIcons.image_outlined),
                  label: Text(l10n.contactLoadImage),
                ),
              if (_message case final message?) ContactStatus(message),
              if (_offerTalkLogin)
                FilledButton.tonal(
                  onPressed: _busy
                      ? null
                      : () => context.push(AppRoutes.community),
                  child: Text(l10n.contactConnectTalk),
                ),
              if (_busy) const LinearProgressIndicator(),
              if (_savedId == null || (_picture != null && !_savedPicture))
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(
                    _savedId == null
                        ? l10n.contactSaveProfile
                        : l10n.contactSaveImage,
                  ),
                ),
              if (_savedId case final id?)
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    TextButton.icon(
                      onPressed: _busy ? null : () => _editCategory(id),
                      icon: const Icon(AppIcons.label_outline),
                      label: Text(_category ?? l10n.contactAssignCategory),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => _delete(id),
                      child: Text(l10n.contactDelete),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

typedef _ContactAction = ({
  String label,
  IconData icon,
  VoidCallback? onPressed,
});

class _ContactActions extends StatelessWidget {
  const _ContactActions(this.actions);

  final List<_ContactAction> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final labelStyle = Theme.of(context).textTheme.labelLarge!;
      final direction = Directionality.of(context);
      final scaler = MediaQuery.textScalerOf(context);
      const horizontalPadding = AppSpacing.md;
      const verticalPadding = AppSpacing.xs;
      const iconSize = AppSizes.iconSmall;
      final labelWidth = math.max(
        1.0,
        constraints.maxWidth - 2 * horizontalPadding - iconSize - AppSpacing.sm,
      );
      // Let the largest translated or scaled label set the height of every
      // button, so long text can wrap without creating uneven touch targets.
      var height = AppSizes.minTouchTarget;
      for (final action in actions) {
        final painter = TextPainter(
          text: TextSpan(text: action.label, style: labelStyle),
          textDirection: direction,
          textScaler: scaler,
        )..layout(maxWidth: labelWidth);
        height = math.max(
          height,
          (painter.height + 2 * verticalPadding).ceilToDouble(),
        );
        painter.dispose();
      }

      final style = OutlinedButton.styleFrom(
        minimumSize: Size(0, height),
        padding: const EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: verticalPadding,
        ),
        iconSize: iconSize,
        textStyle: labelStyle,
        alignment: AlignmentDirectional.centerStart,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, action) in actions.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              style: style,
              onPressed: action.onPressed,
              icon: Icon(action.icon),
              label: Text(action.label),
            ),
          ],
        ],
      );
    },
  );
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({required this.initial, required this.suggestions});

  final String? initial;
  final List<String> suggestions;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, _label.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.contactCategory),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _label,
              maxLength: maxContactCategoryLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: l10n.contactCategoryLabel),
              onFieldSubmitted: (_) => _save(),
              validator: (label) => isContactCategory(label?.trim() ?? '')
                  ? null
                  : l10n.contactInvalidValue,
            ),
            if (widget.suggestions.isNotEmpty)
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final category in widget.suggestions)
                    TextButton(
                      onPressed: () => _label.text = category,
                      child: Text(category),
                    ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        if (widget.initial != null)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(l10n.contactClearCategory),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.contactSaveCategory)),
      ],
    );
  }
}
