// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_modules.dart';
import '../../../app/app_routes.dart';
import '../../../core/prefs/settings_controller.dart';
import '../../../core/site/campus_site.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/campus_map_providers.dart';

const String _campusAssets = 'assets/maps/campus';

/// Width over height of each overview drawing, from its SVG viewBox.
///
/// The panel is cut to the drawing, so it sits flush under the campus chips
/// instead of floating in an empty band. A test keeps this in step with the
/// assets.
@visibleForTesting
const Map<CampusSite, double> campusOverviewAspect = <CampusSite, double>{
  CampusSite.koethen: 949 / 845,
  CampusSite.bernburg: 949 / 757,
  CampusSite.dessau: 949 / 757,
};

/// Offline campus diagrams, with a scalable native building directory.
class CampusOverviewScreen extends ConsumerStatefulWidget {
  const CampusOverviewScreen({super.key});

  @override
  ConsumerState<CampusOverviewScreen> createState() =>
      _CampusOverviewScreenState();
}

class _CampusOverviewScreenState extends ConsumerState<CampusOverviewScreen> {
  CampusSite? _selectedCampus;

  Future<void> _openDirectory(CampusSite campus) async {
    final AssetBundle bundle = DefaultAssetBundle.of(context);
    final String asset = '$_campusAssets/${campus.storageValue}.json';
    final String? building = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext context) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _BuildingDirectory(bundle: bundle, asset: asset),
      ),
    );
    if (mounted && building != null) {
      context.push(AppRoutes.campusMapForBuilding(building));
    }
  }

  void _openFloorPlans(CampusSite campus) {
    ref.read(visibleSiteProvider.notifier).show(campus);
    context.push(AppRoutes.campusMapFloors);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final CampusSite? preferredCampus = ref.watch(
      settingsProvider.select((AppSettings settings) => settings.campusSite),
    );
    final CampusSite campus =
        _selectedCampus ?? preferredCampus ?? CampusSite.koethen;
    // The same masthead as every other screen, not a bare app bar.
    return ScreenScaffold(
      eyebrow: ModuleCategory.campus.label(l10n),
      title: l10n.campusMapTitle,
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) =>
              ListView(
                padding: EdgeInsets.fromLTRB(
                  context.metrics.screenPadding,
                  AppSpacing.md,
                  context.metrics.screenPadding,
                  0,
                ),
                children: <Widget>[
                  Semantics(
                    container: true,
                    label: l10n.campusMapSelectCampus,
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      children: <Widget>[
                        for (final CampusSite option in CampusSite.values)
                          ChoiceChip(
                            label: Text(option.label(l10n)),
                            selected: option == campus,
                            showCheckmark: true,
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            onSelected: (bool selected) {
                              if (selected) {
                                setState(() => _selectedCampus = option);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    // The drawing at full measure plus the zoom row, capped
                    // so a wide or landscape window still shows the buttons.
                    height: math.max(
                      AppSpacing.xxxl * 5,
                      math.min(
                        constraints.maxHeight * 0.67,
                        (constraints.maxWidth -
                                    2 * context.metrics.screenPadding) /
                                campusOverviewAspect[campus]! +
                            AppSizes.minTouchTarget,
                      ),
                    ),
                    child: _CampusDiagram(
                      key: ValueKey<CampusSite>(campus),
                      campus: campus,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  // Full width and stacked, so the two ways on are the same
                  // size rather than two pills of chance widths.
                  if (campus == CampusSite.koethen) ...<Widget>[
                    FilledButton.tonalIcon(
                      onPressed: () => _openFloorPlans(campus),
                      icon: const Icon(AppIcons.layers_outlined),
                      label: Text(l10n.campusMapFloorPlans),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  OutlinedButton.icon(
                    onPressed: () => _openDirectory(campus),
                    icon: const Icon(AppIcons.menu_book_outlined),
                    label: Text(l10n.campusMapBuildingDirectory),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
        ),
      ),
    );
  }
}

class _CampusDiagram extends StatefulWidget {
  const _CampusDiagram({required this.campus, super.key});

  final CampusSite campus;

  @override
  State<_CampusDiagram> createState() => _CampusDiagramState();
}

class _CampusDiagramState extends State<_CampusDiagram> {
  static const double _maxZoom = 8;
  static const double _zoomStep = 1.5;
  final TransformationController _transform = TransformationController();
  final GlobalKey _viewerKey = GlobalKey();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _zoom(double factor) {
    final Size? viewport = _viewerKey.currentContext?.size;
    if (viewport == null || viewport.isEmpty) return;
    final double scale = (_transform.value.getMaxScaleOnAxis() * factor).clamp(
      1.0,
      _maxZoom,
    );
    final Offset center = viewport.center(Offset.zero);
    final Offset offset = center - _transform.toScene(center) * scale;
    // The viewer's child fills the viewport. Keep its edges reachable at each
    // button-driven zoom, including when the user previously panned by hand.
    _transform.value = Matrix4.identity()
      ..translateByDouble(
        offset.dx.clamp(viewport.width * (1 - scale), 0),
        offset.dy.clamp(viewport.height * (1 - scale), 0),
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _showSource() {
    final AppLocalizations l10n = context.l10n;
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(l10n.campusMapOverviewInfo),
        content: Text(l10n.campusMapOverviewSource),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: ColoredBox(
        color: colors.surfaceContainerLow,
        child: Column(
          children: <Widget>[
            Expanded(
              child: InteractiveViewer(
                key: _viewerKey,
                transformationController: _transform,
                minScale: 1,
                maxScale: _maxZoom,
                child: SizedBox.expand(
                  child: SvgPicture.asset(
                    '$_campusAssets/${widget.campus.storageValue}.svg',
                    semanticsLabel: l10n.campusMapOverviewSemantic(
                      widget.campus.label(l10n),
                    ),
                    errorBuilder: (_, _, _) =>
                        Center(child: Text(l10n.campusMapUnavailable)),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<Matrix4>(
              valueListenable: _transform,
              builder: (BuildContext context, Matrix4 value, Widget? child) {
                final double zoom = value.getMaxScaleOnAxis();
                return Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    IconButton(
                      tooltip: l10n.campusMapOverviewInfo,
                      icon: const Icon(AppIcons.info_outline),
                      onPressed: _showSource,
                    ),
                    IconButton(
                      tooltip: l10n.campusMapZoomOut,
                      icon: const Icon(AppIcons.remove_circle_outline),
                      onPressed: zoom > 1 ? () => _zoom(1 / _zoomStep) : null,
                    ),
                    IconButton(
                      tooltip: l10n.campusMapZoomIn,
                      icon: const Icon(AppIcons.add_circle_outline),
                      onPressed: zoom < _maxZoom
                          ? () => _zoom(_zoomStep)
                          : null,
                    ),
                    IconButton(
                      tooltip: l10n.campusMapResetZoom,
                      icon: const Icon(AppIcons.zoom_out_map),
                      onPressed: zoom > 1
                          ? () => _transform.value = Matrix4.identity()
                          : null,
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectorySection {
  _DirectorySection(Map<String, Object?> json)
    : nameDe = json['nameDe'] as String,
      nameEn = json['nameEn'] as String,
      buildings = (json['buildings'] as List<Object?>)
          .cast<Map<String, Object?>>()
          .map(_DirectoryBuilding.new)
          .toList();

  static List<_DirectorySection> decode(String data) =>
      (jsonDecode(data) as List<Object?>)
          .cast<Map<String, Object?>>()
          .map(_DirectorySection.new)
          .toList();

  final String nameDe;
  final String nameEn;
  final List<_DirectoryBuilding> buildings;
}

class _DirectoryBuilding {
  _DirectoryBuilding(Map<String, Object?> json)
    : number = json['number'] as String,
      name = json['name'] as String,
      address = json['address'] as String?,
      details = json['details'] as String?,
      floorBuildingKey = json['floorBuildingKey'] as String?;

  final String number;
  final String name;
  final String? address;
  final String? details;
  final String? floorBuildingKey;
}

class _BuildingDirectory extends StatefulWidget {
  const _BuildingDirectory({required this.bundle, required this.asset});

  final AssetBundle bundle;
  final String asset;

  @override
  State<_BuildingDirectory> createState() => _BuildingDirectoryState();
}

class _BuildingDirectoryState extends State<_BuildingDirectory> {
  late final Future<List<_DirectorySection>> _sections = widget.bundle
      .loadString(widget.asset)
      .then(_DirectorySection.decode);

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final bool german = Localizations.localeOf(context).languageCode == 'de';
    return SafeArea(
      top: false,
      child: Column(
        children: <Widget>[
          ListTile(
            title: Text(
              l10n.campusMapBuildingDirectory,
              style: text.titleLarge,
            ),
            trailing: IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: const Icon(AppIcons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<_DirectorySection>>(
              future: _sections,
              builder:
                  (
                    BuildContext context,
                    AsyncSnapshot<List<_DirectorySection>> snapshot,
                  ) {
                    if (snapshot.hasError) {
                      return Center(child: Text(l10n.campusMapUnavailable));
                    }
                    final List<_DirectorySection>? groups = snapshot.data;
                    if (groups == null) return const LoadingView();
                    return ListView(
                      children: <Widget>[
                        for (final _DirectorySection group
                            in groups) ...<Widget>[
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              context.metrics.screenPadding,
                              AppSpacing.lg,
                              context.metrics.screenPadding,
                              AppSpacing.xs,
                            ),
                            child: Semantics(
                              header: true,
                              child: Text(
                                german ? group.nameDe : group.nameEn,
                                style: text.titleMedium,
                              ),
                            ),
                          ),
                          for (final _DirectoryBuilding building
                              in group.buildings)
                            ListTile(
                              minTileHeight: AppSizes.minTouchTarget,
                              leading: Text(
                                building.number,
                                style: text.labelLarge,
                              ),
                              title: Text(building.name),
                              subtitle:
                                  building.address == null &&
                                      building.details == null
                                  ? null
                                  : Text(
                                      <String>[
                                        ?building.address,
                                        ?building.details,
                                      ].join('\n'),
                                    ),
                              trailing: building.floorBuildingKey == null
                                  ? null
                                  : const Icon(AppIcons.chevron_right),
                              onTap: building.floorBuildingKey == null
                                  ? null
                                  : () =>
                                        Navigator.of(context)
                                            .pop(building.floorBuildingKey),
                            ),
                        ],
                      ],
                    );
                  },
            ),
          ),
        ],
      ),
    );
  }
}
