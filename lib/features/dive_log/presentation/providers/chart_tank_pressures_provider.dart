import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/estimated_tank_pressure_synthesizer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show Dive, DiveTank, TankPressurePoint;
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_data_retention.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';

/// The tank pressure curves the profile chart surfaces draw.
///
/// A module of its own: [activeSourceTankPressuresProvider] needs
/// `activeSourceProfileProvider`, which already imports `dive_providers`,
/// so neither of these can live there without an import cycle.

/// The per-tank pressure curves the profile chart draws for [diveId]: the
/// active source's computer's own series on a multi-source dive, the plain
/// [tankPressuresProvider] union otherwise.
///
/// Tank-pressure twin of [activeSourceProfileProvider]. Two computers paired
/// to one transmitter both log the same cylinder, and consolidation files
/// both series under one tank because the tanks match on gas mix. The
/// unscoped read interleaves them, and since the two computers sample on
/// offset seconds the single line alternates between them every sample: a
/// fuzzy band wherever they disagree by a fraction of a bar (#543's
/// pressure counterpart). Chart surfaces read this. SAC and the buoyancy
/// twins read [tankPressuresProvider], which takes the primary source for
/// any stretch two sources recorded (#2440); only the exports keep every
/// reading the dive holds.
final activeSourceTankPressuresProvider = FutureProvider.autoDispose
    .family<Map<String, List<TankPressurePoint>>, String>((ref, diveId) async {
      // Read before the first await, so both dependencies are registered.
      // Only the dive's hose ids, so an edit elsewhere on the dive does not
      // read the series again; a String, since selectAsync compares by ==.
      final hosesFuture = ref.watch(
        diveProvider(diveId).selectAsync(_hoseIdsKey),
      );
      final active = ref.watch(activeSourceProfileProvider(diveId));
      final Future<Map<String, List<TankPressurePoint>>> series;
      if (active == null) {
        series = ref.watch(tankPressuresProvider(diveId).future);
      } else {
        final repository = ref.watch(tankPressureRepositoryProvider);
        // Same tick as tankPressuresProvider: tank_pressure_series writes.
        ref.invalidateSelfWhen(
          ref.watch(diveRepositoryProvider).watchAnalysisInputChanges(),
        );
        series = repository.getTankPressuresForComputer(
          diveId,
          active.computerId,
          sourceId: active.sourceId,
        );
      }
      // Both futures have their handlers before either is awaited, so a
      // query that fails while the hose ids load is this provider's error,
      // not an unhandled one. The hose ids are the chart's fallback when
      // the estimates fail (chartTankSeries): a dive that cannot load
      // leaves the series as recorded rather than taking the lines down.
      final hoses = hosesFuture.then(
        (key) => key.isEmpty ? const <String>{} : key.split('\n').toSet(),
        onError: (Object _) => const <String>{},
      );
      return withoutHoseSeries(await series, await hoses);
    });

/// [dive]'s surface supply tank ids, sorted and joined, so two reads of
/// the same set compare equal.
String _hoseIdsKey(Dive? dive) => ([
  for (final tank in dive?.tanks ?? const <DiveTank>[])
    if (!tank.role.isCylinder) tank.id,
]..sort()).join('\n');

/// [series] less any on a surface supply hose (issue #5753): a downloaded
/// cylinder the diver made a hose keeps its recorded series in the
/// database, but a hose has no pressure for a chart to draw.
Map<String, List<TankPressurePoint>> withoutHoseSeries(
  Map<String, List<TankPressurePoint>> series,
  Set<String> hoses,
) {
  if (hoses.isEmpty || !series.keys.any(hoses.contains)) return series;
  return {
    for (final MapEntry(:key, :value) in series.entries)
      if (!hoses.contains(key)) key: value,
  };
}

