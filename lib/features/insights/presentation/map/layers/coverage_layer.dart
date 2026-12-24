import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Underwater coverage layer's id in the catalogue.
const String kCoverageLayerId = 'coverage';

/// How strongly one track tints the ground it passed over. Low enough that
/// a second and a third pass each read as stronger.
const double kCoverageAlpha = 0.3;

/// The ground the diver's underwater tracks passed over (issue #6086): a
/// band [kCoverageWidthMeters] wide along each, in metres on the ground, so
/// it keeps its true size as the map zooms. Where the bands of different
/// dives overlap, the tint is stronger: at a site dived many times this
/// shows what has been seen and where the gaps are.
///
/// It draws the tracks the Underwater tracks layer does, through the same
/// providers. It has no marks and no card: zoomed out a band is thinner
/// than a pixel.
class CoverageLayer extends InsightsMapLayer {
  const CoverageLayer();

  @override
  String get id => kCoverageLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.routesAndTrips;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 15;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_coverage;

  @override
  Widget buildMapLayer(BuildContext context) => const _CoverageMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _CoverageLegend();

  /// The anchors of the tracks it may draw a band along: without them the
  /// page would call a map that shows only this layer empty. A track that
  /// has loaded with no band is left out, so a map of only such tracks is
  /// called empty; Underwater tracks, which draws a glyph at every anchor,
  /// keeps them all.
  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) {
    final lines = ref.watch(mapRouteLinesProvider);
    return framePointsOf(ref.watch(mapRoutesProvider), (data) {
      return [
        for (final route in data.routes)
          if (!_hasNoBand(lines[route.id])) route.anchor,
      ];
    });
  }
}

/// Whether [line] has loaded with no band to draw along it: a band needs
/// two points. A line still loading (null) may yet have one.
bool _hasNoBand(MapLine? line) => line != null && line.length < 2;

class _CoverageMapLayer extends ConsumerWidget {
  const _CoverageMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(mapRouteLinesProvider);
    final bands = [
      for (final MapEntry(:key, :value) in lines.entries)
        if (!_hasNoBand(value)) (key, value),
    ];
    if (bands.isEmpty) return const SizedBox.shrink();
    final color = MapDataColors.coverage.withValues(alpha: kCoverageAlpha);
    // One layer per track. flutter_map paints a layer's lines of one style
    // as a single shape, which would give overlapping tracks one flat tint;
    // a layer each lets every pass add its own, while a track that crosses
    // itself still counts once.
    return Stack(
      children: [
        for (final (id, line) in bands)
          PolylineLayer(
            key: ValueKey('coverage_band_$id'),
            polylines: [
              Polyline(
                points: line,
                strokeWidth: kCoverageWidthMeters,
                useStrokeWidthInMeter: true,
                color: color,
                strokeCap: StrokeCap.round,
                strokeJoin: StrokeJoin.round,
              ),
            ],
          ),
      ],
    );
  }
}

class _CoverageLegend extends ConsumerWidget {
  const _CoverageLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final title = l10n.insights_map_layer_coverage;
    final lines = ref.watch(mapRouteLinesProvider);
    Widget swatch(double alpha) => Container(
      width: 20,
      height: 10,
      color: MapDataColors.coverage.withValues(alpha: alpha),
    );
    return MapLegendBlock.async<MapRoutes>(
      title: title,
      value: ref.watch(mapRoutesProvider),
      isEmpty: (data) => data.total == 0 && data.unanchored == 0,
      onRetry: () => ref.invalidate(mapRoutesProvider),
      data: (data) {
        // The swatches describe bands, so they show only while a track has
        // one or may yet have one. A track with none is counted, never
        // dropped without a word.
        final noBand = data.routes.where((r) => _hasNoBand(lines[r.id])).length;
        final banded = data.routes.length > noBand;
        return MapLegendBlock(
          title: title,
          rows: [
            if (banded) ...[
              (swatch(kCoverageAlpha), l10n.insights_map_legend_coverageOnce),
              (
                // Two passes laid over each other.
                swatch(1 - (1 - kCoverageAlpha) * (1 - kCoverageAlpha)),
                l10n.insights_map_legend_coverageMore,
              ),
            ],
          ],
          notes: [
            if (banded) ...[
              l10n.insights_map_legend_coverageWidth(
                units.formatDistance(kCoverageWidthMeters / 2),
              ),
              l10n.insights_map_legend_coverageZoom,
            ],
            if (noBand > 0) l10n.insights_map_legend_routesNoLine(noBand),
            if (data.unanchored > 0)
              l10n.insights_map_legend_unplacedTracks(data.unanchored),
          ],
        );
      },
    );
  }
}
