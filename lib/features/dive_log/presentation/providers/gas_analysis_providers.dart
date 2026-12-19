import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/dive_log/data/services/gas_analysis_service.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/domain/services/computer_consumption_inputs.dart';
import 'package:submersion/features/dive_log/domain/services/deco_stop_windows.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_data_retention.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Provider for the GasAnalysisService singleton.
///
/// Watches the gas model so flipping the preference rebuilds the service and
/// invalidates every SAC provider downstream of it (issue #828).
final gasAnalysisServiceProvider = Provider<GasAnalysisService>((ref) {
  return GasAnalysisService(gasModel: ref.watch(gasModelProvider));
});

/// What a segment breakdown reads, for the data source in view.
typedef _SegmentInputs = ({
  int? runtimeSeconds,
  SourceProfile? source,
  List<DiveProfilePoint> profile,
  List<DiveTank> tanks,
  List<GasSwitchWithTank> gasSwitches,
  Map<String, List<TankPressurePoint>> tankPressures,
  DiveEnvironment environment,
  bool onLoop,
});

/// The source whose samples [key] names, or null when the dive has no
/// per-source series. Resolved as [sourceProfileAnalysisProvider] does, so a
/// breakdown never covers a different series from the time chart beside it.
Future<({SourceProfile? viewed, Iterable<SourceProfile> profiles})>
_viewedSource(Ref ref, DiveSourceKey key) async {
  final sources = await ref.watch(diveDataSourcesProvider(key.diveId).future);
  if (sources.length < 2) {
    return (viewed: null, profiles: const <SourceProfile>[]);
  }
  final profiles = await ref.watch(sourceProfilesProvider(key.diveId).future);
  if (!usesPerSourceRendering(sources, profiles.values)) {
    return (viewed: null, profiles: const <SourceProfile>[]);
  }
  final source =
      sources.where((s) => s.id == key.sourceId).firstOrNull ??
      primaryDataSource(sources);
  return (viewed: profiles[source.id], profiles: profiles.values);
}

/// Scopes a breakdown to the source in view, by the rule
/// [computeAnalysisForProfile] applies: `dive.profile` interleaves every
/// computer's samples, and a computer's tanks, switches and pressure series
/// are its own. Cylinders only other computers logged still count (see
/// [computerConsumptionInputs]), so the breakdown adds up to the dive's gas
/// used whichever computer is in view (issue #5810).
Future<_SegmentInputs?> _segmentInputs(Ref ref, DiveSourceKey key) async {
  final dive = await ref.watch(diveProvider(key.diveId).future);
  if (dive == null) return null;

  final gasSwitches = await ref.watch(gasSwitchesProvider(key.diveId).future);
  // Watched for a scoped source too: it is what reloads this when a pressure
  // series changes.
  final tankPressures = await ref.watch(
    tankPressuresProvider(key.diveId).future,
  );
  final (viewed: source, :profiles) = await _viewedSource(ref, key);
  final computerId = source?.computerId;
  if (computerId == null) {
    return (
      // The dive's own runtime caps the merged timeline, as its SAC does.
      runtimeSeconds: source == null ? dive.measuredRuntime?.inSeconds : null,
      source: source,
      profile: source?.points ?? dive.profile,
      tanks: dive.tanks,
      gasSwitches: gasSwitches,
      tankPressures: tankPressures,
      environment: dive.environment,
      onLoop: dive.isRebreather,
    );
  }

  final ownPressures = await ref
      .watch(tankPressureRepositoryProvider)
      .getTankPressuresForComputer(
        key.diveId,
        computerId,
        sourceId: source!.sourceId,
      );
  // Every cylinder of the dive, the ones only another computer logged
  // included, so the breakdown adds up to the dive's gas (issue #5810).
  final scoped = computerConsumptionInputs(
    tanks: dive.tanks,
    computerId: computerId,
    gasSwitches: gasSwitches,
    ownPressures: ownPressures,
    divePressures: tankPressures,
    sourceProfiles: profiles,
  );
  return (
    runtimeSeconds: null,
    source: source,
    profile: source.points,
    tanks: scoped.tanks,
    gasSwitches: scoped.gasSwitches,
    tankPressures: scoped.tankPressures,
    environment: dive.environment,
    onLoop: dive.isRebreather,
  );
}

