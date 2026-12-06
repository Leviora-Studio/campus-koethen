// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/rendering.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
import '../nextcloud/application/nextcloud_account_controller.dart';
import '../nextcloud/application/nextcloud_providers.dart';
import '../nextcloud/domain/nextcloud_contact_image.dart';
import '../nextcloud/domain/nextcloud_failure.dart';
import '../nextcloud/presentation/nextcloud_messages.dart';
import 'contact_card.dart';
import 'contact_card_providers.dart';
import 'contact_card_store.dart';
import 'contact_card_widgets.dart';
import 'contact_chat.dart';

class ContactShareScreen extends ConsumerStatefulWidget {
  const ContactShareScreen({super.key, required this.profile});

  final ContactProfile profile;

  @override
  ConsumerState<ContactShareScreen> createState() => _ContactShareScreenState();
}

class _ContactShareScreenState extends ConsumerState<ContactShareScreen> {
  late final Set<ContactField> _fields = widget.profile.card.fields.keys
      .toSet();
  TalkContactSession? _talkConsent;
  bool _talkDefaultApplied = false;
  bool _includeImage = true;
  bool _busy = false;
  bool _generated = false;
  int? _imageGeneration;
  NextcloudContactShare? _imageShare;
  String? _message;

  @override
  void initState() {
    super.initState();
    ref.listenManual(contactTalkSessionProvider, (_, session) {
      if (_talkDefaultApplied ||
          session == null ||
          !isContactTalkId(session.userId)) {
        return;
      }
      _talkDefaultApplied = true;
      setState(() => _talkConsent = session);
    }, fireImmediately: true);
  }

  void _update(VoidCallback update) => setState(() {
    update();
    _generated = false;
    _imageShare = null;
    _message = null;
  });

  String? get _filesOwner =>
      ref.read(nextcloudAccountControllerProvider).asData?.value?.userId;

  Future<void> _generate() async {
    if (_busy) return;
    // Once generation starts, a later account load or switch must not add
    // an ID to this QR code or silently select a different account.
    _talkDefaultApplied = true;
    final l10n = context.l10n;
    final session = ref.read(contactTalkSessionProvider);
    final owner = _filesOwner;
    final generation = ref.read(nextcloudSessionGenerationProvider);
    final picture = widget.profile.picture;
    final publish = _includeImage && owner != null && picture != null;
    final card = widget.profile.card;
    try {
      // Check the QR size before any upload. Reserve room for the longest
      // permitted public link even if Nextcloud returns a shorter one.
      card
          .select(
            _fields,
            talkId: talkIdForShare(_talkConsent, session),
            imageLink: publish
                ? 'https://cloud.hs-anhalt.de/index.php/s/${'x' * 64}'
                : null,
          )
          .encode();
    } on FormatException {
      setState(() {
        _generated = false;
        _imageShare = null;
        _message = l10n.contactQrSize;
      });
      return;
    }

    setState(() {
      _busy = true;
      _generated = false;
      _imageShare = null;
      _message = null;
    });
    try {
      NextcloudContactShare? share;
      if (publish) {
        final confirmed = await confirmContactAction(
          context,
          title: l10n.contactPublicImageTitle,
          message: l10n.contactPublicImageBody,
          action: l10n.contactPublicImageConfirm,
        );
        if (!mounted || !confirmed) return;
        try {
          if (_filesOwner != owner ||
              ref.read(nextcloudSessionGenerationProvider) != generation) {
            throw const NextcloudFailure(NextcloudFailureKind.notConnected);
          }
          share = await ref.read(contactImageServiceProvider).publish(picture);
        } catch (error) {
          if (!mounted) return;
          final reason = error is NextcloudFailure
              ? nextcloudFailureMessage(l10n, error)
              : l10n.contactPublishFailed;
          setState(() {
            _includeImage = false;
            _message = l10n.contactShareWithoutImage(reason);
          });
        } finally {
          if (mounted) ref.invalidate(contactImagePublicationsProvider);
        }
      }
      if (!mounted) return;
      setState(() {
        _imageShare = share;
        _imageGeneration = generation;
        _generated = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(contactTalkSessionProvider);
    final filesAccount = ref.watch(nextcloudAccountControllerProvider);
    final generation = ref.watch(nextcloudSessionGenerationProvider);
    final talkId = talkIdForShare(_talkConsent, session);
    final canShareTalk = session != null && isContactTalkId(session.userId);
    final hasPicture = widget.profile.picture != null;
    final canShareImage = hasPicture && filesAccount.asData?.value != null;
    final awaitingFileAccount =
        hasPicture && _includeImage && filesAccount.isLoading;
    final share =
        _imageGeneration == generation &&
            canShareImage &&
            !(_imageShare?.expiry.isDue(DateTime.now()) ?? true)
        ? _imageShare
        : null;
    String? payload;
    if (_generated) {
      try {
        payload = widget.profile.card
            .select(_fields, talkId: talkId, imageLink: share?.link.toString())
            .encode();
      } on FormatException {
        // A selected account may have disconnected during image upload.
      }
    }

    return ScreenScaffold(
      title: l10n.contactShare,
      body: ContactBody(
        children: [
          Text(l10n.contactSelection),
          for (final field in ContactField.values)
            if (widget.profile.card.fields[field] case final value?)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(contactFieldLabel(l10n, field)),
                subtitle: Text(value),
                value: _fields.contains(field),
                onChanged: _busy
                    ? null
                    : (checked) => _update(() {
                        if (checked ?? false) {
                          _fields.add(field);
                        } else {
                          _fields.remove(field);
                        }
                      }),
              ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.contactShareChat),
            subtitle: Text(
              canShareTalk
                  ? l10n.contactShareChatHint
                  : l10n.contactShareChatUnavailable,
            ),
            value: talkId != null,
            onChanged: _busy || !canShareTalk
                ? null
                : (checked) => _update(
                    () => _talkConsent = checked == true ? session : null,
                  ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.contactShareImage),
            subtitle: Text(
              !hasPicture
                  ? l10n.contactShareImageNeedsPicture
                  : canShareImage
                  ? l10n.contactShareImageHint
                  : l10n.contactShareImageNeedsAccount,
            ),
            value: _includeImage && canShareImage,
            onChanged: _busy || !canShareImage
                ? null
                : (checked) => _update(() => _includeImage = checked == true),
          ),
          if (hasPicture && !filesAccount.isLoading && !canShareImage)
            OutlinedButton(
              onPressed: _busy ? null : () => context.push(AppRoutes.nextcloud),
              child: Text(l10n.nextcloudConnect),
            ),
          FilledButton(
            onPressed: _busy || awaitingFileAccount ? null : _generate,
            child: Text(l10n.contactShowQr),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_message case final message?) ContactStatus(message),
          if (payload case final encoded?)
            Center(
              child: BarcodeView(
                encoded,
                width: 320,
                height: 320,
                semanticLabel: l10n.contactQrLabel,
                errorBuilder: (context, _) =>
                    Text(context.l10n.contactQrUnavailable),
              ),
            )
          else if (_generated && _message == null)
            ContactStatus(l10n.contactQrSize),
          if (share != null && payload != null)
            ContactStatus(
              l10n.contactImageExpiry(
                MaterialLocalizations.of(
                  context,
                ).formatMediumDate(share.expiry.date),
              ),
            ),
        ],
      ),
    );
  }
}
