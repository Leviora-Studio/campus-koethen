// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/prefs/settings_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/appearance_preferences.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/section_header.dart';
import '../../../l10n/l10n.dart';
import '../application/chat_appearance_controller.dart';
import '../domain/chat_look.dart';
import 'chat_glass.dart';
import 'chat_spacing.dart';

/// The name of a bundled wallpaper, for its tile and for screen readers.
String chatWallpaperName(AppLocalizations l10n, ChatWallpaperPreset preset) =>
    switch (preset.id) {
      '01-doodles' => l10n.chatWallpaperDoodles,
      '02-confetti' => l10n.chatWallpaperConfetti,
      '03-botanical' => l10n.chatWallpaperBotanical,
      '04-paper' => l10n.chatWallpaperPaper,
      '05-science' => l10n.chatWallpaperScience,
      '06-gradient' => l10n.chatWallpaperGradient,
      '07-waves' => l10n.chatWallpaperWaves,
      '08-contours' => l10n.chatWallpaperContours,
      '09-mesh' => l10n.chatWallpaperMesh,
      '10-sky' => l10n.chatWallpaperSky,
      '11-leaves' => l10n.chatWallpaperLeaves,
      '12-informatik' => l10n.chatWallpaperComputing,
      '13-ingenieurwesen' => l10n.chatWallpaperEngineering,
      '14-biotechnologie' => l10n.chatWallpaperBiotech,
      '15-architektur-vermessung' => l10n.chatWallpaperSurveying,
      '16-design' => l10n.chatWallpaperDesign,
      '17-wirtschaft' => l10n.chatWallpaperBusiness,
      '18-oekotrophologie' => l10n.chatWallpaperNutrition,
      '19-tiere' => l10n.chatWallpaperPond,
      '20-architektur' => l10n.chatWallpaperArches,
      '21-autos' => l10n.chatWallpaperRoad,
      _ => l10n.chatWallpaper,
    };

/// The name of an accent family.
String accentSchemeName(AppLocalizations l10n, AccentScheme scheme) =>
    switch (scheme) {
      AccentScheme.pink => l10n.settingsAccentPink,
      AccentScheme.green => l10n.settingsAccentGreen,
      AccentScheme.blue => l10n.settingsAccentBlue,
      AccentScheme.violet => l10n.settingsAccentViolet,
      AccentScheme.amber => l10n.settingsAccentAmber,
    };

/// How chats look. Without [token] for all chats, with their spacing; with
/// it for one chat, whose own colour and background then go over the look
/// of all chats. Nothing of it leaves the device.
class ChatAppearanceScreen extends ConsumerWidget {
  const ChatAppearanceScreen({this.token, super.key});

  /// The chat whose own look is set; `null` for all chats.
  final String? token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final ChatAppearance all = ref.watch(chatAppearanceProvider);
    final ChatAppearanceController allChats = ref.read(
      chatAppearanceProvider.notifier,
    );
    final String? token = this.token;
    final ChatLookOverride? own = token == null
        ? null
        : ref.watch(chatLookOverrideProvider(token));
    final ChatLook look = all.look.withOverride(own);
    final AccentScheme appAccent = ref.watch(
      settingsProvider.select((AppSettings s) => s.accentScheme),
    );

    Future<void> setOwn({
      required ChatWallpaper? wallpaper,
      required ChatColour? colour,
    }) => ref
        .read(chatLooksProvider.notifier)
        .set(token!, ChatLookOverride(wallpaper: wallpaper, colour: colour));

