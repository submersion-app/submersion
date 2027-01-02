import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_grid.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/grid_layer_parts.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_layer_option.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_grid_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Grid layer's id in the catalogue.
const String kGridLayerId = 'grid';

/// The gap between neighbouring cells.
const double _gap = 1;

/// Room a figure keeps from its cell's edges.
const double _figureMargin = Spacing.s4;

/// How much diving a stretch of map holds (issue #6431): squares of even
/// size, each shaded by the dives inside it with the figure written on it.
/// Dive density shows the same as a glow, without numbers.
class GridLayer extends InsightsMapLayer {
  const GridLayer();

  @override
  String get id => kGridLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 16;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_grid;

  @override
  List<MapLayerOption<dynamic>> get savedOptions => [
    MapLayerOption.choice(
      'show',
      mapGridShowProvider,
      MapGridShow.values,
      MapGridShow.dives,
    ),
  ];

  @override
  Widget buildMapLayer(BuildContext context) => const _GridMapLayer();

  @override
  Widget buildOptions(BuildContext context) => const GridOptions();

  @override
  Widget buildLegend(BuildContext context) => const GridLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      GridCard(cellId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => watchSiteFramePoints(ref);
}

class _GridMapLayer extends ConsumerStatefulWidget {
  const _GridMapLayer();

  @override
  ConsumerState<_GridMapLayer> createState() => _GridMapLayerState();
}

class _GridMapLayerState extends ConsumerState<_GridMapLayer> {
  int? _reported;

  /// Tells the legend which level is drawn, after this frame: a provider
  /// cannot be written while the tree builds. A new level is a new set of
  /// cells, so it also closes the card of one that is gone.
  void _report(int level) {
    if (_reported == level) return;
    _reported = level;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(mapGridLevelProvider.notifier).state = level;
      final selection = ref.read(selectedMapItemProvider.notifier);
      final held = selection.state;
      if (held?.layerId == kGridLayerId &&
          parseGridCellId(held!.key)?.z != level) {
        selection.state = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final level = gridLevelForZoom(camera.zoom);
    _report(level);
    final cells = ref.watch(mapGridCellsProvider(level)).value;
    final scale = ref.watch(mapGridScaleProvider(level));
    if (cells == null || cells.isEmpty || scale == null) {
      return const SizedBox.shrink();
    }
    final show = ref.watch(mapGridShowProvider);
    final l10n = context.l10n;
    final world = camera.getWorldWidthAtZoom();
    final side = world / (1 << level);
    final origin = camera.pixelOrigin;
    final view = Offset.zero & camera.size;
    // The world repeats across the date line, and a view may hold the ends
    // of two copies (or, zoomed out, several whole ones).
    final firstWorld = (origin.dx / world).floor();
    final lastWorld = ((origin.dx + camera.size.width) / world).floor();

    return MobileLayerTransformer(
      child: Stack(
        children: [
          for (var w = firstWorld; w <= lastWorld; w++)
            for (final cell in cells.values)
              if (Rect.fromLTWH(
                    (w * world) + cell.key.x * side - origin.dx,
                    cell.key.y * side - origin.dy,
                    side,
                    side,
                  )
                  case final rect when rect.overlaps(view))
                Positioned.fromRect(
                  rect: rect.deflate(_gap / 2),
                  child: _CellBox(
                    key: ValueKey(
                      'insights_map_grid_cell_${gridCellId(cell.key)}'
                      '${w == 0 ? '' : '@$w'}',
                    ),
                    id: gridCellId(cell.key),
                    color: MapDataColors.sequentialAt(
                      quantileClass(gridValue(cell, show), scale.breaks),
                      scale.breaks.length + 1,
                    ),
                    figure: gridFigure(l10n, cell, show),
                    label: mapListJoin(l10n, [
                      l10n.insights_map_layer_grid,
                      gridValueLabel(l10n, gridValue(cell, show), show),
                      if (show != MapGridShow.sites)
                        l10n.insights_map_cluster_sites(cell.siteIds.length),
                    ]),
                  ),
                ),
        ],
      ),
    );
  }
}

/// One cell. The whole of it takes the tap; marks of layers drawn above it
/// take theirs first.
class _CellBox extends ConsumerWidget {
  const _CellBox({
    super.key,
    required this.id,
    required this.color,
    required this.figure,
    required this.label,
  });

  final String id;
  final Color color;
  final String figure;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selected = ref.watch(isMapItemSelected(kGridLayerId, id));
    void tap() => toggleMapSelection(ref, kGridLayerId, id);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: MapDataColors.outline,
      fontWeight: FontWeight.w700,
      // The lightest shade over a light basemap is too pale for white
      // alone.
      shadows: const [Shadow(blurRadius: 3), Shadow(blurRadius: 1)],
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: tap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color.withValues(alpha: kMapGridFillOpacity),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : MapDataColors.outline,
              width: selected ? 3 : 1,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, box) =>
                _fits(context, figure, style, box.biggest)
                ? Center(child: Text(figure, maxLines: 1, style: style))
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  /// Whether [text] fits a cell of [size] at the diver's text size. One
  /// that does not is left out rather than cut: half a number is a wrong
  /// one, and the card gives it.
  static bool _fits(
    BuildContext context,
    String text,
    TextStyle? style,
    Size size,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final fits =
        painter.width + 2 * _figureMargin <= size.width &&
        painter.height + 2 * _figureMargin <= size.height;
    painter.dispose();
    return fits;
  }
}
