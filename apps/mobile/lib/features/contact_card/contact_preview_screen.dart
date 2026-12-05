// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_routes.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
import '../community/data/group_picture.dart';
import '../nextcloud/domain/nextcloud_contact_image.dart';
import 'contact_card.dart';
import 'contact_card_providers.dart';
import 'contact_card_widgets.dart';
import 'contact_chat.dart';
import 'contact_image_service.dart';

class ContactPreviewScreen extends ConsumerStatefulWidget {
  const ContactPreviewScreen({super.key, required this.card, this.savedId});

  final ContactCard card;
  final String? savedId;

  @override
  ConsumerState<ContactPreviewScreen> createState() =>
      _ContactPreviewScreenState();
}

class _ContactPreviewScreenState extends ConsumerState<ContactPreviewScreen> {
  String? _savedId;
  Uint8List? _picture;
  bool _savedPicture = false;
  bool _busy = false;
  bool _offerTalkLogin = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _savedId = widget.savedId;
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
    return ScreenScaffold(
      title: _savedId == null ? l10n.contactPreview : l10n.contactUnnamed,
      body: ContactBody(
        children: [
          if (_picture case final picture?) ContactPicture(picture),
          if (card.imageLink case final url? when _picture == null)
            OutlinedButton(
              onPressed: _busy ? null : () => _loadImage(url),
              child: Text(l10n.contactLoadImage),
            ),
          for (final field in ContactField.values)
            if (card.fields[field] case final value?)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contactFieldLabel(l10n, field),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  SelectableText(value),
                ],
              ),
          if (card.fields[ContactField.profile] case final url?)
            OutlinedButton(
              onPressed: _busy ? null : () => _openLink(url),
              child: Text(l10n.contactOpenProfile),
            ),
          if (card.fields[ContactField.webex] case final url?)
            OutlinedButton(
              onPressed: _busy ? null : () => _openLink(url),
              child: Text(l10n.contactOpenWebex),
            ),
          if (card.talkId case final id?) ...[
            Text(l10n.contactChatUnverified),
            OutlinedButton(
              onPressed: _busy ? null : () => _chat(id),
              child: Text(l10n.contactChat),
            ),
          ],
          if (_message case final message?) ContactStatus(message),
          if (_offerTalkLogin)
            FilledButton.tonal(
              onPressed: _busy ? null : () => context.push(AppRoutes.community),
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
            OutlinedButton(
              onPressed: _busy ? null : () => _delete(id),
              child: Text(l10n.contactDelete),
            ),
        ],
      ),
    );
  }
}
