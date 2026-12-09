// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/content_blocks_view.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../domain/community_guidelines.dart';
import '../domain/community_tags.dart';
import '../domain/talk_room.dart';
import 'community_messages.dart';
import 'community_moderator_sheet.dart';
import 'community_widgets.dart';

/// § 7.4 "Eigene Gruppe erstellen", or — with [editing] — the moderators'
/// form to change location and category of an existing group.
class CommunityGroupFormScreen extends ConsumerStatefulWidget {
  const CommunityGroupFormScreen({this.editing, super.key});

  final TalkRoom? editing;

  @override
  ConsumerState<CommunityGroupFormScreen> createState() =>
      _CommunityGroupFormScreenState();
}

class _CommunityGroupFormScreenState
    extends ConsumerState<CommunityGroupFormScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();
  bool _inDirectory = true;
  bool _allLocations = false;
  Set<String> _locations = <String>{};
  Set<String> _categories = <String>{};
  bool _accepted = false;

  /// An optional picture, set on the group right after it is created.
  Uint8List? _picture;
  bool _busy = false;
  bool _showErrors = false;
  bool _seeded = false;
  String? _error;

  bool get _editing => widget.editing != null;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _seed(CommunityVocabulary vocabulary) {
    if (_seeded) return;
    _seeded = true;
    final TalkRoom? room = widget.editing;
    if (room != null) {
      final CommunityTags tags = parseCommunityDescription(
        room.description,
        vocabulary,
      );
      _allLocations = tags.allLocations;
      _locations = <String>{...tags.locationSlugs};
      _categories = <String>{...tags.categorySlugs};
    }
  }

  bool get _hasLocation => _allLocations || _locations.isNotEmpty;

  bool get _canSubmit {
    if (_busy) return false;
    if (_editing) return _hasLocation;
    return _accepted;
  }

  Future<void> _submit(CommunityVocabulary vocabulary) async {
    final AppLocalizations l10n = context.l10n;
    setState(() => _showErrors = true);
    final bool needsLocation = _editing || _inDirectory;
    if ((!_editing && _name.text.trim().isEmpty) ||
        (needsLocation && !_hasLocation)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final CommunityTagSelection selection = CommunityTagSelection(
      allLocations: _allLocations,
      locationSlugs: _allLocations ? const <String>{} : _locations,
      categorySlugs: _categories,
    );
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      if (_editing) {
        await ref
            .read(communityGroupServiceProvider)
            .updateTags(widget.editing!, selection, vocabulary);
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.communityTagsSaved)),
        );
        Navigator.of(context).pop();
        return;
      }
      TalkRoom room;
      String created;
      try {
        room = await ref
            .read(communityGroupServiceProvider)
            .create(
              name: _name.text,
              description: _description.text,
              inDirectory: _inDirectory,
              selection: selection,
              vocabulary: vocabulary,
              picture: _picture,
            );
        created = l10n.communityCreated(room.displayName);
      } on CommunityGroupIncomplete catch (incomplete) {
        // The group exists: never offer "create" again, continue with it.
        room = incomplete.room;
        created = l10n.communityCreateIncomplete(room.displayName);
      }
      if (!mounted) return;
      await showCommunityModeratorSheet(context, room.token, created: created);
      if (!mounted) return;
      context.pushReplacement(AppRoutes.communityChat(room.token));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = communityFailureMessage(l10n, error);
      });
    }
  }

  Future<void> _pickPicture() async {
    try {
      final Uint8List? png = await ref
          .read(groupPicturePickerProvider)
          .pickGroupPicture();
      if (png != null && mounted) setState(() => _picture = png);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(communityFailureMessage(context.l10n, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    // A new group only needs the locations; editing needs every category
    // so that none of the group's tags is dropped unrecognised.
    final FutureProvider<CommunityVocabulary> source = _editing
        ? communityVocabularyProvider
        : communityCreationVocabularyProvider;
    final AsyncValue<CommunityVocabulary> vocabulary = ref.watch(source);
    return ScreenScaffold(
      title: _editing ? l10n.communityEditTags : l10n.communityCreateTitle,
      body: vocabulary.when(
        loading: () => const LoadingView(),
        error: (Object error, StackTrace _) => EmptyView(
          icon: AppIcons.error_outline,
          message: communityFailureMessage(l10n, error),
          action: FilledButton.icon(
            onPressed: () => ref.invalidate(source),
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.actionRetry),
          ),
        ),
        data: (CommunityVocabulary value) {
          _seed(value);
          return _form(context, value);
        },
      ),
    );
  }

  Widget _form(BuildContext context, CommunityVocabulary vocabulary) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool showTags = _editing || _inDirectory;
    final String locale = Localizations.localeOf(context).languageCode;
    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: context.metrics.screenPadding,
        vertical: AppSpacing.lg,
      ),
      children: <Widget>[
        if (!_editing) ...<Widget>[
          TextField(
            controller: _name,
            enabled: !_busy,
            maxLength: 255,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.communityGroupName,
              errorText: _showErrors && _name.text.trim().isEmpty
                  ? l10n.communityGroupNameRequired
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.fieldGap),
          TextField(
            controller: _description,
            enabled: !_busy,
            minLines: 3,
            maxLines: null,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.communityGroupDescription,
              alignLabelWithHint: true,
            ),
          ),
          if (ref.watch(talkCapabilitiesProvider).value?.canSetAvatar ??
              false) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            _PictureField(
              picture: _picture,
              enabled: !_busy,
              onPick: _pickPicture,
              onRemove: () => setState(() => _picture = null),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            header: true,
            child: Text(l10n.communityVisibility, style: text.titleMedium),
          ),
          RadioGroup<bool>(
            groupValue: _inDirectory,
            onChanged: (bool? v) {
              if (_busy || v == null) return;
              setState(() => _inDirectory = v);
            },
            child: Column(
              children: <Widget>[
                RadioListTile<bool>(
                  value: true,
                  title: Text(l10n.communityVisibilityDirectory),
                  subtitle: Text(l10n.communityVisibilityDirectoryHint),
                ),
                RadioListTile<bool>(
                  value: false,
                  title: Text(l10n.communityVisibilityPrivate),
                  subtitle: Text(l10n.communityVisibilityPrivateHint),
                ),
              ],
            ),
          ),
        ],
        if (showTags) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Semantics(
            header: true,
            child: Text(l10n.communityLocations, style: text.titleMedium),
          ),
          CheckboxListTile(
            value: _allLocations,
            title: Text(l10n.campusAllLocations),
            onChanged: _busy
                ? null
                : (bool? v) => setState(() => _allLocations = v ?? false),
          ),
          for (final CommunityTagOption o in vocabulary.locations)
            CheckboxListTile(
              value: _allLocations || _locations.contains(o.slug),
              title: Text(o.germanName),
              onChanged: _busy || _allLocations
                  ? null
                  : (bool? v) => setState(() {
                      _locations = <String>{..._locations};
                      v == true
                          ? _locations.add(o.slug)
                          : _locations.remove(o.slug);
                    }),
            ),
          if (_showErrors && !_hasLocation)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.metrics.screenPadding,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    AppIcons.error_outline,
                    size: AppSizes.iconSmall,
                    color: colors.error,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      l10n.communityErrorNoLocation,
                      style: text.bodySmall?.copyWith(color: colors.error),
                    ),
                  ),
                ],
              ),
            ),
          if (vocabulary.categories.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Semantics(
              header: true,
              child: Text(l10n.communityCategories, style: text.titleMedium),
            ),
            for (final CommunityTagOption o in vocabulary.categories)
              CheckboxListTile(
                value: _categories.contains(o.slug),
                title: Text(communityCategoryLabel(context, o)),
                onChanged: _busy
                    ? null
                    : (bool? v) => setState(() {
                        _categories = <String>{..._categories};
                        v == true
                            ? _categories.add(o.slug)
                            : _categories.remove(o.slug);
                      }),
              ),
          ],
        ],
        if (!_editing) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          CommunityGuidelinesPanel(
            locale: locale,
            showTagHint: _inDirectory,
            accepted: _accepted,
            onAccepted: _busy
                ? null
                : (bool v) => setState(() => _accepted = v),
          ),
        ] else ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Text(l10n.communityTagHint, style: text.bodyMedium),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: <Widget>[
              Icon(AppIcons.error_outline, color: colors.error),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  _error!,
                  style: text.bodyMedium?.copyWith(color: colors.error),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton.icon(
          onPressed: _canSubmit ? () => _submit(vocabulary) : null,
          icon: _busy
              ? const SizedBox.square(
                  dimension: AppSizes.iconSmall,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(_editing ? AppIcons.check : AppIcons.add),
          label: Text(
            _editing ? l10n.communitySave : l10n.communityCreateAction,
          ),
        ),
      ],
    );
  }
}

