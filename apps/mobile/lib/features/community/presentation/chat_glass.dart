// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../application/chat_appearance_controller.dart';
import '../data/chat_wallpaper_files.dart';
import '../domain/chat_look.dart';

/// How wide one tile of a seamless pattern is shown, in logical pixels:
/// about a phone's width, so its motifs stay small.
const double _tileExtent = 360;

/// How strongly the frosted bars blur what passes under them.
const double _glassBlur = 24;

/// A chat's background, filling whatever it is given: the plain ground,
/// a bundled wallpaper in the light or dark version, or the person's own
/// picture. A picture that cannot be loaded leaves the plain ground.
///
/// Pictures are decoded at the size they are shown, not at full size: a
/// screen of [miniature]s holds twenty of them at once.
class ChatWallpaperView extends ConsumerWidget {
  const ChatWallpaperView({
    required this.wallpaper,
    this.miniature = false,
    super.key,
  });

  final ChatWallpaper wallpaper;

  /// Shows the wallpaper as the whole screen would, shrunk to this box, so
  /// a pattern keeps its proportions in a preview.
  final bool miniature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final Brightness brightness = colors.brightness;
    final double ratio = MediaQuery.devicePixelRatioOf(context);
    final Size screen = MediaQuery.sizeOf(context);
    final ChatWallpaperFiles files = ref.watch(chatWallpaperFilesProvider);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double width = box.hasBoundedWidth ? box.maxWidth : screen.width;
        final double height = box.hasBoundedHeight
            ? box.maxHeight
            : screen.height;
        final double factor = miniature && screen.width > 0
            ? width / screen.width
            : 1;
        int pixels(double logical) => math.max(1, (logical * ratio).round());
        final ColorFilter? motifs =
            wallpaper is PresetWallpaper &&
                (wallpaper as PresetWallpaper).preset.faint
            ? _strengthen(brightness)
            : null;
        final DecorationImage? image = switch (wallpaper) {
          NoWallpaper() => null,
          PresetWallpaper(:final ChatWallpaperPreset preset)
              when preset.tiled =>
            DecorationImage(
              image: ResizeImage(
                AssetImage(preset.asset(brightness)),
                width: pixels(_tileExtent * factor),
              ),
              scale: ratio,
              colorFilter: motifs,
              repeat: ImageRepeat.repeat,
              fit: BoxFit.none,
              alignment: Alignment.topLeft,
            ),
          // Portrait pictures on a taller screen: the height decides.
          PresetWallpaper(:final ChatWallpaperPreset preset) => DecorationImage(
            image: ResizeImage(
              AssetImage(preset.asset(brightness)),
              height: pixels(height),
            ),
            colorFilter: motifs,
            fit: BoxFit.cover,
          ),
          CustomWallpaper(:final String fileId) => DecorationImage(
            image: ResizeImage(files.image(fileId), height: pixels(height)),
            fit: BoxFit.cover,
          ),
        };
        return DecoratedBox(
          decoration: BoxDecoration(color: colors.background, image: image),
          child: wallpaper is CustomWallpaper
              ? ColoredBox(
                  color: colors.background.withValues(
                    alpha: AppColors.wallpaperVeilAlpha,
                  ),
                  child: const SizedBox.expand(),
                )
              : const SizedBox.expand(),
        );
      },
    );
  }
}

/// Pushes every colour of a faint pattern [AppColors.wallpaperMotifGain]
/// times further from the pattern's plain ground: the ground stays as it
/// is, the fine motifs on it become visible.
ColorFilter _strengthen(Brightness brightness) {
  final Color ground = brightness == Brightness.dark
      ? AppColors.wallpaperGroundDark
      : AppColors.wallpaperGroundLight;
  const double k = AppColors.wallpaperMotifGain;
  double offset(double channel) => (1 - k) * channel * 255;
  return ColorFilter.matrix(<double>[
    k, 0, 0, 0, offset(ground.r), //
    0, k, 0, 0, offset(ground.g), //
    0, 0, k, 0, offset(ground.b), //
    0, 0, 0, 1, 0, //
  ]);
}