    Future<void> ownPicture() async {
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      try {
        if (token == null) {
          await allChats.useOwnPicture();
        } else {
          await ref.read(chatLooksProvider.notifier).useOwnPicture(token);
        }
      } catch (_) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.chatWallpaperOwnFailed)),
        );
      }
    }

    return ScreenScaffold(
      title: token == null ? l10n.chatAppearance : l10n.chatAppearanceThisChat,
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
        children: <Widget>[
          _Preview(look: look, spacing: ChatSpacing.of(all.messageDensity)),
          if (token == null) ...<Widget>[
            SectionHeader(label: l10n.chatDensityList),
            _DensityChoice(
              value: all.listDensity,
              onChanged: allChats.setListDensity,
            ),
            SectionHeader(label: l10n.chatDensityMessages),
            _DensityChoice(
              value: all.messageDensity,
              onChanged: allChats.setMessageDensity,
            ),
          ],
          SectionHeader(label: l10n.chatColour),
          _ColourChoice(
            appAccent: appAccent,
            allChats: token == null ? null : all.look.colour,
            selected: token == null ? all.look.colour : own?.colour,
            onChanged: (ChatColour? colour) => token == null
                ? allChats.setColour(colour!)
                : setOwn(wallpaper: own?.wallpaper, colour: colour),
          ),
          SectionHeader(label: l10n.chatWallpaper),
          _WallpaperChoice(
            allChats: token == null ? null : all.look.wallpaper,
            selected: token == null ? all.look.wallpaper : own?.wallpaper,
            onChanged: (ChatWallpaper? wallpaper) => token == null
                ? allChats.setWallpaper(wallpaper!)
                : setOwn(wallpaper: wallpaper, colour: own?.colour),
            onOwnPicture: ownPicture,
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.metrics.screenPadding,
              AppSpacing.md,
              context.metrics.screenPadding,
              0,
            ),
            child: Text(
              l10n.chatWallpaperOwnNote,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A slice of a chat with the chosen look: a day, a message from someone
/// else and an own answer, on the wallpaper in the chat's colour.
class _Preview extends StatelessWidget {
  const _Preview({required this.look, required this.spacing});

  static const double _height = 232;

  final ChatLook look;
  final ChatSpacing spacing;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AccentScheme? accent = look.colour.scheme;
    final ThemeData theme = accent == null
        ? Theme.of(context)
        : AppTheme.withAccent(Theme.of(context), accent);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.metrics.screenPadding,
        AppSpacing.lg,
        context.metrics.screenPadding,
        0,
      ),
      child: Semantics(
        container: true,
        label: l10n.chatAppearancePreviewLabel,
        child: Theme(
          data: theme,
          child: Builder(
            builder: (BuildContext context) {
              final AppColors colors = context.colors;
              return ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.card),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: colors.outline,
                      width: AppSizes.hairline,
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.card),
                  ),
                  child: SizedBox(
                    height: _height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        ExcludeSemantics(
                          child: ChatWallpaperView(
                            wallpaper: look.wallpaper,
                            miniature: true,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              _PreviewPill(l10n.chatDayToday),
                              SizedBox(height: spacing.runGap),
                              _PreviewBubble(
                                text: l10n.chatAppearancePreviewOther,
                                own: false,
                                spacing: spacing,
                              ),
                              SizedBox(height: spacing.runGap),
                              _PreviewBubble(
                                text: l10n.chatAppearancePreviewOwn,
                                own: true,
                                spacing: spacing,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PreviewPill extends StatelessWidget {
  const _PreviewPill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surface.withValues(alpha: AppColors.glassAlpha),
        shape: StadiumBorder(
          side: BorderSide(color: colors.outline, width: AppSizes.hairline),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({
    required this.text,
    required this.own,
    required this.spacing,
  });

  final String text;
  final bool own;
  final ChatSpacing spacing;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    const Radius round = Radius.circular(AppRadius.card);
    const Radius tight = Radius.circular(AppRadius.tight);
    return Align(
      alignment: own
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: 0.78,
        alignment: own
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Align(
          alignment: own
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: own ? colors.primaryContainer : colors.surfaceVariant,
              borderRadius: BorderRadiusDirectional.only(
                topStart: round,
                topEnd: round,
                bottomStart: own ? round : tight,
                bottomEnd: own ? tight : round,
              ),
            ),
            child: Padding(
              padding: spacing.bubblePadding,
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: own
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Comfortable, standard or compact, with the choice marked by a tick.
class _DensityChoice extends StatelessWidget {
  const _DensityChoice({required this.value, required this.onChanged});

  final ChatDensity value;
  final ValueChanged<ChatDensity> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.metrics.screenPadding),
      child: SegmentedButton<ChatDensity>(
        segments: <ButtonSegment<ChatDensity>>[
          ButtonSegment<ChatDensity>(
            value: ChatDensity.comfortable,
            label: Text(l10n.chatDensityComfortable),
          ),
          ButtonSegment<ChatDensity>(
            value: ChatDensity.standard,
            label: Text(l10n.chatDensityStandard),
          ),
          ButtonSegment<ChatDensity>(
            value: ChatDensity.compact,
            label: Text(l10n.chatDensityCompact),
          ),
        ],
        selected: <ChatDensity>{value},
        showSelectedIcon: true,
        onSelectionChanged: (Set<ChatDensity> s) => onChanged(s.single),
      ),
    );
  }
}

/// The colours as round swatches with their names. For one chat the first
/// is "like all chats" (`null`).
class _ColourChoice extends StatelessWidget {
  const _ColourChoice({
    required this.appAccent,
    required this.allChats,
    required this.selected,
    required this.onChanged,
  });

  final AccentScheme appAccent;

  /// The colour of all chats, when one chat is set; else `null`.
  final ChatColour? allChats;
  final ChatColour? selected;
  final ValueChanged<ChatColour?> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final Brightness brightness = Theme.of(context).brightness;
    Color shown(ChatColour colour) =>
        AppColors.forScheme(colour.scheme ?? appAccent, brightness).primary;
    final ChatColour? all = allChats;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.metrics.screenPadding - AppSpacing.xs,
      ),
      // Equal columns that fill the width, so the rows line up.
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final int columns = math.max(
            4,
            ((box.maxWidth + AppSpacing.xs) /
                    (_Swatch.minWidth + AppSpacing.xs))
                .floor(),
          );
          final double width =
              (box.maxWidth - (columns - 1) * AppSpacing.xs) / columns;
          return Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.sm,
            children: <Widget>[
              if (all != null)
                _Swatch(
                  width: width,
                  colour: shown(all),
                  label: l10n.chatLookLikeAll,
                  icon: AppIcons.link,
                  selected: selected == null,
                  onTap: () => onChanged(null),
                ),
              _Swatch(
                width: width,
                colour: shown(const ChatColour.app()),
                label: l10n.chatColourApp,
                icon: AppIcons.settings_outlined,
                selected: selected == const ChatColour.app(),
                onTap: () => onChanged(const ChatColour.app()),
              ),
              for (final AccentScheme scheme in AccentScheme.values)
                _Swatch(
                  width: width,
                  colour: shown(ChatColour(scheme)),
                  label: accentSchemeName(l10n, scheme),
                  selected: selected == ChatColour(scheme),
                  onTap: () => onChanged(ChatColour(scheme)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.width,
    required this.colour,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  /// The narrowest a swatch gets: its label still fits beside the others.
  static const double minWidth = 76;
  static const double _dot = 40;

  final double width;
  final Color colour;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Marks the two choices that follow something else.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color ink =
        ThemeData.estimateBrightnessForColor(colour) == Brightness.dark
        ? colors.onPrimary
        : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Column(
              children: <Widget>[
                // A ring around the chosen one, and a tick inside it: not
                // the colour alone tells which is chosen.
                Container(
                  padding: const EdgeInsets.all(AppSpacing.xxs),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? colors.textPrimary : Colors.transparent,
                      width: AppSizes.rule,
                    ),
                  ),
                  child: Container(
                    width: _dot,
                    height: _dot,
                    decoration: BoxDecoration(
                      color: colour,
                      shape: BoxShape.circle,
                    ),
                    child: selected
                        ? Icon(AppIcons.check, color: ink)
                        : icon == null
                        ? null
                        : Icon(icon, color: ink, size: AppSizes.iconSmall),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The backgrounds as miniature screens. For one chat the first is "like
/// all chats" (`null`); the last always picks an own picture.
class _WallpaperChoice extends StatelessWidget {
  const _WallpaperChoice({
    required this.allChats,
    required this.selected,
    required this.onChanged,
    required this.onOwnPicture,
  });

  /// Smallest width of a tile; the grid fits as many as there is room for.
  static const double _minTile = 72;

  /// The background of all chats, when one chat is set; else `null`.
  final ChatWallpaper? allChats;
  final ChatWallpaper? selected;
  final ValueChanged<ChatWallpaper?> onChanged;
  final VoidCallback onOwnPicture;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ChatWallpaper? all = allChats;
    final ChatWallpaper? chosen = selected;
    final List<Widget> tiles = <Widget>[
      if (all != null)
        _WallpaperTile(
          wallpaper: all,
          label: l10n.chatLookLikeAll,
          caption: l10n.chatLookLikeAll,
          selected: chosen == null,
          onTap: () => onChanged(null),
        ),
      _WallpaperTile(
        wallpaper: const NoWallpaper(),
        label: l10n.chatWallpaperNone,
        caption: l10n.chatWallpaperNone,
        selected: chosen is NoWallpaper,
        onTap: () => onChanged(const NoWallpaper()),
      ),
      for (final ChatWallpaperPreset preset in chatWallpaperPresets)
        _WallpaperTile(
          wallpaper: PresetWallpaper(preset),
          label: chatWallpaperName(l10n, preset),
          selected: chosen == PresetWallpaper(preset),
          onTap: () => onChanged(PresetWallpaper(preset)),
        ),
      _WallpaperTile(
        wallpaper: chosen is CustomWallpaper ? chosen : const NoWallpaper(),
        label: l10n.chatWallpaperOwn,
        caption: l10n.chatWallpaperOwn,
        icon: AppIcons.image_outlined,
        selected: chosen is CustomWallpaper,
        onTap: onOwnPicture,
      ),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.metrics.screenPadding),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final int columns = math.max(
            3,
            ((box.maxWidth + AppSpacing.sm) / (_minTile + AppSpacing.sm))
                .floor(),
          );
          return GridView.count(
            crossAxisCount: columns,
            mainAxisSpacing: AppSpacing.sm,
            crossAxisSpacing: AppSpacing.sm,
            childAspectRatio: 9 / 16,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: tiles,
          );
        },
      ),
    );
  }
}

class _WallpaperTile extends StatelessWidget {
  const _WallpaperTile({
    required this.wallpaper,
    required this.label,
    required this.selected,
    required this.onTap,
    this.caption,
    this.icon,
  });

  final ChatWallpaper wallpaper;

  /// Read out, and the tile's name.
  final String label;

  /// Written on the tile where the picture alone does not say what it is.
  final String? caption;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final BorderRadius radius = BorderRadius.circular(AppRadius.badge);
    final String? caption = this.caption;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ChatWallpaperView(wallpaper: wallpaper, miniature: true),
              if (caption != null || icon != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (icon case final IconData i)
                          Icon(i, color: colors.textSecondary),
                        if (caption != null)
                          Text(
                            caption,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelSmall?.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              // The frame: a hairline normally, a strong ring and a tick
              // when chosen.
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: selected ? colors.textPrimary : colors.outline,
                    width: selected ? AppSizes.rule : AppSizes.hairline,
                  ),
                ),
              ),
              if (selected)
                PositionedDirectional(
                  top: AppSpacing.xs,
                  end: AppSpacing.xs,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.textPrimary,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xxs),
                      child: Icon(
                        AppIcons.check,
                        size: AppSizes.iconSmall,
                        color: colors.surface,
                      ),
                    ),
                  ),
                ),
              // On top, so the ripple shows over the picture.
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
