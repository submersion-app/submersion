import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';

/// The data of the Insights map's Current and Wind layers (issue #6412),
/// wired as the ring layers' data is (`insights_map_ring_providers.dart`).

typedef _ReadArrows =
    Future<MapArrows> Function(
      InsightsRepository repository,
      String? diverId,
      DiveFilterState filter,
    );

FutureProvider<MapArrows> _arrows(_ReadArrows read) =>
    FutureProvider((ref) async {
      final repository = ref.watch(insightsRepositoryProvider);
      final diverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsMapFilterProvider);
      ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
      retainFor(ref, const Duration(minutes: 5));
      await awaitInsightsFilterCaches(ref);
      return read(repository, diverId, filter);
    });

Provider<AsyncValue<MapArrows>> _shown(FutureProvider<MapArrows> arrows) =>
    Provider(
      (ref) => mapShownFor(
        ref.watch(arrows),
        (data) => data.diverId,
        ref.watch(currentDiverIdProvider),
      ),
    );

Provider<Set<String>> _drawn(Provider<AsyncValue<MapArrows>> shown) =>
    Provider((ref) {
      final data = ref.watch(shown).value;
      return {
        if (data != null)
          for (final MapEntry(:key, :value) in data.bySite.entries)
            if (value.drawsMark) key,
      };
    });

/// The current at each site. Show [mapCurrentsShownProvider], never this.
final FutureProvider<MapArrows> mapCurrentsProvider = _arrows(
  (repository, diverId, filter) =>
      repository.getMapCurrents(diverId: diverId, filter: filter),
);

/// [mapCurrentsProvider] for the active diver only ([mapShownFor]).
final Provider<AsyncValue<MapArrows>> mapCurrentsShownProvider = _shown(
  mapCurrentsProvider,
);

/// The sites the Current layer draws a mark at.
final Provider<Set<String>> mapCurrentsDrawnProvider = _drawn(
  mapCurrentsShownProvider,
);

/// The wind at each site. Show [mapWindsShownProvider], never this.
final FutureProvider<MapArrows> mapWindsProvider = _arrows(
  (repository, diverId, filter) =>
      repository.getMapWinds(diverId: diverId, filter: filter),
);

/// [mapWindsProvider] for the active diver only ([mapShownFor]).
final Provider<AsyncValue<MapArrows>> mapWindsShownProvider = _shown(
  mapWindsProvider,
);

/// The sites the Wind layer draws a mark at.
final Provider<Set<String>> mapWindsDrawnProvider = _drawn(
  mapWindsShownProvider,
);