/// Real per-tank pressures augmented with in-memory linear estimates for tanks
/// that have start/end pressures but no transmitter data. Chart-only; the
/// estimates are never persisted, so SAC analysis and exports (which read the
/// repository directly) still see real measured data only.
final estimatedTankPressuresProvider = FutureProvider.autoDispose
    .family<EstimatedTankPressures, String>((ref, diveId) async {
      retainDiveData(ref);
      // Start the independent fetches concurrently to avoid a request waterfall
      // on the chart load path.
      final realFuture = ref.watch(
        activeSourceTankPressuresProvider(diveId).future,
      );
      final diveFuture = ref.watch(diveProvider(diveId).future);
      final switchesFuture = ref.watch(gasSwitchesProvider(diveId).future);
      // The series the chart draws, and so the one its gas strip reads: its
      // computer's switches and its own time bounds. Another computer's
      // record of a switch must not start this one's estimated drop, nor its
      // recording's length stretch it (#4300). Null is one series of every
      // source, drawn from dive.profile.
      final active = ref.watch(activeSourceProfileProvider(diveId));
      final real = await realFuture;
      final dive = await diveFuture;
      if (dive == null) {
        return EstimatedTankPressures(real, const <String>{});
      }
      // A gauge (bottom-timer) dive models no gas at all, so a synthesized
      // pressure trace would be fabricated rather than measured (issue #731).
      // Real transmitter samples, if the dive has any, still pass through.
      if (dive.isGauge) {
        return EstimatedTankPressures(real, const <String>{});
      }
      final inputs = computerGasInputs(
        dive,
        gasSwitches: await switchesFuture,
        computerId: active?.computerId,
      );
      final drawn = active?.points ?? dive.profile;
      return synthesizeEstimatedTankPressures(
        existing: real,
        tanks: inputs.tanks,
        gasSwitches: inputs.gasSwitches,
        onLoop: dive.isRebreather,
        diveDurationSeconds: drawn.isEmpty ? 0 : drawn.last.timestamp,
        firstSampleSeconds: drawn.isEmpty ? 0 : drawn.first.timestamp,
      );
    });

/// The pressure lines the profile chart draws: [estimated] (the measured
/// series with their estimates) once it has loaded, else the [measured]
/// series alone, so the chart still draws what was recorded while the
/// estimates load or if they fail. Null when neither has loaded.
///
/// With [showEstimates] off the measured series are all there is: the diver
/// can switch estimates off entirely (issue #731), and then no estimated
/// series reaches a chart, so no legend chip, tooltip row or "(est.)" label
/// survives anywhere.
EstimatedTankPressures? chartTankSeries(
  EstimatedTankPressures? estimated,
  Map<String, List<TankPressurePoint>>? measured, {
  bool showEstimates = true,
}) =>
    (showEstimates ? estimated : null) ??
    (measured == null ? null : EstimatedTankPressures(measured, const {}));

/// Whether the chart in [ref]'s scope draws estimated cylinder pressure:
/// its own chart state's switch, which seeds from the diver's default and
/// which a chart preset sets (issue #5504). Read per chart, so one with a
/// state of its own (Home, the planner) follows that state, not the dive
/// log's.
bool watchShowEstimatedTankPressure(WidgetRef ref) =>
    ref.watch(profileLegendProvider.select((s) => s.showEstimatedTankPressure));

/// [chartTankSeries] for [diveId]. Every profile chart and the Cylinders
/// card, which follows the chart's cursor (issue #4291), read their lines
/// through this, so they always draw the same ones.
EstimatedTankPressures? watchChartTankSeries(WidgetRef ref, String diveId) {
  final showEstimates = watchShowEstimatedTankPressure(ref);
  return chartTankSeries(
    // Not read at all while the switch is off, so nothing is synthesized.
    showEstimates
        ? ref.watch(
            estimatedTankPressuresProvider(diveId).select((a) => a.value),
          )
        : null,
    ref.watch(activeSourceTankPressuresProvider(diveId).select((a) => a.value)),
    showEstimates: showEstimates,
  );
}