/// Provider for gas-switch based SAC segments
///
/// Returns null if no gas switches are recorded for the dive.
final gasSwitchSegmentsProvider = FutureProvider.autoDispose
    .family<List<SacSegment>?, DiveSourceKey>((ref, key) async {
      retainDiveData(ref);
      final inputs = await _segmentInputs(ref, key);
      if (inputs == null ||
          inputs.profile.isEmpty ||
          inputs.gasSwitches.isEmpty) {
        return null;
      }

      final service = ref.watch(gasAnalysisServiceProvider);
      return service.calculateGasSwitchSegments(
        runtimeSeconds: inputs.runtimeSeconds,
        profile: inputs.profile,
        tanks: inputs.tanks,
        gasSwitches: inputs.gasSwitches,
        tankPressures: inputs.tankPressures.isEmpty
            ? null
            : inputs.tankPressures,
        environment: inputs.environment,
        onLoop: inputs.onLoop,
      );
    });

/// The Gas consumption by segment card's 5-minute columns: each takes its
/// share of the cylinders' logged drops over its underwater minutes, so the
/// columns add up to the Cylinders card (issue #5308). Null when no cylinder
/// has pressures to split.
final timeSegmentsProvider = FutureProvider.autoDispose
    .family<List<SacSegment>?, DiveSourceKey>((ref, key) async {
      retainDiveData(ref);
      final inputs = await _segmentInputs(ref, key);
      if (inputs == null || inputs.profile.isEmpty) return null;
      final service = ref.watch(gasAnalysisServiceProvider);
      return service.calculateTimeSegments(
        runtimeSeconds: inputs.runtimeSeconds,
        profile: inputs.profile,
        tanks: inputs.tanks,
        gasSwitches: inputs.gasSwitches.isEmpty ? null : inputs.gasSwitches,
        tankPressures: inputs.tankPressures.isEmpty
            ? null
            : inputs.tankPressures,
        environment: inputs.environment,
        onLoop: inputs.onLoop,
      );
    });

/// Provider for depth-phase based SAC segments
///
/// Automatically detects dive phases: descent, bottom, ascent, safety stop.
/// The profile analysis says which holds were deco stops, so this breakdown
/// and the chart's events agree on them.
final phaseSegmentsProvider = FutureProvider.autoDispose
    .family<List<SacSegment>?, DiveSourceKey>((ref, key) async {
      retainDiveData(ref);
      final inputs = await _segmentInputs(ref, key);
      if (inputs == null || inputs.profile.isEmpty) return null;

      final analysis = await ref.watch(
        sourceProfileAnalysisProvider(key).future,
      );
      final service = ref.watch(gasAnalysisServiceProvider);
      final source = inputs.source;
      return service.calculatePhaseSegments(
        runtimeSeconds: inputs.runtimeSeconds,
        profile: inputs.profile,
        tanks: inputs.tanks,
        tankPressures: inputs.tankPressures.isEmpty
            ? null
            : inputs.tankPressures,
        gasSwitches: inputs.gasSwitches.isEmpty ? null : inputs.gasSwitches,
        environment: inputs.environment,
        onLoop: inputs.onLoop,
        decoStops: analysis?.decoStopWindows ?? const [],
        safetyStops: safetyStopWindows(
          analysis?.events ?? const [],
          profile: inputs.profile,
          analyzedSource: source == null
              ? null
              : (computerId: source.computerId),
        ),
        ndlCurve: analysis?.ndlCurve ?? const [],
      );
    });

/// Provider for per-cylinder SAC calculations
///
/// Returns SAC metrics for each tank used in the dive.
final cylinderSacProvider = FutureProvider.autoDispose
    .family<List<CylinderSac>, String>((ref, diveId) async {
      retainDiveData(ref);
      final dive = await ref.watch(diveProvider(diveId).future);
      if (dive == null) return [];

      final gasSwitches = await ref.watch(gasSwitchesProvider(diveId).future);
      final tankPressures = await ref.watch(
        tankPressuresProvider(diveId).future,
      );

      final service = ref.watch(gasAnalysisServiceProvider);
      return service.calculateCylinderSac(
        dive: dive,
        profile: dive.profile,
        gasSwitches: gasSwitches.isEmpty ? null : gasSwitches,
        tankPressures: tankPressures.isEmpty ? null : tankPressures,
      );
    });

/// Expanded state for the Gas Analysis section in dive details
final gasAnalysisSectionExpandedProvider = StateProvider<bool>((ref) => false);
