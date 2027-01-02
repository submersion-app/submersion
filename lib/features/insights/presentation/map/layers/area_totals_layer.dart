import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_area_totals.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/time_at_depth_format.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/world_copies.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Area totals layer's id in the catalogue.
const String kAreaTotalsLayerId = 'areaTotals';

/// The least time between two counts while the map moves. The last move is
/// always counted, when this runs out after it.
const Duration kAreaTotalsPace = Duration(milliseconds: 150);

/// The box's widest.
const double _maxWidth = 280;

/// The row the page's "not on the map" chip takes at the top, and the
/// corner buttons on a map too low for a column of them.
const double _topRow = Spacing.s48 + Spacing.s8;

/// Figures for a stretch of map that is not one site (issue #6431): the
/// dives at the sites in view, recounted as the map moves. It draws nothing
/// on the map itself; its box sits at the top, where a phone's closed legend
/// and an open card leave it in sight.
class AreaTotalsLayer extends InsightsMapLayer {
  const AreaTotalsLayer();

  @override
  String get id => kAreaTotalsLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  /// Over every mark: it is a box, and a mark drawn on it would hide its
  /// figures.
  @override
  int get drawOrder => 90;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_areaTotals;

  @override
  Widget buildMapLayer(BuildContext context) => const _AreaTotalsBox();

  @override
  Widget buildLegend(BuildContext context) => MapLegendBlock(
    title: context.l10n.insights_map_layer_areaTotals,
    notes: [context.l10n.insights_map_area_legend],
  );
}

class _AreaTotalsBox extends ConsumerStatefulWidget {
  const _AreaTotalsBox();

  @override
  ConsumerState<_AreaTotalsBox> createState() => _AreaTotalsBoxState();
}

class _AreaTotalsBoxState extends ConsumerState<_AreaTotalsBox> {
  Timer? _pace;

  /// Whether the map has moved since the last count.
  bool _moved = false;

  /// The last count and what it was made from.
  AreaTotals? _totals;
  List<SiteMapAggregate>? _sites;
  MapCamera? _camera;
  double? _covered;

  @override
  void dispose() {
    _pace?.cancel();
    super.dispose();
  }

  /// The totals of [sites] in view. New data or a panel opening counts at
  /// once; a move counts at most every [kAreaTotalsPace].
  AreaTotals _count(
    List<SiteMapAggregate> sites,
    MapCamera camera,
    double covered,
  ) {
    final held = _totals;
    final fresh =
        held == null || !identical(sites, _sites) || covered != _covered;
    if (!fresh && camera == _camera) return held;
    if (!fresh && (_pace?.isActive ?? false)) {
      _moved = true;
      return held;
    }
    _sites = sites;
    _camera = camera;
    _covered = covered;
    _moved = false;
    _pace?.cancel();
    _pace = Timer(kAreaTotalsPace, () {
      if (_moved && mounted) setState(() {});
    });
    return _totals = AreaTotals.of(_inView(sites, camera, covered));
  }

  /// The sites whose position is on screen, in any copy of the world. A
  /// site counts by its position, not by its bubble's edge.
  static List<SiteMapAggregate> _inView(
    List<SiteMapAggregate> sites,
    MapCamera camera,
    double covered,
  ) {
    final size = camera.nonRotatedSize;
    final copies = [for (final c in worldCopyCameras(camera)) c.camera];
    return [
      for (final s in sites)
        if (copies.any((copy) {
          final at = copy.latLngToScreenOffset(LatLng(s.latitude, s.longitude));
          return isInView(
            at.dx,
            at.dy,
            width: size.width,
            height: size.height,
            coveredBottom: covered,
          );
        }))
          s,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final camera = MapCamera.of(context);
    final covered = InsightsMapFrame.coveredBottomOf(context);
    final sites = ref.watch(siteMapAggregatesProvider);
    final offMap = ref.watch(offMapDiveIdsProvider).value?.length ?? 0;
    final narrowed = ref.watch(mapShownTimeRangeProvider) != null;
    final size = camera.nonRotatedSize;

    // Under the page's chip and, on a low map, its row of buttons. Held
    // there while the time range is narrowed, when the chip comes and goes.
    final top =
        Spacing.s16 +
        (offMap > 0 || narrowed || size.height < kLowMapHeight ? _topRow : 0);
    final width = math.min(
      _maxWidth,
      size.width - 2 * Spacing.s16 - MapRoundControl.side - Spacing.s8,
    );
    final height = size.height - covered - top - Spacing.s16;
    if (width <= 0 || height <= 0) return const SizedBox.shrink();

    final List<Widget> lines;
    if (sites.hasValue) {
      final totals = _count(sites.requireValue, camera, covered);
      lines = _figures(totals, offMap);
    } else if (sites.hasError) {
      lines = [
        Text(
          l10n.insights_map_legend_loadFailed,
          style: theme.textTheme.bodySmall,
        ),
        TextButton(
          onPressed: () => ref.invalidate(siteMapAggregatesReadProvider),
          child: Text(l10n.diveLog_error_retry),
        ),
      ];
    } else {
      lines = const [LinearProgressIndicator()];
    }

    // The corner buttons are at the right in every language, so their room is
    // kept there, and the box starts where the language does in the rest.
    return Padding(
      padding: EdgeInsets.only(
        left: Spacing.s16,
        top: top,
        right: Spacing.s16 + MapRoundControl.side + Spacing.s8,
      ),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width, maxHeight: height),
          child: Card(
            key: const ValueKey('insights_map_area_totals'),
            margin: EdgeInsets.zero,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Spacing.s12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.insights_map_area_inView,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  ...lines,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _figures(AreaTotals totals, int offMap) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final units = ref.watch(unitFormatterProvider);
    final values = totals.values;
    final deepest = values.deepestMeters;
    final dives = l10n.insights_map_card_dives(values.diveCount);
    final note = offMap > 0
        ? Text(l10n.insights_map_offMap(offMap), style: textTheme.bodySmall)
        : null;
    if (totals.siteIds.isEmpty) {
      return [
        Text(l10n.insights_map_area_none, style: textTheme.bodyMedium),
        ?note,
      ];
    }
    return [
      Text(
        [
          dives,
          l10n.insights_map_cluster_sites(totals.siteIds.length),
        ].join(' \u2022 '),
        style: textTheme.titleSmall,
      ),
      if (values.runtimeSeconds > 0)
        Text(
          l10n.insights_map_card_labelValue(
            l10n.insights_map_size_time,
            formatTimeAtDepth(
              l10n,
              (values.runtimeSeconds / Duration.secondsPerMinute).round(),
              hours: true,
            ),
          ),
          style: textTheme.bodySmall,
        ),
      if (deepest != null)
        Text(
          l10n.insights_map_card_deepest(units.formatDepth(deepest)),
          style: textTheme.bodySmall,
        ),
      ?note,
      TextButton(
        // Lined up with the figures above it.
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: () => openMapDives(
          context,
          ref,
          chart: l10n.insights_map_layer_areaTotals,
          row: l10n.insights_map_area_inView,
          load: (repository, diverId, scope) => repository.getMapSitesDiveIds(
            siteIds: totals.siteIds,
            diverId: diverId,
            filter: scope,
          ),
        ),
        child: Text(l10n.insights_chart_viewDives),
      ),
    ];
  }
}