/// Title, text, tag hint, then the confirmation checkbox — in that order.
/// A version published in Strapi replaces the built-in ARB text.
class CommunityGuidelinesPanel extends ConsumerWidget {
  const CommunityGuidelinesPanel({
    required this.locale,
    required this.showTagHint,
    required this.accepted,
    required this.onAccepted,
    super.key,
  });

  final String locale;
  final bool showTagHint;
  final bool accepted;
  final ValueChanged<bool>? onAccepted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final CommunityGuidelines? published = ref
        .watch(communityGuidelinesProvider(locale))
        .value;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(
                published?.title ?? l10n.communityGuidelinesTitle,
                style: text.titleMedium,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (published != null)
              ContentBlocksView(blocks: published.body)
            else
              Text(l10n.communityGuidelinesText, style: text.bodyMedium),
            if (showTagHint) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    AppIcons.info_outline,
                    size: AppSizes.iconSmall,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(l10n.communityTagHint, style: text.bodyMedium),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: accepted,
              title: Text(l10n.communityGuidelinesConfirm),
              onChanged: onAccepted == null
                  ? null
                  : (bool? v) => onAccepted!(v ?? false),
            ),
          ],
        ),
      ),
    );
  }
}

/// Choose, show and drop the optional picture of a new group.
class _PictureField extends StatelessWidget {
  const _PictureField({
    required this.picture,
    required this.enabled,
    required this.onPick,
    required this.onRemove,
  });

  final Uint8List? picture;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final Uint8List? bytes = picture;
    return Row(
      children: <Widget>[
        Semantics(
          container: true,
          image: bytes != null,
          label: bytes != null ? l10n.communityGroupPictureChosen : null,
          excludeSemantics: true,
          child: ClipOval(
            child: SizedBox.square(
              dimension: AppSizes.minTouchTarget,
              child: bytes != null
                  ? Image.memory(bytes, fit: BoxFit.cover)
                  : ColoredBox(
                      color: colors.outline,
                      child: Icon(
                        AppIcons.groups_outlined,
                        size: AppSizes.iconSmall,
                        color: colors.textSecondary,
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.communityGroupPicture,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              Wrap(
                children: <Widget>[
                  TextButton(
                    onPressed: enabled ? onPick : null,
                    child: Text(
                      bytes == null
                          ? l10n.communityGroupPictureChoose
                          : l10n.communityPictureChange,
                    ),
                  ),
                  if (bytes != null)
                    TextButton(
                      onPressed: enabled ? onRemove : null,
                      child: Text(l10n.communityPictureRemove),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
