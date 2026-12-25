import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/chart_preset_repository.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

final chartPresetRepositoryProvider = Provider<ChartPresetRepository>(
  (ref) => ChartPresetRepository(),
);

/// The active diver's named chart presets in list order, which is the order
/// their rules are tried in (issue #5504). Default is not among them: see
/// [defaultChartPresetValuesProvider].
///
/// Kept alive, and read once at launch, so a dive page does not wait for
/// the list before it can tell which preset its dive calls for.
final chartPresetsProvider = FutureProvider<List<ChartPreset>>((ref) async {
  final repository = ref.watch(chartPresetRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchChartPresetsChanges());
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return const [];
  return repository.getAll(diverId, builtIn: builtInChartPresetValues);
});

/// The Default preset: the diver's default-visibility switches and default
/// right axis metric, read from their settings. It notifies only when one
/// of those changes.
final defaultChartPresetValuesProvider = Provider<ChartPresetValues>(
  (ref) => ref.watch(settingsProvider.select(chartPresetValuesOfSettings)),
);

/// What a chart does with presets where it is drawn.
enum ChartPresetSurface {
  /// Picks the preset its dive calls for, and offers the preset menu with
  /// "Save current view" and "Manage presets".
  full,

  /// Picks the preset its dive calls for and lists the presets, but writes
  /// nothing: the profile pop-out window.
  listOnly,

  /// Keeps its own fixed set of lines and never loads a preset: the Home
  /// "Latest profile" panel and the planner's logged dive chart.
  none,
}

/// Overridden by the scopes that draw a chart differently; a chart anywhere
/// else is a [ChartPresetSurface.full] one.
final chartPresetSurfaceProvider = Provider<ChartPresetSurface>(
  (ref) => ChartPresetSurface.full,
);

/// Whether the chart in [ref]'s scope offers the max depth and pressure
/// threshold markers: it is handed them, and its chart options list their
/// rows, whenever the dive has them. Whether they are drawn is the chart
/// state's own switches, which a preset sets, so a marker switched off on
/// the chart is still there to switch back on. A chart that keeps its own
/// fixed lines ([ChartPresetSurface.none]) offers neither.
bool watchChartOffersMarkers(WidgetRef ref) =>
    ref.watch(chartPresetSurfaceProvider) != ChartPresetSurface.none;
