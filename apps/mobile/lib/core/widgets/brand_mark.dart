// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';

/// Binding brand assets used by the app UI.
abstract final class BrandAssets {
  /// Squircle app icon with transparent corners (developer kit master).
  static const String icon = 'assets/branding/campi-anhalt-icon.png';

  /// Two-line wordmark with icon for light surfaces (developer kit banner
  /// "zweizeilig, hell-akzent"), transparent background.
  static const String logo = 'assets/branding/campi-anhalt-logo.png';

  static const int iconPixelWidth = 1024;
  static const int logoPixelWidth = 1030;
  static const int logoPixelHeight = 472;
}

int _decodeWidth(
  BuildContext context,
  double logicalWidth,
  int sourcePixelWidth,
) {
  final double devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
  return (logicalWidth * devicePixelRatio).ceil().clamp(1, sourcePixelWidth);
}

/// The binding Campi Anhalt app icon: the 3D campus on its berry squircle.
///
/// The asset carries its own rounded shape and transparent corners, so it
/// sits on any surface without an extra tile.
class BrandMark extends StatelessWidget {
  const BrandMark({this.size = 28, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.appTitle,
      image: true,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Image.asset(
          BrandAssets.icon,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          cacheWidth: _decodeWidth(context, size, BrandAssets.iconPixelWidth),
        ),
      ),
    );
  }
}

/// The complete, binding Campi Anhalt logo: icon plus two-line wordmark.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({this.width = 300, super.key});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.appTitle,
      image: true,
      excludeSemantics: true,
      // The light tile spans the full measure, like the cards below it; the
      // logo keeps its own width, centred on the tile.
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: ColoredBox(
          color: AppColors.light.background,
          child: Center(
            heightFactor: 1,
            child: SizedBox(
              width: width,
              child: AspectRatio(
                aspectRatio:
                    BrandAssets.logoPixelWidth / BrandAssets.logoPixelHeight,
                child: Image.asset(
                  BrandAssets.logo,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  cacheWidth: _decodeWidth(
                    context,
                    width,
                    BrandAssets.logoPixelWidth,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
