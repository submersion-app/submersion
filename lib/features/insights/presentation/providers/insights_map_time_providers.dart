import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';

/// The Insights map's own filter (issue #6431): the Insights filter
/// narrowed by the map's time slider. Every map read takes it in place of
/// the Insights filter, so each layer follows the slider exactly as it
/// follows a date range, and nothing on the map moves the other Insights
/// pages. `map_filter_guard_test.dart` holds every map file to it.

/// Which dives a map read is about.
enum MapReadScope {
  /// What the map shows: the Insights filter and the time range.
  shown,

  /// The Insights filter without the time range: what sizes and color
  /// classes are measured against, and what the pickers list, so neither
  /// moves while the slider does.
  ruler,
}

/// The stretch of time the diver asked for; null is all time. Session only.
/// A new Insights filter or another diver has a track of its own, so either
/// starts again from all time.
final insightsMapTimeRangeProvider = StateProvider<MapTimeRange?>((ref) {
  ref.watch(insightsFilterProvider);
  ref.watch(currentDiverIdProvider);
  return null;
});

/// The stretch of time the map shows; null is all time.
final mapShownTimeRangeProvider = Provider<MapTimeRange?>(
  (ref) => ref.watch(insightsMapTimeRangeProvider),
);

/// The one filter the map reads.
final insightsMapFilterProvider = Provider<DiveFilterState>(
  (ref) => narrowFilter(
    ref.watch(insightsFilterProvider),
    ref.watch(mapShownTimeRangeProvider),
  ),
);

/// The filter a read in each scope takes.
final mapScopeFilterProvider = Provider.family<DiveFilterState, MapReadScope>(
  (ref, scope) => switch (scope) {
    MapReadScope.shown => ref.watch(insightsMapFilterProvider),
    MapReadScope.ruler => ref.watch(insightsFilterProvider),
  },
);

/// The scope the ruler is read in: with no range the two scopes are the
/// same dives, so the shown read serves and nothing is read twice.
final mapRulerScopeProvider = Provider<MapReadScope>(
  (ref) => ref.watch(mapShownTimeRangeProvider) == null
      ? MapReadScope.shown
      : MapReadScope.ruler,
);