/// A frosted bar over the wallpaper: the surface, slightly see-through and
/// blurring what lies under it, with a hairline on the side facing the
/// messages. With the stronger contrast on, or when [solid], it is opaque.
class ChatGlass extends StatelessWidget {
  const ChatGlass({
    required this.edge,
    required this.child,
    this.solid = false,
    super.key,
  });

  /// Where the hairline runs: below a header, above a composer.
  final VerticalDirection edge;
  final Widget child;

  /// An opaque bar without blur.
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final BorderSide line = BorderSide(
      color: colors.outline,
      width: AppSizes.hairline,
    );
    final Widget bar = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.highContrast || solid
            ? colors.surface
            : colors.surface.withValues(alpha: AppColors.glassAlpha),
        border: edge == VerticalDirection.down
            ? Border(bottom: line)
            : Border(top: line),
      ),
      child: child,
    );
    if (colors.highContrast || solid) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: _glassBlur, sigmaY: _glassBlur),
        child: bar,
      ),
    );
  }
}

/// A chat screen: the wallpaper over the whole screen, the messages
/// scrolling under a solid header and a frosted composer.
///
/// The wallpaper sits outside the part the keyboard moves, so it stays put
/// while the keyboard comes and goes. The header's and composer's heights
/// are measured, and [body] gets them as insets to keep its first and last
/// lines clear of the bars.
class ChatGlassScaffold extends StatefulWidget {
  const ChatGlassScaffold({
    required this.wallpaper,
    required this.header,
    required this.body,
    this.bottom,
    super.key,
  });

  final ChatWallpaper wallpaper;

  /// The masthead; the status bar's room is added above it.
  final Widget header;

  /// The content, told how much of it the bars and keyboard cover.
  final Widget Function(BuildContext context, EdgeInsets insets) body;

  /// The composer, if any; it brings its own room for the home indicator.
  final Widget? bottom;

  @override
  State<ChatGlassScaffold> createState() => _ChatGlassScaffoldState();
}

class _ChatGlassScaffoldState extends State<ChatGlassScaffold> {
  double _top = 0;
  double _bottom = 0;

  void _setTop(double h) {
    if (mounted && h != _top) setState(() => _top = h);
  }

  void _setBottom(double h) {
    if (mounted && h != _bottom) setState(() => _bottom = h);
  }

  @override
  Widget build(BuildContext context) {
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final Widget? bottom = widget.bottom;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ExcludeSemantics(child: ChatWallpaperView(wallpaper: widget.wallpaper)),
        Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: <Widget>[
              Positioned.fill(
                child: widget.body(
                  context,
                  EdgeInsets.only(
                    top: _top,
                    bottom: (bottom == null ? 0 : _bottom) + keyboard,
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _HeightReporter(
                  onHeight: _setTop,
                  // Solid: photos scrolling under a see-through header smeared
                  // their colours over the status bar and the chat's name.
                  child: ChatGlass(
                    edge: VerticalDirection.down,
                    solid: true,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: widget.header,
                      ),
                    ),
                  ),
                ),
              ),
              if (bottom != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: keyboard,
                  child: _HeightReporter(
                    onHeight: _setBottom,
                    child: ChatGlass(edge: VerticalDirection.up, child: bottom),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tells its height after each layout that changed it, a frame later.
class _HeightReporter extends SingleChildRenderObjectWidget {
  const _HeightReporter({required this.onHeight, super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeightReporter(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeightReporter renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderHeightReporter extends RenderProxyBox {
  _RenderHeightReporter(this.onHeight);

  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final double height = size.height;
    if (height == _last) return;
    _last = height;
    SchedulerBinding.instance.addPostFrameCallback((_) => onHeight(height));
  }
}
