import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/map_grid.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

/// The Insights map's Grid layer (issue #6431), worked out from the sites
/// the map already holds: it reads nothing of its own, so a cell can never
/// disagree with the bubbles inside it.

/// What a cell's figure and shade stand for. Session only.
final mapGridShowProvider = StateProvider<MapGridShow>(
  (ref) => MapGridShow.dives,
);

/// The level the map draws cells at, as its map widget last reported it;
/// null before the first. The legend sits outside the map and cannot read
/// its zoom.
final mapGridLevelProvider = StateProvider<int?>((ref) => null);

/// The cells of one level the map shows.
final mapGridCellsProvider = Provider.autoDispose
    .family<AsyncValue<Map<GridCellKey, GridCell>>, int>((ref, level) {
      final sites = ref.watch(siteMapAggregatesProvider);
      if (sites.hasValue) return AsyncData(binSites(sites.requireValue, level));
      return sites.hasError
          ? AsyncError(sites.error!, sites.stackTrace ?? StackTrace.empty)
          : const AsyncLoading();
    });

/// What a level's cells are shaded against.
typedef MapGridScale = ({double low, double high, List<double> breaks});

/// The scale of one level, over the whole time track, so a cell's shade and
/// the legend hold still while the time range moves. Null with no cell, and
/// until the sites are read; until the track's own are, the cells shown are
/// their own scale.
final mapGridScaleProvider = Provider.autoDispose.family<MapGridScale?, int>((
  ref,
  level,
) {
  final show = ref.watch(mapGridShowProvider);
  final shown = ref.watch(mapGridCellsProvider(level)).value;
  final track = ref.watch(mapRulerScopeProvider) == MapReadScope.ruler
      ? ref.watch(siteMapTrackAggregatesProvider).value
      : null;
  final cells = track == null ? shown : binSites(track, level);
  if (cells == null || cells.isEmpty) return null;
  final values = [for (final c in cells.values) gridValue(c, show)];
  return (
    low: values.reduce((a, b) => a < b ? a : b),
    high: values.reduce((a, b) => a > b ? a : b),
    breaks: quantileBreaks(values),
  );
});
