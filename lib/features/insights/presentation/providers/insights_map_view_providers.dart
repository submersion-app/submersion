import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_map_view_repository.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

/// The Insights map's saved views (issue #6431): how the map is set up now,
/// and setting it up as a view says.

/// The setup the map opens with.
MapViewSetup defaultMapViewSetup() => MapViewSetup(
  layers: defaultInsightsMapLayers(),
  options: {
    for (final layer in kInsightsMapLayers)
      if (layer.savedOptions.isNotEmpty)
        layer.id: {for (final o in layer.savedOptions) o.key: o.initialJson},
  },
);

/// [setup] as this build would have saved it: without the layers and
/// options it does not know, and with every option a view leaves out at its
/// start. So a view reads as itself once applied, whichever build wrote it.
MapViewSetup normalizeMapViewSetup(MapViewSetup setup) => MapViewSetup(
  layers: {
    for (final layer in kInsightsMapLayers)
      if (setup.layers.contains(layer.id)) layer.id,
  },
  options: {
    for (final layer in kInsightsMapLayers)
      if (layer.savedOptions.isNotEmpty)
        layer.id: {
          for (final o in layer.savedOptions)
            o.key: o.normalize(setup.options[layer.id]?[o.key]),
        },
  },
  time: setup.time,
);

/// How the map is set up now.
final currentMapViewSetupProvider = Provider<MapViewSetup>(
  (ref) => MapViewSetup(
    layers: ref.watch(enabledInsightsMapLayersProvider),
    options: {
      for (final layer in kInsightsMapLayers)
        if (layer.savedOptions.isNotEmpty)
          layer.id: {for (final o in layer.savedOptions) o.key: o.watch(ref)},
    },
    time: ref.watch(insightsMapTimeRangeProvider),
  ),
);

/// Sets the whole map up as [setup] says: its layers on and every other
/// off, and every option as it has it or at its start, so a view gives the
/// same map whatever came before it. An open card closes. The Insights
/// filter, the basemap and the chart overlays are left alone.
void applyMapViewSetup(WidgetRef ref, MapViewSetup setup) {
  final known = normalizeMapViewSetup(setup);
  ref.read(selectedMapItemProvider.notifier).state = null;
  for (final layer in kInsightsMapLayers) {
    for (final option in layer.savedOptions) {
      option.apply(ref, known.options[layer.id]?[option.key]);
    }
  }
  ref.read(enabledInsightsMapLayersProvider.notifier).state = known.layers;
  ref.read(insightsMapTimeRangeProvider.notifier).state = known.time;
}

final insightsMapViewRepositoryProvider = Provider<InsightsMapViewRepository>(
  (ref) => InsightsMapViewRepository(),
);

/// One diver's views by name. Show [insightsMapViewsProvider], never this.
///
/// A row this build cannot read at all is left out, and never deleted: it
/// may be a newer build's.
final insightsMapViewsReadProvider =
    FutureProvider.family<List<InsightsMapView>, String>((ref, diverId) async {
      final repository = ref.watch(insightsMapViewRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchInsightsMapViewsChanges());
      retainFor(ref, const Duration(minutes: 5));
      return [
        for (final row in await repository.getAll(diverId))
          if (decodeMapViewConfig(row.config) case final config?)
            InsightsMapView(
              id: row.id,
              name: row.name,
              setup: normalizeMapViewSetup(config.setup),
              camera: config.camera,
            ),
      ];
    });

/// The diver whose views are shown and saved to: the validated one, as
/// every write is made for. Null while that is being looked up for another
/// diver than the last, and when the lookup failed: it then still holds the
/// last diver's id.
final mapViewDiverProvider = Provider<String?>((ref) {
  final lookup = ref.watch(validatedCurrentDiverIdProvider);
  if (lookup.hasError) return null;
  final id = lookup.value;
  final same = id == ref.watch(currentDiverIdProvider);
  return lookup.isLoading && !same ? null : id;
});

/// The active diver's saved views, by name; none while they load and when
/// they cannot be read.
final insightsMapViewsProvider = Provider<List<InsightsMapView>>((ref) {
  final diverId = ref.watch(mapViewDiverProvider);
  if (diverId == null) return const [];
  return ref.watch(insightsMapViewsReadProvider(diverId)).value ?? const [];
});

/// The view the diver last picked or saved. It only settles which of
/// several views with one setup the map is on: two that differ in where
/// they look, or one that is the opening setup somewhere else.
final lastMapViewIdProvider = StateProvider<String?>((ref) {
  ref.watch(currentDiverIdProvider);
  return null;
});

/// Which view the map is on.
sealed class ActiveMapView {
  const ActiveMapView();
}

/// The setup the map opens with.
final class ActiveMapViewDefault extends ActiveMapView {
  const ActiveMapViewDefault();
}

final class ActiveMapViewSaved extends ActiveMapView {
  const ActiveMapViewSaved(this.view);
  final InsightsMapView view;
}

/// A setup no view has.
final class ActiveMapViewCustom extends ActiveMapView {
  const ActiveMapViewCustom();
}

/// The view the map is on, worked out from its setup: a layer switched or
/// an option changed leaves the view, and changing it back returns to it.
final activeMapViewProvider = Provider<ActiveMapView>((ref) {
  final setup = ref.watch(currentMapViewSetupProvider);
  final last = ref.watch(lastMapViewIdProvider);
  final same = [
    for (final v in ref.watch(insightsMapViewsProvider))
      if (v.setup == setup) v,
  ];
  final picked = same.where((v) => v.id == last).firstOrNull;
  if (picked != null) return ActiveMapViewSaved(picked);
  if (setup == defaultMapViewSetup()) return const ActiveMapViewDefault();
  return same.isEmpty
      ? const ActiveMapViewCustom()
      : ActiveMapViewSaved(same.first);
});
