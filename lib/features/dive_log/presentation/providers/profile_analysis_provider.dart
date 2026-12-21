import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/max_operating_depth.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/services/computer_consumption_inputs.dart';
import 'package:submersion/features/dive_log/domain/services/dive_gas_drawdowns.dart';
import 'package:submersion/core/deco/entities/gradient_factor_source.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/deco/scr_calculator.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_data_retention.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/deco_type.dart';
import 'package:submersion/features/dive_log/data/services/gas_usage_segments_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_gas_schedule.dart';
import 'package:submersion/features/dive_log/domain/services/computer_cns_extractor.dart';
import 'package:submersion/features/dive_log/domain/services/deco_stop_windows.dart';
import 'package:submersion/features/dive_log/domain/services/gas_time_remaining.dart';
import 'package:submersion/features/dive_log/domain/services/profile_event_mapper.dart';
import 'package:submersion/features/dive_log/domain/services/recorded_reading_gaps.dart';
import 'package:submersion/features/dive_log/presentation/providers/analysis_settings_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/otu_window_totals.dart';

/// Reports which data source was actually used for each metric in the current profile.
/// Updated as a side-effect of profileAnalysisProvider.
final metricSourceInfoProvider = StateProvider<MetricSourceInfo?>(
  (ref) => null,
);

/// Provider that loads dive computer events from the database and maps them
/// to domain [ProfileEvent] instances.
final diveComputerEventsProvider =
    FutureProvider.family<List<ProfileEvent>, String>((ref, diveId) async {
      final repository = ref.watch(diveComputerRepositoryProvider);
      // The analysis-input tick, not the broad detail tick: every
      // profileAnalysisProvider watches this provider, so its invalidation
      // re-runs the whole Buhlmann chain. The detail tick fired for media
      // and 15 other tables this query never reads -- and, being built
      // before dive_profile_events existed, never fired for the one table
      // it DOES read.
      ref.invalidateSelfWhen(
        ref.watch(diveRepositoryProvider).watchAnalysisInputChanges(),
      );
      final dbEvents = await repository.getEventsForDive(diveId);
      // The manufacturer tells the marker label whether an event's value is
      // a Suunto native code (#1523).
      return withComputerManufacturers(
        dbEvents.map(mapDiveProfileEventToProfileEvent).toList(),
        (id) async => (await repository.getComputerById(id))?.manufacturer,
      );
    });

/// Combines pressure data from one or more tanks into a single pressure series.
///
/// Aligns each tank's pressure readings to [timestamps] (interpolating between
/// samples) to track total gas consumption across all tanks.
///
/// Tank volume is used only to weight multiple tanks against each other. When
/// no tank has a configured volume -- common for dives imported from a dive
/// computer such as a Shearwater, which logs tank pressure but not cylinder
/// size -- the tanks are weighted equally so a SAC curve (bar/min) can still be
/// produced; for a single tank this yields its raw pressure series.
///
/// Returns a list of combined pressures aligned with [timestamps], or null if
/// no tank pressure data is available.
@visibleForTesting
List<double>? combineMultiTankPressures({
  required List<int> timestamps,
  required Map<String, List<TankPressurePoint>> tankPressures,
  required List<DiveTank> tanks,
}) {
  if (tankPressures.isEmpty || tanks.isEmpty) return null;

  // A breathed Avelo Hydrotank's pressure rises with the water pumped in
  // (issue #4657), and leaving it out would let a pony's curve stand in for
  // the whole dive, near zero while the diver is on the Hydrotank. No curve,
  // as there is no whole-dive SAC.
  if (breathesUnmeasuredTank(tanks)) return null;

  // A suit inflation bottle's pressure is not breathing (issue #4243): its
  // series never joins the curve, even as an orphan of unknown volume.
  final notBreathed = {
    for (final tank in tanks)
      if (!tank.role.isBreathingGas) tank.id,
  };
  if (notBreathed.isNotEmpty) {
    tankPressures = {
      for (final entry in tankPressures.entries)
        if (!notBreathed.contains(entry.key)) entry.key: entry.value,
    };
    tanks = breathingTanks(tanks);
    if (tankPressures.isEmpty || tanks.isEmpty) return null;
  }

  // Build a map of tank volumes for weighting (needed to normalize consumption)
  final tankVolumes = <String, double>{};
  for (final tank in tanks) {
    if (tank.volume != null && tank.volume! > 0) {
      tankVolumes[tank.id] = tank.volume!;
    }
  }

  // Volume is only needed to weight multiple tanks against each other. When no
  // tank has a configured volume -- common for dives imported from a dive
  // computer such as a Shearwater, which logs tank pressure but not cylinder
  // size -- fall back to equal weighting so the SAC curve (bar/min) can still
  // be produced. For a single tank this yields its raw pressure series.
  if (tankVolumes.isEmpty) {
    for (final tank in tanks) {
      tankVolumes[tank.id] = 1.0;
    }
  }

  // For each timestamp, calculate total gas consumption (in liters at surface)
  // from all tanks with pressure data
  final combinedPressures = <double>[];

  // Per-tank cursor; timestamps and each tank's points are ascending, so the
  // cursor only advances across the whole pass (O(N + sum(points)) total,
  // replacing the previous per-timestamp restart-from-zero O(N^2) scan).
  final cursors = <String, int>{
    for (final entry in tankPressures.entries) entry.key: 0,
  };

  for (int i = 0; i < timestamps.length; i++) {
    final targetTime = timestamps[i];
    double totalGasLiters = 0;
    double totalVolume = 0;

    for (final entry in tankPressures.entries) {
      final tankId = entry.key;
      final pressurePoints = entry.value;
      if (pressurePoints.isEmpty) continue;

      // The pressure series is already scoped to this dive. A tank id that no
      // longer matches a current tank -- e.g. a re-import or reparse re-keyed
      // the dive's tanks with fresh UUIDs (issue #276) -- must not discard the
      // data; fall back to a unit volume so the orphaned series still
      // contributes (a lone re-keyed tank then yields its raw pressure series)
      // instead of the SAC curve silently disappearing ("un-keyed").
      final tankVolume = tankVolumes[tankId] ?? 1.0;

      // Advance this tank's cursor to the first point at or after targetTime.
      // Timestamps are ascending, so the cursor never rewinds.
      var j = cursors[tankId]!;
      while (j < pressurePoints.length &&
          pressurePoints[j].timestamp < targetTime) {
        j++;
      }
      cursors[tankId] = j;

      final double pressure;
      if (j < pressurePoints.length &&
          pressurePoints[j].timestamp == targetTime) {
        pressure = pressurePoints[j].pressure;
      } else if (j > 0 && j < pressurePoints.length) {
        // Interpolate between j-1 and j.
        final p1 = pressurePoints[j - 1];
        final p2 = pressurePoints[j];
        final ratio =
            (targetTime - p1.timestamp) / (p2.timestamp - p1.timestamp);
        pressure = p1.pressure + (p2.pressure - p1.pressure) * ratio;
      } else if (j < pressurePoints.length) {
        // targetTime is before the first point (j == 0).
        pressure = pressurePoints[j].pressure;
      } else {
        // targetTime is after all points.
        pressure = pressurePoints.last.pressure;
      }

      // Convert pressure to gas in liters: gas_liters = pressure_bar * tank_volume_liters
      totalGasLiters += pressure * tankVolume;
      totalVolume += tankVolume;
    }

    // Convert back to equivalent pressure (normalized by total tank volume)
    // This gives us a single "combined" pressure that represents total gas
    if (totalVolume > 0) {
      combinedPressures.add(totalGasLiters / totalVolume);
    } else {
      combinedPressures.add(0);
    }
  }

  return combinedPressures.isNotEmpty ? combinedPressures : null;
}

/// Placeholder class for logger
class _ProfileAnalysisProvider {}

final _log = LoggerService.forClass(_ProfileAnalysisProvider);

/// Builds a time-ordered gas schedule for decompression analysis.
///
/// The schedule starts at [buildProfileGasSegments]'s `startTimestamp`
/// (0 by default) using the primary tank gas when available, otherwise air.
/// Gas switches then replace the active gas from their timestamp onward.
/// Never a suit inflation bottle, which is not breathed (issue #4243).
DiveTank? _selectOcPrimaryTank(List<DiveTank> tanks) {
  final breathing = breathingTanks(tanks);
  if (breathing.isEmpty) return null;
  // A surface supply hose is the main supply wherever it is listed (issue
  // #5753), as startingTankOf reads it.
  return surfaceSupplyTankOf(breathing) ??
      breathing.firstWhere(
        (t) => backmountRoles.contains(t.role),
        orElse: () => breathing.first,
      );
}

/// [tanks] scopes which tank's mix seeds the first segment; defaults to
/// [dive.tanks] (every tank) when omitted, which is correct for a
/// single-source dive. A per-computer analysis on a multi-source dive must
/// pass that computer's own tanks -- otherwise the seed segment can pick up
/// the WRONG computer's back-gas tank.
///
/// [startTimestamp] seeds the first segment's timestamp; defaults to 0 (the
/// profile-starts-at-zero assumption that holds for a single-source dive
/// and for the primary bucket of a merged one). A secondary computer's own
/// bucket on a multi-source dive can start before the merged timeline's
/// zero point (e.g. it was switched on earlier), so its own first sample
/// timestamp can be negative -- seeding at a hardcoded 0 then places this
/// schedule's first segment AFTER that profile's first sample, which
/// BuhlmannAlgorithm rejects outright.
List<ProfileGasSegment> buildProfileGasSegments(
  Dive dive,
  List<GasSwitchWithTank> gasSwitches, {
  List<DiveTank>? tanks,
  int startTimestamp = 0,
}) {
  final primaryMix =
      _selectOcPrimaryTank(tanks ?? dive.tanks)?.gasMix ?? const GasMix();
  // A switch to a suit inflation bottle counts against the breathing
  // cylinder on its mix, never as a gas breathed (issue #4243).
  gasSwitches = breathingGasSwitches(gasSwitches, tanks ?? dive.tanks);

  final segments = <ProfileGasSegment>[
    ProfileGasSegment(
      startTimestamp: startTimestamp,
      fN2: primaryMix.isAir
          ? airN2Fraction
          : (100.0 - primaryMix.o2 - primaryMix.he) / 100.0,
      fHe: primaryMix.he / 100.0,
    ),
  ];

  // Drop switches timestamped before this schedule's own start: appending
  // one after the seed segment above would leave the list non-monotonic,
  // the same failure mode the seed-timestamp fix above addresses.
  final sortedSwitches =
      gasSwitches.where((s) => s.timestamp >= startTimestamp).toList()
        ..sort((a, b) {
          final timestampCompare = a.timestamp.compareTo(b.timestamp);
          if (timestampCompare != 0) {
            return timestampCompare;
          }

          return a.id.compareTo(b.id);
        });

  for (final gasSwitch in sortedSwitches) {
    final nextSegment = ProfileGasSegment(
      startTimestamp: gasSwitch.timestamp,
      fN2: gasSwitch.isAir ? airN2Fraction : gasSwitch.n2Fraction,
      fHe: gasSwitch.heFraction,
    );

    if (segments.last.startTimestamp == nextSegment.startTimestamp) {
      _log.warning(
        'Multiple gas switches share timestamp ${nextSegment.startTimestamp}; '
        'using switch ${gasSwitch.id} after id-based tie-breaker',
      );
      segments[segments.length - 1] = nextSegment;
      continue;
    }

    segments.add(nextSegment);
  }

  return segments;
}

/// Diluent mix for a CCR dive: the TankRole.diluent tank's mix, else the
/// dive-level diluentGas, else the first tank that is not the O2 supply or a
/// bailout, else air. The FIRST tank must not be assumed to be the diluent --
/// on imported CCR dives it is often the O2-richer loop/bailout mix
/// (issue #455: dive 003's first tank is EAN40, the diluent is air).
///
/// [tanks] scopes the search to the analysed computer's cylinders on a
/// multi-source dive; defaults to every tank.
GasMix resolveCcrDiluentMix(Dive dive, {List<DiveTank>? tanks}) =>
    _recordedCcrDiluentMix(dive, tanks: tanks) ?? const GasMix();

/// [resolveCcrDiluentMix] without its air default: null when the log holds no
/// gas the loop could run on.
GasMix? _recordedCcrDiluentMix(Dive dive, {List<DiveTank>? tanks}) {
  // A suit inflation bottle is never the loop's gas (issue #4243).
  final candidates = breathingTanks(tanks ?? dive.tanks);
  for (final tank in candidates) {
    if (tank.role == TankRole.diluent) return tank.gasMix;
  }
  final diluentGas = dive.diluentGas;
  if (diluentGas != null) return diluentGas;
  // Roles read as the CCR switch classifier reads them: an untagged cylinder
  // that is not pure O2 is the diluent, ahead of any cylinder tagged for open
  // circuit, and an untagged pure-O2 cylinder is the O2 supply, never it.
  for (final tank in candidates) {
    if (ccrCylinderRole(tank) == TankRole.diluent) return tank.gasMix;
  }
  for (final tank in candidates) {
    final role = ccrCylinderRole(tank);
    if (role == TankRole.oxygenSupply || role == TankRole.bailout) continue;
    return tank.gasMix;
  }
  return null;
}

/// The gas a rebreather dive's loop runs on, for the gas timeline (issue
/// #4020): the deco model's diluent, read from the cylinders [computerId]
/// breathed as that model reads them. Null when the dive is not on a loop, or
/// its log records no such gas: the timeline then names a cylinder rather than
/// show an air nothing in the log mentions.
GasMix? rebreatherLoopGas(Dive dive, [String? computerId]) => dive.isRebreather
    ? _recordedCcrDiluentMix(
        dive,
        tanks: computerId == null
            ? null
            : dive.tanks.where((t) => t.isUsedBy(computerId)).toList(),
      )
    : null;

/// The cylinders [computerId] breathed on [dive] and the switches it made onto
/// them, the inputs its gas timeline and active cylinder are read from. Another
/// computer's switch never counts, so its recording of the same change at a
/// different moment cannot move this one's gas (#4300). Null [computerId] is
/// every source drawn as one series, so every cylinder and switch counts.
({List<DiveTank> tanks, List<GasSwitchWithTank> gasSwitches}) computerGasInputs(
  Dive dive, {
  required List<GasSwitchWithTank>? gasSwitches,
  String? computerId,
}) {
  final all = gasSwitches ?? const <GasSwitchWithTank>[];
  if (computerId == null) return (tanks: dive.tanks, gasSwitches: all);
  final tanks = dive.tanks.where((t) => t.isUsedBy(computerId)).toList();
  final tankIds = {for (final t in tanks) t.id};
  return (
    tanks: tanks,
    gasSwitches: [
      for (final s in all)
        if (tankIds.contains(s.gasSwitch.tankId) &&
            s.gasSwitch.appliesTo(computerId))
          s,
    ],
  );
}

/// The gas timeline of the series drawn for [computerId], from that computer's
/// own cylinders and switches ([computerGasInputs]) by the rule the deco model
/// reads them. Null [computerId] draws every source as one series, so every one
/// of them counts.
List<GasUsageSegment> activeGasUsageSegments(
  Dive dive, {
  required List<GasSwitchWithTank>? gasSwitches,
  required List<DiveProfilePoint> profile,
  String? computerId,
}) {
  final inputs = computerGasInputs(
    dive,
    gasSwitches: gasSwitches,
    computerId: computerId,
  );
  return buildGasUsageSegments(
    tanks: inputs.tanks,
    gasSwitches: inputs.gasSwitches,
    diveDurationSeconds: profile.last.timestamp,
    firstSampleSeconds: profile.first.timestamp,
    loopGas: rebreatherLoopGas(dive, computerId),
    onLoop: dive.isRebreather,
  );
}

/// The gas schedule a rebreather dive's tissues load from, or null when the
/// loop cannot be modelled. The analysis then withholds tissue loading rather
/// than load the first cylinder as open circuit, which on an imported CCR dive
/// is the O2 supply or a bailout as often as not (issue #2593).
///
/// [profile] is the series being analysed (one computer's on a multi-source
/// dive) and [rebreatherPpO2] its resolved loop ppO2.
///
/// CCR: the loop ppO2 ([rebreatherPpO2]: measured, else recorded setpoint
/// samples, else the dive-level setpoint) over the diluent.
///
/// SCR: a semi-closed loop holds no setpoint, so only a MEASURED loop ppO2
/// (cells or computer-supplied) describes it. Its loop is supply gas with O2
/// taken out, so the inspired inert pressure is ambient less that ppO2, split
/// by the supply's He:N2 ratio: the CCR model with the supply as diluent.
///
/// [gasSwitches] are this computer's recorded switches and [tanks] the
/// cylinders it breathed (default every tank); on CCR they switch the diluent
/// or bail out (issue #577). SCR ignores them.
///
/// Null for open-circuit and gauge dives, which are not loop dives.
List<ProfileGasSegment>? buildRebreatherProfileGasSegments(
  Dive dive, {
  required List<DiveProfilePoint> profile,
  required RebreatherPpO2? rebreatherPpO2,
  List<GasSwitchWithTank> gasSwitches = const [],
  List<DiveTank>? tanks,
}) {
  final timestamps = [for (final p in profile) p.timestamp];
  switch (dive.diveMode) {
    case DiveMode.ccr:
      return buildCcrProfileGasSegments(
        timestamps: timestamps,
        loopPpO2Curve: rebreatherPpO2?.curve,
        diluentMix: resolveCcrDiluentMix(dive, tanks: tanks),
        fallbackSetpoint: dive.setpointHigh ?? dive.setpointLow,
        // A switch before the first sample is one the builder drops; the
        // classifier must not run its loop/OC state through it either.
        gasChanges: classifyCcrGasChanges([
          for (final s in gasSwitches)
            if (timestamps.isEmpty || s.gasSwitch.timestamp >= timestamps.first)
              s,
        ], tanks ?? dive.tanks),
      );
    case DiveMode.scr:
      final measured = profile.any(
        (p) => p.ppO2 != null || _cellAverage(p) != null,
      );
      if (!measured) return null;
      // The measured ppO2 is what was breathed, not a value the loop holds:
      // the simulated ascent must not carry it to the surface.
      final segments = buildCcrProfileGasSegments(
        timestamps: timestamps,
        loopPpO2Curve: rebreatherPpO2?.curve,
        diluentMix: resolveCcrDiluentMix(dive),
      );
      if (segments == null) return null;
      return [
        for (final segment in segments)
          ProfileGasSegment(
            startTimestamp: segment.startTimestamp,
            fN2: segment.fN2,
            fHe: segment.fHe,
            setpoint: segment.setpoint,
            loopHoldsSetpoint: false,
          ),
      ];
    case DiveMode.oc || DiveMode.gauge:
      return null;
  }
}

/// Maps the dive's recorded cylinders to the gas set the ideal ascent may use.
///
/// [maxPpO2] is the diver's ppO2MaxDeco ceiling; each gas's MOD is derived from
/// it via [gasSwitchDepthMeters], in the dive's [environment] (issue #3958) and
/// with the tolerance that keeps oxygen on a 6 m stop in seawater. No gases are
/// invented -- only cylinders recorded on the dive. [gasSet] filters per the
/// diver setting; the back gas, or a surface supply hose, is always retained
/// as the ascent floor.
///
/// [forCcrBailout] is the gas set a CCR dive ascends on after a bailout: the
/// diluent is left out (it is the loop's gas), and the O2 supply is kept under
/// either [gasSet], since a bailed-out diver can breathe it open circuit
/// shallow and the analysis already loads tissues on it when they do.
@visibleForTesting
List<AvailableGas> buildAvailableGases(
  Dive dive, {
  required double maxPpO2,
  required AscentGasSet gasSet,
  bool forCcrBailout = false,
  List<DiveTank>? tanks,
  DiveEnvironment environment = DiveEnvironment.standard,
}) {
  bool keep(DiveTank t) {
    // A suit inflation bottle is no ascent gas (issue #4243).
    if (!t.role.isBreathingGas) return false;
    // A CCR bailout reads cylinder roles the way its switches are read, so
    // an untagged diluent is left out here exactly as a tagged one is.
    final role = forCcrBailout ? ccrCylinderRole(t) : t.role;
    if (forCcrBailout) {
      if (role == TankRole.diluent) return false;
      if (role == TankRole.oxygenSupply) return true;
    }
    if (gasSet == AscentGasSet.allCarried) return true;
    // A surface supply hose is the dive's bottom gas (issue #5753), so it is
    // the floor as the back gas is.
    return backmountRoles.contains(role) ||
        role == TankRole.surfaceSupply ||
        role == TankRole.deco ||
        role == TankRole.stage ||
        role == TankRole.bailout;
  }

  final gases = <AvailableGas>[];
  final seen = <String>{};
  for (final tank in (tanks ?? dive.tanks).where(keep)) {
    final fO2 = tank.gasMix.o2 / 100.0;
    final fHe = tank.gasMix.he / 100.0;
    final fN2 = (1.0 - fO2 - fHe).clamp(0.0, 1.0);
    // Deduplicate identical mixes so the optimizer's tie-break stays stable.
    final key = '${fO2.toStringAsFixed(4)}_${fHe.toStringAsFixed(4)}';
    if (!seen.add(key)) continue;
    gases.add(
      AvailableGas(
        fN2: fN2,
        fHe: fHe,
        maxPpO2Mod: gasSwitchDepthMeters(
          fO2,
          maxPpO2: maxPpO2,
          environment: environment,
        ),
      ),
    );
  }
  return gases;
}

/// Creates a ProfileAnalysisService using dive-specific GF and environment
/// (altitude, water type) when available, falling back to user settings.
///
/// [recordedAlgorithm] is the dive's own `decoAlgorithm`. It changes no
/// calculation -- the app always decompresses with Buhlmann-GF -- but it
/// travels with the resolved [GradientFactorSource] so a display can say that
/// a dive computed on, say, VPM was analyzed here with the diver's gradient
/// factors instead (#1047).
ProfileAnalysisService _resolveAnalysisService(
  Ref ref,
  int? gradientFactorLow,
  int? gradientFactorHigh, {
  DiveEnvironment environment = DiveEnvironment.standard,
  String? recordedAlgorithm,
}) {
  final gfSource = GradientFactorSource.resolve(
    diveGfLow: gradientFactorLow,
    diveGfHigh: gradientFactorHigh,
    settingsGfLow: ref.watch(gfLowProvider),
    settingsGfHigh: ref.watch(gfHighProvider),
    recordedAlgorithm: recordedAlgorithm,
  );
  // The shared, settings-configured service already stamps exactly this
  // source -- the diver's own gradient factors with no dive-recorded model to
  // name -- so reuse it rather than building a per-dive copy.
  if (environment == DiveEnvironment.standard &&
      gfSource.isFromDiverSettings &&
      gfSource.recordedAlgorithm == null) {
    return ref.watch(profileAnalysisServiceProvider);
  }
  return ProfileAnalysisService(
    gfSource: gfSource,
    ppO2WarningThreshold: ref.watch(ppO2MaxWorkingProvider),
    ppO2CriticalThreshold: ref.watch(ppO2MaxDecoProvider),
    cnsWarningThreshold: ref.watch(cnsWarningThresholdProvider),
    ascentRateWarning: ref.watch(ascentRateWarningProvider),
    ascentRateCritical: ref.watch(ascentRateCriticalProvider),
    lastStopDepth: ref.watch(lastStopDepthProvider),
    decoStopIncrement: ref.watch(decoStopIncrementProvider),
    environment: environment,
    cnsCalculationMethod: ref.watch(cnsCalculationMethodProvider),
  );
}

/// The NDL the calculated curve holds while in deco (see
/// [BuhlmannAlgorithm.calculateNdl]); the chart, tooltip and safety review
/// all read a negative NDL as a deco obligation.
const int _ndlInDeco = -1;

/// Whether the computer reported a mandatory deco stop at [point].
///
/// Computers report a no-stop time only while out of deco; at a stop the
/// sample carries the stop instead, so its stored NDL is null (or zero, from
/// Subsurface and Diving Log imports). Such a sample is in deco by the
/// computer's own model, which may disagree with the calculated one (VPM,
/// RGBM, other gradient factors), so it must not fall back to the calculated
/// NDL (#2551). Safety and deep stops are not deco: deep stops are
/// recommended stops that also occur on no-deco dives, and the statistics
/// deco scan does not count them either.
bool _isComputerDecoSample(DiveProfilePoint point) =>
    point.decoType == kDecoTypeDecoStop;

/// Whether the recorded data says which stops the computer asked for, none
/// included (#5288). A deco or deep stop flag without any stop depth does
/// not.
bool _hasComputerStopInfo(List<DiveProfilePoint> profile) =>
    profile.any((p) => (p.ceiling ?? 0) > 0) ||
    (!profile.any((p) => decoStopCeiling(p.decoType, 0) != null) &&
        profile.any(
          (p) =>
              _isKnownDecoType(p.decoType) ||
              (p.ndl ?? 0) > 0 ||
              (p.tts ?? 0) > 0,
        ));

/// Whether [decoType] is one of libdivecomputer's deco states.
bool _isKnownDecoType(int? decoType) =>
    decoType != null &&
    decoType >= kDecoTypeNdl &&
    decoType <= kDecoTypeDeepStop;

/// The computer's CNS curve, one value per [profile] sample.
///
/// Many computers log CNS only every few samples (the OSTC family on every
/// Nth one), and a sample without a reading is not the computer saying CNS
/// changed: CNS moves over minutes. So each sample holds the last computer
/// reading, and the samples before the first reading are empty. Filling every
/// gap from the calculation instead would make the curve step between two
/// models wherever they disagree (#2545).
List<double?> _heldComputerCns(List<DiveProfilePoint> profile) {
  double? held;
  return List<double?>.generate(profile.length, (i) {
    held = profile[i].cns ?? held;
    return held;
  });
}

/// [recorded] with its empty samples taken from [calculated].
List<T> _filled<T extends num>(
  List<T?> recorded,
  List<T>? calculated,
  T zero,
) => List<T>.generate(
  recorded.length,
  (i) =>
      recorded[i] ??
      (calculated != null && i < calculated.length ? calculated[i] : zero),
);

/// Overlays computer-reported decompression data onto a calculated
/// [ProfileAnalysis].
///
/// Each metric (NDL, ceiling, TTS, CNS, deco stop band) is independently
/// controlled by its own [MetricDataSource] parameter. When a source is
/// [MetricDataSource.computer] and computer data exists in the profile,
/// those values take priority over the Buhlmann-calculated values. Points
/// without computer data fall back to the calculated values, except that a
/// computer NDL sample at a deco stop reads as in deco, and that the deco stops
/// are calculated only when the computer's stops are unknown. The profile
/// draws NDL, TTS and CNS without that fallback, from
/// [ProfileAnalysis.recordedNdlCurve] and its siblings.
///
/// The deco stop band ([decoStopSource]) resolves against the incoming
/// (calculated) [ProfileAnalysis.decoStopCurve] rather than against the
/// possibly-overlaid ceiling curve, so choosing computer data for the
/// ceiling line does not implicitly change the band's source too.
///
/// Calculated safety stops that were really decompression come out here,
/// rather than at detection, because only now is it known which NDL curve the
/// analysis shows (see [splitOutDecoStops]).
///
/// Returns a tuple of the (possibly overlaid) [ProfileAnalysis] and a
/// [MetricSourceInfo] reporting the actual source used per metric after
/// fallback resolution.
(ProfileAnalysis, MetricSourceInfo) overlayComputerDecoData(
  ProfileAnalysis analysis,
  List<DiveProfilePoint> profile, {
  MetricDataSource ndlSource = MetricDataSource.calculated,
  MetricDataSource ceilingSource = MetricDataSource.calculated,
  MetricDataSource ttsSource = MetricDataSource.calculated,
  MetricDataSource cnsSource = MetricDataSource.calculated,
  MetricDataSource decoStopSource = MetricDataSource.calculated,
  MetricDataSource gtrSource = MetricDataSource.calculated,
  RebreatherPpO2? rebreatherPpO2,
  bool measuredPpO2Only = false,
}) {
  // A zero is not a reading. Computers that do not measure one of these
  // still leave a zero in every sample, so a series that is zero from end to
  // end counts as unreported and the calculated curve stands. TTS has always
  // been read that way; the Cressi Leonardo forces the same rule on the other
  // two, because it logs its deco obligation as a single bit and no numbers,
  // leaving a stop depth of zero through a stop and a no-stop time of zero
  // for the rest of the dive.
  final hasComputerNdl = profile.any((p) => p.ndl != null && p.ndl! > 0);
  // A deco flag is a reading in its own right: some sources (DAN DL7, Diving
  // Log, the Cressi Leonardo) record the obligation but no NDL numbers.
  final hasComputerDeco = profile.any(_isComputerDecoSample);
  final hasComputerCeiling = profile.any(
    (p) => p.ceiling != null && p.ceiling! > 0,
  );
  final hasComputerTts = profile.any((p) => p.tts != null && p.tts! > 0);
  // Air-integrated computers log their own GTR (libdc RBT, stored in
  // seconds); a null sample is the computer blanking its display.
  final hasComputerGtr = profile.any((p) => p.rbt != null);

  final useNdl =
      ndlSource == MetricDataSource.computer &&
      (hasComputerNdl || hasComputerDeco);
  // With deco flags and no NDL numbers the options grey out DC and show Calc
  // whatever the diver saved, so the profile draws the calculated NDL with
  // those flags either way (#5299). The figures keep following [ndlSource].
  final flagOnlyNdl = !hasComputerNdl && hasComputerDeco;
  final useCeiling =
      ceilingSource == MetricDataSource.computer && hasComputerCeiling;
  final useTts = ttsSource == MetricDataSource.computer && hasComputerTts;
  final hasComputerCnsData = hasComputerCns(profile);
  final useCns = cnsSource == MetricDataSource.computer && hasComputerCnsData;
  final useGtr = gtrSource == MetricDataSource.computer && hasComputerGtr;
  // Resolved independently of useCeiling: the deco stop band must not be
  // dragged along when the user picks "computer" for the ceiling line alone.
  // A computer that recorded deco data but no stops had none to show, so the
  // band is calculated only where the stops are unknown (#5288).
  final hasComputerStopInfo = _hasComputerStopInfo(profile);
  final useDecoStop =
      decoStopSource == MetricDataSource.computer && hasComputerStopInfo;

  // ---- ppO2 / O2 cell overlay (CCR/SCR) ----
  // For rebreather dives the displayed ppO2 must come from sensor data or the
  // setpoint, never the OC depth x FO2 fallback. The same resolved curve is fed
  // into the analysis (see [resolveRebreatherPpO2]) so the CNS/OTU numbers match
  // the displayed ppO2. Callers that already resolved it pass it in to avoid a
  // second pass over the profile; otherwise resolve it here.
  final resolved =
      rebreatherPpO2 ??
      resolveRebreatherPpO2(profile, measuredOnly: measuredPpO2Only);
  final resolvedPpO2 = resolved?.curve;
  final o2SensorCurves = resolved?.sensorCurves;
  final ppO2FromSensorAverage = resolved?.fromSensorAverage ?? false;
  final o2CellMvCurves = resolveO2CellMvCurves(profile);

  // Report actual source used (fallback to calculated if no data)
  final sourceInfo = (
    ndlActual: useNdl ? MetricDataSource.computer : MetricDataSource.calculated,
    ceilingActual: useCeiling
        ? MetricDataSource.computer
        : MetricDataSource.calculated,
    ttsActual: useTts ? MetricDataSource.computer : MetricDataSource.calculated,
    cnsActual: useCns ? MetricDataSource.computer : MetricDataSource.calculated,
    decoStopActual: useDecoStop
        ? MetricDataSource.computer
        : MetricDataSource.calculated,
    gtrActual: useGtr ? MetricDataSource.computer : MetricDataSource.calculated,
  );

  final deco = [for (final p in profile) _isComputerDecoSample(p)];
  final calculatedNdlWithFlags = flagOnlyNdl
      ? _filled(
          [for (final d in deco) d ? _ndlInDeco : null],
          analysis.ndlCurve,
          0,
        )
      : null;

  analysis = analysis.copyWith(
    hasComputerStopInfo: hasComputerStopInfo,
    recordedNdlCurve: calculatedNdlWithFlags,
    // An analysis overlaid before must not keep its DC lines here.
    clearRecordedCurves: true,
    recordedComputerMetrics: {
      // A deco flag alone holds no NDL figure to draw.
      if (hasComputerNdl) ComputerMetric.ndl,
      if (hasComputerTts) ComputerMetric.tts,
      if (hasComputerCnsData) ComputerMetric.cns,
      if (hasComputerGtr) ComputerMetric.gtr,
    },
  );

  if (!useNdl &&
      !useCeiling &&
      !useDecoStop &&
      !useTts &&
      !useCns &&
      !useGtr &&
      resolvedPpO2 == null) {
    // Millivolts stand alone: a dive can carry them with no ppO2, cells or
    // setpoint to overlay, and they must not be dropped on this path (#810).
    if (o2CellMvCurves != null) {
      return (
        _withDecoStopsSplitOut(
          analysis.copyWith(o2CellMvCurves: o2CellMvCurves),
          profile,
        ),
        sourceInfo,
      );
    }
    return (_withDecoStopsSplitOut(analysis, profile), sourceInfo);
  }

  final recordedNdl = useNdl && hasComputerNdl
      ? List<int?>.generate(profile.length, (i) {
          final ndl = profile[i].ndl;
          return deco[i] && (ndl == null || ndl <= 0) ? _ndlInDeco : ndl;
        })
      : null;
  final recordedTts = useTts
      ? List<int?>.generate(profile.length, (i) => profile[i].tts)
      : null;
  final recordedCns = useCns ? _heldComputerCns(profile) : null;

  // The profile draws short gaps held, the figures fill them from the
  // calculation as before.
  final timestamps = [for (final p in profile) p.timestamp];
  final overlaid = analysis.copyWith(
    // Without one positive reading the stored NDLs are zero placeholders, so
    // only the deco flag is taken into the filled curve.
    ndlCurve: useNdl
        ? calculatedNdlWithFlags ?? _filled(recordedNdl!, analysis.ndlCurve, 0)
        : null,
    recordedNdlCurve: recordedNdl == null
        ? null
        : holdShortReadingGaps(recordedNdl, timestamps),
    ceilingCurve: useCeiling
        ? List<double>.generate(
            profile.length,
            (i) =>
                profile[i].ceiling ??
                (i < analysis.ceilingCurve.length
                    ? analysis.ceilingCurve[i]
                    : 0.0),
          )
        : null,
    decoStopCurve: useDecoStop
        ? List<double>.generate(
            profile.length,
            // Raw DC stop depth, deliberately not re-quantized: some computers
            // use non-3m stop spacing and rounding would misreport what the
            // diver actually saw. A null means no obligation at that sample.
            (i) => profile[i].ceiling ?? 0.0,
          )
        : null,
    ttsCurve: recordedTts != null
        ? _filled(recordedTts, analysis.ttsCurve, 0)
        : null,
    recordedTtsCurve: recordedTts == null
        ? null
        : holdShortReadingGaps(recordedTts, timestamps),
    cnsCurve: recordedCns != null
        ? _filled(recordedCns, analysis.cnsCurve, 0.0)
        : null,
    recordedCnsCurve: recordedCns,
    // The computer's GTR verbatim: a null sample stays blank rather than
    // borrowing the calculated value, because this source exists to show
    // what the diver's display actually read.
    gtrCurve: useGtr
        ? List<int?>.generate(profile.length, (i) => profile[i].rbt)
        : null,
    // ppO2 from sensor/setpoint (null keeps the calculated curve).
    ppO2Curve: resolvedPpO2,
    o2SensorCurves: o2SensorCurves,
    o2CellMvCurves: o2CellMvCurves,
    ppO2FromSensorAverage: resolvedPpO2 != null ? ppO2FromSensorAverage : null,
    computerStopsWithCalculatedCeiling: useDecoStop && !useCeiling,
    decoStopsFromComputer: useDecoStop,
    decoStopFallback: useDecoStop && !hasComputerCeiling
        ? analysis.decoStopCurve
        : null,
  );

  return (_withDecoStopsSplitOut(overlaid, profile), sourceInfo);
}

/// [analysis] with its deco stops moved from its events to its deco stop
/// windows.
ProfileAnalysis _withDecoStopsSplitOut(
  ProfileAnalysis analysis,
  List<DiveProfilePoint> profile,
) {
  final (:events, :windows) = splitOutDecoStops(
    analysis.events,
    profile: profile,
    ndlCurve: analysis.ndlCurve,
  );
  if (windows.isEmpty) return analysis;
  return analysis.copyWith(events: events, decoStopWindows: windows);
}

// Top-level cell accessors so they can form a `const` list of tear-offs.
double? _o2Sensor1(DiveProfilePoint p) => p.o2Sensor1;
double? _o2Sensor2(DiveProfilePoint p) => p.o2Sensor2;
double? _o2Sensor3(DiveProfilePoint p) => p.o2Sensor3;
double? _o2Sensor4(DiveProfilePoint p) => p.o2Sensor4;
double? _o2Sensor5(DiveProfilePoint p) => p.o2Sensor5;
double? _o2Sensor6(DiveProfilePoint p) => p.o2Sensor6;

const _cellAccessors = <double? Function(DiveProfilePoint)>[
  _o2Sensor1,
  _o2Sensor2,
  _o2Sensor3,
  _o2Sensor4,
  _o2Sensor5,
  _o2Sensor6,
];

int? _o2SensorMv1(DiveProfilePoint p) => p.o2SensorMv1;
int? _o2SensorMv2(DiveProfilePoint p) => p.o2SensorMv2;
int? _o2SensorMv3(DiveProfilePoint p) => p.o2SensorMv3;
int? _o2SensorMv4(DiveProfilePoint p) => p.o2SensorMv4;
int? _o2SensorMv5(DiveProfilePoint p) => p.o2SensorMv5;
int? _o2SensorMv6(DiveProfilePoint p) => p.o2SensorMv6;

const _cellMvAccessors = <int? Function(DiveProfilePoint)>[
  _o2SensorMv1,
  _o2SensorMv2,
  _o2SensorMv3,
  _o2SensorMv4,
  _o2SensorMv5,
  _o2SensorMv6,
];

/// Builds one curve per cell, indexed by physical cell position (curve index
/// i == cell i+1), up to the highest-numbered cell that has any reading. A
/// lower cell that reports nothing still gets an all-null curve rather than
/// being dropped, so physical cell numbering stays correct even when cells are
/// absent or non-contiguous (e.g. a dead cell 2 on a three-cell head keeps
/// cell 3 at index 2). Cells above the highest reporting one are not emitted
/// at all. Null when no cell reports anything.
List<List<T?>>? _resolveCellCurves<T>(
  List<DiveProfilePoint> profile,
  List<T? Function(DiveProfilePoint)> accessors,
) {
  var highestCell = -1;
  for (var i = 0; i < accessors.length; i++) {
    if (profile.any((p) => accessors[i](p) != null)) highestCell = i;
  }
  if (highestCell < 0) return null;
  return [
    for (var i = 0; i <= highestCell; i++) profile.map(accessors[i]).toList(),
  ];
}

/// Exposes each O2 cell's raw output as its own per-sample curve, indexed by
/// physical cell position (curve index i == cell i+1), or null when no cell
/// reports millivolts.
///
/// Deliberately independent of [resolveRebreatherPpO2]: that resolver gates on
/// the cells' bar values, which are absent whenever the logged calibration
/// could not be trusted (issue #810). Deriving these from it would make the
/// graph depend on an unrelated aggregate ppO2 sample happening to exist.
/// Gaps stay null so a cell that stops reporting breaks its line.
List<List<int?>>? resolveO2CellMvCurves(List<DiveProfilePoint> profile) =>
    _resolveCellCurves(profile, _cellMvAccessors);

double? _cellAverage(DiveProfilePoint p) {
  var sum = 0.0;
  var count = 0;
  for (final accessor in _cellAccessors) {
    final value = accessor(p);
    if (value != null) {
      sum += value;
      count++;
    }
  }
  return count == 0 ? null : sum / count;
}

/// Resolved per-sample ppO2 for a rebreather dive.
typedef RebreatherPpO2 = ({
  /// ppO2 (bar) at each sample, continuous (last-known carried across gaps).
  List<double> curve,

  /// True when [curve] comes from averaging O2 cells (no computer-supplied
  /// ppO2 was available). Used to label the chart tooltip.
  bool fromSensorAverage,

  /// Each O2 cell exposed as its own per-sample curve for the tooltip, or null
  /// when the dive has no cell data.
  List<List<double?>>? sensorCurves,
});

/// Resolves the per-sample ppO2 curve for a rebreather dive from sensor/setpoint
/// data, returning null for profiles with no cells/ppO2/setpoint (e.g. OC).
///
/// This is the single source of truth for rebreather ppO2: it is used both to
/// display the ppO2 curve and to drive the CNS/OTU calculation, so the two never
/// disagree. ppO2 priority is computer ppO2 (dc_supplied) -> cell average ->
/// setpoint, never the OC depth x FO2 fallback (the CCR ppO2 source rule).
///
/// [measuredOnly] drops the setpoint fallback, for a semi-closed loop: it holds
/// no setpoint, so a recorded one says nothing about what was breathed.
RebreatherPpO2? resolveRebreatherPpO2(
  List<DiveProfilePoint> profile, {
  bool measuredOnly = false,
}) {
  final hasComputerPpO2 = profile.any((p) => p.ppO2 != null);
  final hasCells = profile.any((p) => _cellAverage(p) != null);
  final hasSetpoint = !measuredOnly && profile.any((p) => p.setpoint != null);
  final hasSensorData = hasComputerPpO2 || hasCells;
  final hasRebreatherPpO2 = hasSensorData || hasSetpoint;
  if (!hasRebreatherPpO2) return null;

  // Pick ONE source for the whole dive — sensor data when present, otherwise
  // the setpoint — and never mix them. Mixing makes the curve jump between the
  // measured value and the setpoint on samples where the cells are momentarily
  // absent. Within the chosen source, hold the last known value across gaps
  // (and back-fill leading gaps with the first reading) so the curve stays
  // continuous instead of dropping out.
  final raw = List<double?>.generate(profile.length, (i) {
    final p = profile[i];
    return hasSensorData ? (p.ppO2 ?? _cellAverage(p)) : p.setpoint;
  });
  final firstKnown = raw.firstWhere((v) => v != null, orElse: () => null);
  double? carry = firstKnown;
  final curve = List<double>.generate(profile.length, (i) {
    final value = raw[i];
    if (value != null) carry = value;
    return carry ?? 0.0;
  });

  // Expose each cell as its own per-sample curve, indexed by physical cell
  // position so the tooltip labels them correctly (curve index i == Sensor
  // i+1).
  final sensorCurves = _resolveCellCurves(profile, _cellAccessors);

  return (
    curve: curve,
    // Tooltip labels the value as an average only when cells are the source
    // (no computer-supplied ppO2 was available).
    fromSensorAverage: hasSensorData && !hasComputerPpO2,
    sensorCurves: sensorCurves,
  );
}

/// Provider for the ProfileAnalysisService configured with user settings
final profileAnalysisServiceProvider = Provider<ProfileAnalysisService>((ref) {
  // Get decompression settings
  final gfLow = ref.watch(gfLowProvider);
  final gfHigh = ref.watch(gfHighProvider);
  final ppO2MaxWorking = ref.watch(ppO2MaxWorkingProvider);
  final ppO2MaxDeco = ref.watch(ppO2MaxDecoProvider);
  final cnsWarningThreshold = ref.watch(cnsWarningThresholdProvider);
  final ascentRateWarning = ref.watch(ascentRateWarningProvider);
  final ascentRateCritical = ref.watch(ascentRateCriticalProvider);
  final lastStopDepth = ref.watch(lastStopDepthProvider);
  final decoStopIncrement = ref.watch(decoStopIncrementProvider);

  return ProfileAnalysisService(
    gfLow: gfLow / 100.0, // Convert from percentage to fraction
    gfHigh: gfHigh / 100.0,
    ppO2WarningThreshold: ppO2MaxWorking,
    ppO2CriticalThreshold: ppO2MaxDeco,
    cnsWarningThreshold: cnsWarningThreshold,
    ascentRateWarning: ascentRateWarning,
    ascentRateCritical: ascentRateCritical,
    lastStopDepth: lastStopDepth,
    decoStopIncrement: decoStopIncrement,
    cnsCalculationMethod: ref.watch(cnsCalculationMethodProvider),
  );
});

/// Input parameters for running profile analysis on a background isolate.
///
/// All fields must be isolate-safe (primitives, lists, enums, simple classes).
class _ProfileAnalysisInput {
  final double gfLow;
  final double gfHigh;
  final double ppO2WarningThreshold;
  final double ppO2CriticalThreshold;
  final int cnsWarningThreshold;
  final double ascentRateWarning;
  final double ascentRateCritical;
  final double lastStopDepth;
  final double decoStopIncrement;
  final String diveId;
  final List<double> depths;
  final List<int> timestamps;
  final double o2Fraction;
  final double heFraction;
  final double startCns;
  final List<double>? pressures;
  final List<double>? consumptionPressures;
  final DiveMode diveMode;
  final double? setpointHigh;
  final double? setpointLow;
  final double? scrInjectionRate;
  final double? scrSupplyO2Percent;
  final double scrVo2;
  final List<TissueCompartment>? startCompartments;
  final double startOtu;
  final List<ProfileGasSegment>? gasSegments;
  final List<AvailableGas>? ascentGases; // OC only; null => FixedAscentGas
  final double ascentMaxPpO2;
  final List<double>? rebreatherPpO2Curve;
  final DiveEnvironment environment;
  final CnsCalculationMethod cnsCalculationMethod;
  final double gtrReserveBar;

  const _ProfileAnalysisInput({
    required this.gfLow,
    required this.gfHigh,
    required this.ppO2WarningThreshold,
    required this.ppO2CriticalThreshold,
    required this.cnsWarningThreshold,
    required this.ascentRateWarning,
    required this.ascentRateCritical,
    required this.lastStopDepth,
    required this.decoStopIncrement,
    required this.diveId,
    required this.depths,
    required this.timestamps,
    required this.o2Fraction,
    required this.heFraction,
    required this.startCns,
    this.pressures,
    this.consumptionPressures,
    this.diveMode = DiveMode.oc,
    this.setpointHigh,
    this.setpointLow,
    this.scrInjectionRate,
    this.scrSupplyO2Percent,
    this.scrVo2 = ScrCalculator.defaultVo2,
    this.startCompartments,
    this.startOtu = 0.0,
    this.gasSegments,
    this.ascentGases,
    this.ascentMaxPpO2 = 1.6,
    this.rebreatherPpO2Curve,
    this.environment = DiveEnvironment.standard,
    this.cnsCalculationMethod = CnsCalculationMethod.shearwater,
    this.gtrReserveBar = defaultGtrReserveBar,
  });
}

/// Top-level function for [compute] -- runs Buhlmann profile analysis on a
/// background isolate so the UI thread stays responsive.
ProfileAnalysis _runProfileAnalysis(_ProfileAnalysisInput input) {
  final service = ProfileAnalysisService(
    gfLow: input.gfLow,
    gfHigh: input.gfHigh,
    ppO2WarningThreshold: input.ppO2WarningThreshold,
    ppO2CriticalThreshold: input.ppO2CriticalThreshold,
    cnsWarningThreshold: input.cnsWarningThreshold,
    ascentRateWarning: input.ascentRateWarning,
    ascentRateCritical: input.ascentRateCritical,
    lastStopDepth: input.lastStopDepth,
    decoStopIncrement: input.decoStopIncrement,
    environment: input.environment,
    cnsCalculationMethod: input.cnsCalculationMethod,
  );
  final ascentGasPlan =
      input.ascentGases != null && input.ascentGases!.isNotEmpty
      ? OptimalOcAscentGas(
          gases: input.ascentGases!,
          maxPpO2: input.ascentMaxPpO2,
        )
      : null;
  return service.analyze(
    diveId: input.diveId,
    depths: input.depths,
    timestamps: input.timestamps,
    o2Fraction: input.o2Fraction,
    heFraction: input.heFraction,
    startCns: input.startCns,
    pressures: input.pressures,
    consumptionPressures: input.consumptionPressures,
    diveMode: input.diveMode,
    setpointHigh: input.setpointHigh,
    setpointLow: input.setpointLow,
    scrInjectionRate: input.scrInjectionRate,
    scrSupplyO2Percent: input.scrSupplyO2Percent,
    scrVo2: input.scrVo2,
    startCompartments: input.startCompartments,
    startOtu: input.startOtu,
    gasSegments: input.gasSegments,
    ascentGasPlan: ascentGasPlan,
    rebreatherPpO2Curve: input.rebreatherPpO2Curve,
    gtrReserveBar: input.gtrReserveBar,
  );
}

/// Lean dive hydration for the analysis pipeline: dive-row scalars, tanks,
/// and the merged profile only -- no joined display entities (WS2, large-DB
/// performance). Held for [diveDataRetention] after its last use, so a
/// residual-chain walk over a repetitive dive week hydrates each prior dive
/// once while you browse that week instead of fully re-hydrating on every
/// detail open, and a dive left alone frees itself (#4254). Self-invalidates
/// on the analysis-input tick (the tables this hydration actually reads), so
/// the residual-chain cache survives writes to unrelated detail tables such
/// as media.
final analysisDiveProvider = FutureProvider.autoDispose.family<Dive?, String>((
  ref,
  diveId,
) async {
  retainDiveData(ref);
  final repository = ref.watch(diveRepositoryProvider);
  // Analysis-input tick only: this provider feeds profileAnalysisProvider,
  // so invalidating it on the broad detail tick (which includes media)
  // re-ran the full analysis cascade after merely viewing a photo.
  ref.invalidateSelfWhen(repository.watchAnalysisInputChanges());
  // The site's water type and altitude are the deco fallbacks (issues #3196,
  // #5040), watched on their own so a bulk site write never re-runs every
  // analysis.
  ref.invalidateSelfWhen(repository.watchSiteAnalysisValueChanges(diveId));
  return repository.getDiveForAnalysis(diveId);
});

/// The primary of [sources]: the row flagged primary, or the first row when
/// none is, the same rule [activeSourceProfileProvider] resolves the chart's
/// series with.
DiveDataSource primaryDataSource(List<DiveDataSource> sources) =>
    sources.where((s) => s.isPrimary).firstOrNull ?? sources.first;

/// The samples the dive-level analysis ([profileAnalysisProvider]) replays.
///
/// [sourceProfile] and [source] are set when [points] is one source's own
/// bucket rather than `dive.profile`.
typedef DiveAnalysisSeries = ({
  List<DiveProfilePoint> points,
  SourceProfile? sourceProfile,
  DiveDataSource? source,
});

/// The series [profileAnalysisProvider] analyses: the one the chart draws
/// when nothing is selected.
///
/// On a dive whose chart draws one source at a time
/// ([usesPerSourceRendering]) that is the primary source's own samples.
/// `dive.profile` there is every computer's samples interleaved by
/// timestamp, and neighbouring samples from two computers disagree by their
/// clock offset: replayed as one dive, every step between them reads as a
/// sudden rise or descent (#2888). Everywhere else it is `dive.profile`.
///
/// A primary that owns no samples (a metadata-only source promoted to
/// primary) falls back to `dive.profile` only while that is not interleaved,
/// meaning at most one other source recorded the dive or the recordings
/// follow one another. Otherwise there is no one recording to analyse, and
/// this is null.
///
/// Null too when the dive has no profile.
final diveAnalysisSeriesProvider = FutureProvider.autoDispose
    .family<DiveAnalysisSeries?, String>((ref, diveId) async {
      retainDiveData(ref);
      final dive = await ref.watch(analysisDiveProvider(diveId).future);
      if (dive == null || dive.profile.isEmpty) return null;
      final DiveAnalysisSeries whole = (
        points: dive.profile,
        sourceProfile: null,
        source: null,
      );
      final sources = await ref.watch(diveDataSourcesProvider(diveId).future);
      // One source can never render per source, so answer it without reading
      // the buckets: the common case, and sourceProfilesProvider is a database
      // round trip.
      if (sources.length < 2) return whole;
      final profiles = await ref.watch(sourceProfilesProvider(diveId).future);
      if (!usesPerSourceRendering(sources, profiles.values)) return whole;
      final primary = primaryDataSource(sources);
      final own = profiles[primary.id];
      if (own == null || own.points.isEmpty) {
        final recorded = [
          for (final p in profiles.values)
            if (p.points.isNotEmpty) p,
        ];
        return recorded.length < 2 || sourceProfilesAreSequential(recorded)
            ? whole
            : null;
      }
      return (points: own.points, sourceProfile: own, source: primary);
    });

/// Provider for profile analysis of a specific dive.
///
/// Replays the samples [diveAnalysisSeriesProvider] picks: on a dive with
/// several computers, the primary source's own. Every reader of the dive's
/// analysis (the safety review, the residual CNS, tissue and OTU carried into
/// the next dive, the deco classification, the planner) therefore sees the
/// dive the chart draws, never two computers' samples interleaved.
///
/// Recursively computes residual CNS from previous dives: looks up the
/// previous dive via [profileAnalysisProvider] (different dive ID), applies
/// surface-interval decay, and uses the result as startCns. A previous dive
/// with no known oxygen exposure does not end the chain: it reads through to
/// the dive before (see [_lookBackPastUnknownDives]). The chain terminates
/// when there is no earlier dive or the surface time reaches 24h.
final profileAnalysisProvider = FutureProvider.autoDispose.family<ProfileAnalysis?, String>((
  ref,
  diveId,
) async {
  retainDiveData(ref);
  try {
    // Await the dive itself (not just its current AsyncValue snapshot). Reading
    // `analysisDiveProvider(id).future` suspends this provider until the dive
    // resolves, rather than mapping a momentary loading state to a resolved
    // null. The old `.when(loading: () => null)` form committed an
    // AsyncData(null) whenever the analysis built while the dive was still
    // loading -- which a concurrent evaluator (residual-CNS/tissue/OTU lookback
    // from another dive, or stats aggregation) reliably triggers, especially
    // for the heavier merged profile of a multi-computer dive. Riverpod then
    // retained that null and never recomputed until a detail-table write or an
    // app restart, blanking every analysis-derived overlay and the deco/tissue
    // panels in the meantime. Errors surface to the outer catch below.
    final dive = await ref.watch(analysisDiveProvider(diveId).future);

    if (dive == null || dive.profile.isEmpty) {
      _log.debug('No profile data for dive $diveId');
      return null;
    }

    final series = await ref.watch(diveAnalysisSeriesProvider(diveId).future);
    if (series == null) return null;
    final own = series.sourceProfile;
    final source = series.source;
    if (own == null || source == null) {
      return await computeAnalysisForProfile(ref, dive, series.points);
    }
    return await computeAnalysisForProfile(
      ref,
      dive,
      own.points,
      computerId: own.computerId,
      sourceId: own.sourceId,
      // No source flagged primary: the first row stands in, with its own GFs.
      decoSource: source.isPrimary ? null : source,
      perSource: true,
    );
  } catch (e, stackTrace) {
    _log.error(
      'Failed to analyze profile for dive: $diveId',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
});

/// A [ProfileAnalysisService] configured from [inputs] alone, for the paths
/// that resolve no per-dive gradient factors or environment.
ProfileAnalysisService _analysisServiceFor(AnalysisSettings inputs) =>
    ProfileAnalysisService(
      gfLow: inputs.gfLowFraction,
      gfHigh: inputs.gfHighFraction,
      ppO2WarningThreshold: inputs.ppO2MaxWorking,
      ppO2CriticalThreshold: inputs.ppO2MaxDeco,
      cnsWarningThreshold: inputs.cnsWarningThreshold,
      ascentRateWarning: inputs.ascentRateWarning,
      ascentRateCritical: inputs.ascentRateCritical,
      lastStopDepth: inputs.lastStopDepth,
      decoStopIncrement: inputs.decoStopIncrement,
      cnsCalculationMethod: inputs.cnsCalculationMethod,
    );

/// Runs the full analysis pipeline over [profile] samples of [dive].
///
/// Extracted from [profileAnalysisProvider] so per-source analysis
/// ([sourceProfileAnalysisProvider]) can run the identical pipeline over one
/// data source's own samples. [computerId] scopes tank data to the owning
/// computer: null keeps the legacy behavior (all tanks, used for
/// single-source dives); non-null restricts gas mix and tank pressures to
/// the tanks that computer breathed ([DiveTank.isUsedBy]): its own, the
/// cylinders it shares with another computer, and unattributed (manually
/// added) tanks, which belong to the dive rather than to either computer.
///
/// [sourceId] is the data source [profile] belongs to; with [computerId] it
/// picks that source's own pressure series on each tank.
///
/// [decoSource] is the non-primary data source whose samples [profile] is:
/// its own recorded gradient factors and deco algorithm drive the
/// recompute. The dive row carries only the primary computer's (or the
/// diver's edit of them), so a consolidated secondary analysed with those
/// shows another computer's ceiling, deco status and tissue loading. Null
/// reads them from [dive].
///
/// [perSource] marks the analysis of one data source's samples rather than
/// the whole dive. It scopes which computer's events displace computed ones
/// (see [mergeEvents]), and is what tells a source with no computer apart
/// from a dive-level analysis, since both pass a null [computerId].
///
/// Throws on failure; callers wrap with their own error handling.
Future<ProfileAnalysis?> computeAnalysisForProfile(
  Ref ref,
  Dive dive,
  List<DiveProfilePoint> profile, {
  String? computerId,
  String? sourceId,
  DiveDataSource? decoSource,
  bool perSource = false,
}) async {
  {
    // Every settings-derived input below (gradient factors, ppO2 and ascent
    // thresholds, the legend's per-metric sources) is read from one snapshot,
    // taken once the active diver's settings have loaded. Before then the
    // settings are the `const AppSettings()` placeholder (#1859) or, right
    // after a diver switch, the previous diver's (#2564). A safety review and
    // the deco classification are persisted from this analysis, and the
    // snapshot's fingerprint stamped on it below says which settings they
    // came from (#2592).
    await awaitCurrentDiverSettings(ref);
    final inputs = ref.watch(analysisSettingsProvider);
    final diveId = dive.id;
    if (dive.isGauge) {
      // Gauge dives log depth+time only: no gas or decompression. Use the
      // user-configured analysis service (so ascent-rate thresholds match other
      // modes) but skip the gas/GF work and the computer-deco overlay; return a
      // profile-only analysis, still surfacing any dive-computer events. With
      // no gas logged its own oxygen dose is unknown, so it holds the CNS it
      // started with as a minimum: a blank exposure would read as a full
      // recovery to the next dive and to the live readout.
      final residualCns = await _computeResidualCns(ref, diveId, inputs);
      final analysis = _analysisServiceFor(inputs)
          .analyze(
            diveId: diveId,
            depths: profile.map((p) => p.depth).toList(),
            timestamps: profile.map((p) => p.timestamp).toList(),
            diveMode: DiveMode.gauge,
          )
          .copyWith(
            inputsFingerprint: inputs.fingerprint,
            o2Exposure: O2Exposure(
              cnsStart: residualCns.cns,
              cnsEnd: residualCns.cns,
              cnsUnknownDiveAge: Duration.zero,
            ),
          );
      final dbEvents = await ref.watch(
        diveComputerEventsProvider(diveId).future,
      );
      return dbEvents.isEmpty
          ? analysis
          : analysis.copyWith(
              events: mergeEvents(
                analysis.events,
                dbEvents,
                analyzedSource: perSource ? (computerId: computerId) : null,
              ),
            );
    }
    // A computer breathed the tanks it owns, the ones it shares with another
    // computer (a consolidated cylinder both logged), and unattributed ones.
    final tanks = computerId == null
        ? dive.tanks
        : dive.tanks.where((t) => t.isUsedBy(computerId)).toList();
    final tankIds = {for (final t in tanks) t.id};
    final repository = ref.watch(diveRepositoryProvider);
    // Resolve GF values: use dive-specific if provided, else user settings.
    // Resolved here rather than inside the isolate because only this side
    // knows the dive; the source is stamped onto the returned analysis below
    // so a display can name the origin of every deco number it prints (#1047).
    final (
      recordedGfLow,
      recordedGfHigh,
      recordedAlgorithm,
    ) = decoSource != null
        ? (
            decoSource.gradientFactorLow,
            decoSource.gradientFactorHigh,
            decoSource.decoAlgorithm,
          )
        : (dive.gradientFactorLow, dive.gradientFactorHigh, dive.decoAlgorithm);
    final gfSource = GradientFactorSource.resolve(
      diveGfLow: recordedGfLow,
      diveGfHigh: recordedGfHigh,
      settingsGfLow: inputs.gfLow,
      settingsGfHigh: inputs.gfHigh,
      recordedAlgorithm: recordedAlgorithm,
    );
    if (gfSource.origin == GfOrigin.computer) {
      _log.debug(
        'Using dive-specific GF ${gfSource.low}/${gfSource.high} '
        'for dive $diveId',
      );
    }

    // Extract profile data
    final depths = profile.map((p) => p.depth).toList();
    final timestamps = profile.map((p) => p.timestamp).toList();

    // Try to get per-tank pressure data first (works for single and multi-tank)
    List<double>? pressures;
    Map<String, List<TankPressurePoint>>? scopedTankPressures;
    if (tanks.isNotEmpty) {
      // Load per-tank pressure data from the tank_pressure_series table
      final tankPressureRepo = ref.watch(tankPressureRepositoryProvider);
      // Scope pressure curves to the requested computer: its own series on
      // each tank it breathed. A cylinder two computers share carries both
      // computers' series, and the dive-wide read prefers the primary's, so
      // a secondary would otherwise analyse another computer's curve
      // (#2560). Null keeps every tank (primary-source / legacy behavior).
      final tankPressures = computerId == null
          ? await tankPressureRepo.getTankPressuresForDive(diveId)
          : <String, List<TankPressurePoint>>{
              for (final entry
                  in (await tankPressureRepo.getTankPressuresForComputer(
                    diveId,
                    computerId,
                    sourceId: sourceId,
                  )).entries)
                if (tankIds.contains(entry.key)) entry.key: entry.value,
            };

      if (tankPressures.isNotEmpty) {
        scopedTankPressures = tankPressures;
        _log.debug(
          'Loading multi-tank pressure data: ${tankPressures.length} tanks',
        );
        pressures = combineMultiTankPressures(
          timestamps: timestamps,
          tankPressures: tankPressures,
          tanks: tanks,
        );
      }
    }

    // Get gas mix from the first breathing cylinder (issue #4243)
    double o2Fraction = 0.21; // Default to air
    double heFraction = 0.0;
    if (breathingTanks(tanks) case [final primaryTank, ...]) {
      o2Fraction = primaryTank.gasMix.o2 / 100.0;
      heFraction = primaryTank.gasMix.he / 100.0;
    }

    // Per-metric source preferences from the legend, via the snapshot, which
    // selects only those fields: toggling visibility or expanding menu
    // sections does NOT trigger a full Buhlmann recalculation. The ceiling
    // line has no source toggle; it always uses the calculated (exact,
    // continuous) curve, so no ceilingSource is read here (issue #755).
    final ndlSource = inputs.ndlSource;
    final ttsSource = inputs.ttsSource;
    final cnsSource = inputs.cnsSource;
    final decoStopSource = inputs.decoStopSource;
    final gtrSource = inputs.gtrSource;
    final gtrReserveBar = inputs.gtrReservePressure;

    final useComputerCns = cnsSource == MetricDataSource.computer;
    final computerCns = useComputerCns ? extractComputerCns(profile) : null;

    // Compute residual CNS (skip if this dive has computer CNS data)
    final residualCns = computerCns != null
        ? (cns: computerCns.cnsStart, unknownDiveAge: null)
        : await _computeResidualCns(ref, diveId, inputs);
    final startCns = residualCns.cns;

    // Compute residual tissue state from previous dives (48h cutoff)
    final startCompartments = await _computeResidualTissueState(
      ref,
      dive,
      inputs,
    );

    // Compute cumulative OTU from earlier same-day dives
    final startOtu = await _computeResidualOtu(ref, diveId);

    // Resolve rebreather loop ppO2 once and reuse it for the analysis
    // (CNS/OTU and CCR inert-gas loading) and the display overlay so they
    // always agree.
    final rebreatherPpO2 = dive.diveMode == DiveMode.oc
        ? null
        : resolveRebreatherPpO2(
            profile,
            measuredOnly: dive.diveMode == DiveMode.scr,
          );
    // Scope switches to this computer's own gas plan: on a multi-source
    // dive, getGasSwitchesForDive returns every computer's switches on its
    // own clock, and mixing another computer's timestamps into this source's
    // schedule can produce a non-monotonic list that BuhlmannAlgorithm
    // rejects outright (#garmin-cloud-merge-analysis-blank), silently
    // blanking every decompression/gas overlay. A switch must go to a tank
    // this computer breathed, and be its own or unattributed: a cylinder two
    // computers share carries both computers' switches (#2560).
    List<GasSwitchWithTank>? scopedSwitchesRead;
    Future<List<GasSwitchWithTank>> scopedGasSwitches() async =>
        scopedSwitchesRead ??= (await repository.getGasSwitchesForDive(diveId))
            .where(
              (gs) =>
                  computerId == null ||
                  (tankIds.contains(gs.gasSwitch.tankId) &&
                      gs.gasSwitch.appliesTo(computerId)),
            )
            .toList();
    final gasSegments = switch (dive.diveMode) {
      DiveMode.oc => buildProfileGasSegments(
        dive,
        await scopedGasSwitches(),
        tanks: tanks,
        // A secondary computer's own bucket on a multi-source dive can
        // start before the merged timeline's zero point (it was switched on
        // earlier); seed the schedule there instead of a hardcoded 0.
        startTimestamp: timestamps.isEmpty ? 0 : timestamps.first,
      ),
      // A CCR diver's switches change the diluent or bail out (#577).
      DiveMode.ccr => buildRebreatherProfileGasSegments(
        dive,
        profile: profile,
        rebreatherPpO2: rebreatherPpO2,
        gasSwitches: await scopedGasSwitches(),
        tanks: tanks,
      ),
      // Gauge dives return a profile-only analysis before this point; they
      // take the rebreather arm only for exhaustiveness (it returns null).
      DiveMode.scr || DiveMode.gauge => buildRebreatherProfileGasSegments(
        dive,
        profile: profile,
        rebreatherPpO2: rebreatherPpO2,
      ),
    };
    final ascentMaxPpO2 = inputs.ppO2MaxDeco;
    final environment = dive.environment;
    // The consumption curve splits the cylinders' logged drops, shaped by
    // the transmitters, so it adds up to the dive's own gas and rate with
    // no factor to align it (issue #5308). Drawn where the measured track
    // would be, open circuit only. A dive with only logged start and end
    // pressures gets none on purpose: with no readings to shape it, the
    // split follows time and ambient pressure alone, so the curve would be
    // flat at the dive's mean by construction and look like a measured
    // trend. Its segment and phase rows still carry the same totals and
    // mean. A computer's own analysis reads the cylinders as its segment
    // card does ([computerConsumptionInputs]): its own series' drop on a
    // cylinder it logged, and every cylinder only another computer logged
    // too, so the curve is the diver's whole consumption (issue #5810). Its
    // readings may all be another computer's: a computer that logged its
    // cylinder by hand still draws the curve its partner's transmitter
    // shapes.
    List<double>? consumptionPressures;
    final consumption = computerId == null || dive.diveMode != DiveMode.oc
        ? null
        : computerConsumptionInputs(
            tanks: dive.tanks,
            computerId: computerId,
            gasSwitches: await repository.getGasSwitchesForDive(diveId),
            ownPressures: scopedTankPressures ?? const {},
            sourceProfiles: (await ref.watch(
              sourceProfilesProvider(diveId).future,
            )).values,
            divePressures:
                cylindersOnlyOthersLogged(dive.tanks, computerId).isEmpty
                ? const {}
                : await ref
                      .watch(tankPressureRepositoryProvider)
                      .getTankPressuresForDive(diveId),
          );
    final shapedByReadings = consumption == null
        ? pressures != null && scopedTankPressures != null
        : consumption.tankPressures.isNotEmpty;
    if (shapedByReadings && dive.diveMode == DiveMode.oc) {
      final drawdowns = DiveGasDrawdowns.of(
        profile: profile,
        tanks: consumption?.tanks ?? tanks,
        gasSwitches: consumption?.gasSwitches ?? await scopedGasSwitches(),
        tankPressures: consumption?.tankPressures ?? scopedTankPressures,
        environment: environment,
        gasModel: GasModel.ideal,
        runtimeSeconds: computerId == null
            ? dive.measuredRuntime?.inSeconds
            : null,
      );
      if (!drawdowns.isEmpty) {
        consumptionPressures = [
          for (final t in timestamps) drawdowns.referenceBarAt(t),
        ];
      }
    }
    // OC ascends on its carried gases; a CCR dive that bailed out ascends
    // from its bailout samples on what it carried, the O2 supply included
    // and the diluent left out.
    final ascentGases = switch (dive.diveMode) {
      DiveMode.oc => buildAvailableGases(
        dive,
        maxPpO2: ascentMaxPpO2,
        gasSet: inputs.ascentGasSet,
        environment: environment,
      ),
      DiveMode.ccr when hasOpenCircuitBailout(gasSegments) =>
        buildAvailableGases(
          dive,
          maxPpO2: ascentMaxPpO2,
          gasSet: inputs.ascentGasSet,
          forCcrBailout: true,
          tanks: tanks,
          environment: environment,
        ),
      _ => null,
    };
    // Run Buhlmann analysis on a background isolate to keep UI responsive
    _log.debug(
      'Analyzing profile for dive $diveId with ${depths.length} points, '
      'pressures: ${pressures?.length ?? 0}, mode: ${dive.diveMode}, '
      'startCns: ${startCns.toStringAsFixed(1)}',
    );
    final computed = await compute(
      _runProfileAnalysis,
      _ProfileAnalysisInput(
        gfLow: gfSource.lowFraction,
        gfHigh: gfSource.highFraction,
        ppO2WarningThreshold: inputs.ppO2MaxWorking,
        ppO2CriticalThreshold: inputs.ppO2MaxDeco,
        cnsWarningThreshold: inputs.cnsWarningThreshold,
        ascentRateWarning: inputs.ascentRateWarning,
        ascentRateCritical: inputs.ascentRateCritical,
        lastStopDepth: inputs.lastStopDepth,
        decoStopIncrement: inputs.decoStopIncrement,
        diveId: diveId,
        depths: depths,
        timestamps: timestamps,
        o2Fraction: o2Fraction,
        heFraction: heFraction,
        startCns: startCns,
        pressures: pressures,
        consumptionPressures: consumptionPressures,
        diveMode: dive.diveMode,
        setpointHigh: dive.setpointHigh,
        setpointLow: dive.setpointLow,
        scrInjectionRate: dive.scrInjectionRate,
        scrSupplyO2Percent: dive.diluentGas?.o2,
        scrVo2: dive.assumedVo2 ?? 1.3,
        startCompartments: startCompartments,
        startOtu: startOtu,
        gasSegments: gasSegments,
        ascentGases: ascentGases,
        cnsCalculationMethod: inputs.cnsCalculationMethod,
        environment: environment,
        ascentMaxPpO2: ascentMaxPpO2,
        rebreatherPpO2Curve: rebreatherPpO2?.curve,
        gtrReserveBar: gtrReserveBar,
      ),
    );
    // The isolate only ever saw two fractions, so it stamped the conservative
    // settings origin. Restore the source resolved above, whose fractions are
    // the very ones it decompressed with. The fingerprint records the
    // settings snapshot every other input above came from.
    final analysis = computed.copyWith(
      gfSource: gfSource,
      inputsFingerprint: inputs.fingerprint,
    );

    // After a bailout the chart's ppO2 is the gas breathed, not the cells'
    // reading of the abandoned loop (#577).
    final displayedPpO2 =
        rebreatherPpO2 != null &&
            dive.diveMode == DiveMode.ccr &&
            hasOpenCircuitBailout(gasSegments)
        ? (
            curve: breathedPpO2Curve(
              loopCurve: rebreatherPpO2.curve,
              analysedCurve: analysis.ppO2Curve,
              timestamps: timestamps,
              segments: gasSegments!,
            ),
            fromSensorAverage: rebreatherPpO2.fromSensorAverage,
            sensorCurves: rebreatherPpO2.sensorCurves,
          )
        : rebreatherPpO2;

    // Overlay computer-reported deco data where available
    final (overlaid, sourceInfo) = overlayComputerDecoData(
      analysis,
      profile,
      ndlSource: ndlSource,
      // ceilingSource omitted: defaults to calculated so the ceiling line is
      // always the exact continuous curve (issue #755).
      ttsSource: ttsSource,
      cnsSource: cnsSource,
      decoStopSource: decoStopSource,
      gtrSource: gtrSource,
      rebreatherPpO2: displayedPpO2,
      measuredPpO2Only: dive.diveMode == DiveMode.scr,
    );

    // Publish actual source info for legend badge display. Guard with
    // ref.mounted: this runs right after the compute() isolate call (a real
    // async gap), and with several per-source analyses now in flight at
    // once (active source + overlays), this provider instance can have
    // been disposed by a rebuild before the isolate returns -- using a
    // disposed Ref throws.
    if (ref.mounted) {
      ref.read(metricSourceInfoProvider.notifier).state = sourceInfo;
    }

    // Override o2Exposure with computer-reported CNS start/end
    final withCns = overlaid.copyWith(
      o2Exposure: overlaid.o2Exposure.copyWith(
        cnsStart: computerCns?.cnsStart,
        cnsEnd: computerCns?.cnsEnd,
        cnsUnknownDiveAge: residualCns.unknownDiveAge,
      ),
    );

    // Merge DB events (dive computer events) with auto-detected events
    final dbEvents = await ref.watch(diveComputerEventsProvider(diveId).future);
    if (dbEvents.isEmpty) {
      return withCns;
    }
    final merged = mergeEvents(
      withCns.events,
      dbEvents,
      analyzedSource: perSource ? (computerId: computerId) : null,
    );
    return withCns.copyWith(events: merged);
  }
}

/// Key for per-source analysis. sourceId null = the primary source.
typedef DiveSourceKey = ({String diveId, String? sourceId});

/// Analysis computed from one data source's own samples -- the exact
/// series the chart draws, index for index. On multi-source dives EVERY
/// source is computed from its own bucket: `dive.profile` can be a merged
/// superset of the primary's samples (e.g. dives consolidated by older app
/// versions flagged both computers' rows primary), and index-pairing a
/// merged-length analysis against the primary's bucket stretches every
/// chart curve.
///
/// The primary's bucket is what [profileAnalysisProvider] analyses, so the
/// primary (by null, by its own id, or by a stale id) and single-source
/// dives delegate to it: one cached analysis, whichever key the chart, the
/// overlays and the safety review read it under, sharing its residual-CNS
/// recursion.
final sourceProfileAnalysisProvider = FutureProvider.autoDispose
    .family<ProfileAnalysis?, DiveSourceKey>((ref, key) async {
      retainDiveData(ref);
      try {
        final sources = await ref.watch(
          diveDataSourcesProvider(key.diveId).future,
        );
        // One source can never render per-source, so answer it without
        // reading the buckets at all: this is the common case, and
        // sourceProfilesProvider is a database round trip.
        if (sources.length < 2) {
          return await ref.watch(profileAnalysisProvider(key.diveId).future);
        }
        final profiles = await ref.watch(
          sourceProfilesProvider(key.diveId).future,
        );
        // Two or more sources is necessary but not sufficient, so gate on
        // usesPerSourceRendering, the same rule the chart picks its series
        // with. The sequential halves of a Combine are two sources that every
        // profile surface still draws as the merged dive.profile, because
        // drawing one half would hide the rest of the dive (#1451). A count
        // alone does not see that, and analysing one half while the chart
        // shows the whole dive pairs half-length curves with a full-length
        // series: they run out midway and the samples they do cover are the
        // wrong ones.
        if (!usesPerSourceRendering(sources, profiles.values)) {
          return await ref.watch(profileAnalysisProvider(key.diveId).future);
        }
        final primary = primaryDataSource(sources);
        // A stale id (the selection outliving its source row, e.g. right
        // after a split) resolves to the primary, exactly as
        // activeSourceProfileProvider resolves the chart's series, so the
        // analysis is never computed over a different series than the one
        // drawn (#543).
        final source =
            sources.where((s) => s.id == key.sourceId).firstOrNull ?? primary;
        final sourceProfile = profiles[source.id];
        // A source that owns no samples draws an empty chart.
        if (sourceProfile != null && sourceProfile.points.isEmpty) {
          return null;
        }
        // The primary's own samples are the dive-level analysis. A bucket
        // that is unavailable falls back to it too, rather than blanking the
        // panels.
        if (source.id == primary.id || sourceProfile == null) {
          return await ref.watch(profileAnalysisProvider(key.diveId).future);
        }
        final dive = await ref.watch(analysisDiveProvider(key.diveId).future);
        if (dive == null) return null;
        return await computeAnalysisForProfile(
          ref,
          dive,
          sourceProfile.points,
          computerId: sourceProfile.computerId,
          sourceId: sourceProfile.sourceId,
          // A secondary computer's own GFs; the dive row holds the primary's.
          decoSource: source.isPrimary ? null : source,
          perSource: true,
        );
      } catch (e, stackTrace) {
        _log.error(
          'Failed to analyze source ${key.sourceId} profile for dive: '
          '${key.diveId}',
          error: e,
          stackTrace: stackTrace,
        );
        return null;
      }
    });

/// Walks back from [diveId] to the nearest earlier dive [readPrevious] knows
/// something about, adding up the surface time on the way.
///
/// Only [diveId]'s own diver's dives count: another diver sharing the logbook
/// left nothing in this one's tissues (#3923), so their dives neither seed the
/// result nor cut the surface time short.
///
/// A dive it knows nothing about (null: no profile) says nothing about what
/// the dives before it left behind, so the walk carries on past it rather than
/// treat it as a full recovery. Only the time between dives counts: the
/// unknown dive's own time is not surface time, and its dose is unknown, so
/// the caller's result is a minimum whenever [unknownDiveAge] is set. That is
/// the surface time since the nearest dive the walk passed.
///
/// [known] is null when nothing is known inside [window] of surface time.
/// Every step moves to a dive that started earlier, and the window usually
/// ends the walk within a few dives. Throws when a query fails, so a failure
/// never reads as having no earlier dive.
Future<({T? known, Duration surfaceTime, Duration? unknownDiveAge})>
_lookBackPastUnknownDives<T extends Object>(
  Ref ref,
  String diveId, {
  required Duration window,
  required Future<T?> Function(String previousDiveId) readPrevious,
}) async {
  final repository = ref.watch(diveRepositoryProvider);
  var cursor = diveId;
  var surfaceTime = Duration.zero;
  Duration? unknownDiveAge;
  T? known;
  while (known == null) {
    final previousDive = await repository.getPreviousDiveTimes(cursor);
    if (previousDive == null) break;

    // Null despite a previous dive means its query failed and was logged.
    final interval = await repository.getSurfaceInterval(cursor);
    if (interval == null) throw StateError('No surface interval: $cursor');
    surfaceTime += interval;
    if (surfaceTime >= window) break;

    known = await readPrevious(previousDive.id);
    if (known == null) {
      unknownDiveAge ??= surfaceTime;
      cursor = previousDive.id;
    }
  }
  return (
    known: known,
    surfaceTime: surfaceTime,
    unknownDiveAge: unknownDiveAge,
  );
}

/// Computes residual CNS% from the previous dives using recursive lookback.
///
/// Fetches the nearest dive with a known CNS, gets its full profile analysis
/// (which itself recursively accounts for even earlier dives), then applies
/// exponential decay based on the surface time since.
///
/// [unknownDiveAge] is set when a dive inside the window has no known oxygen
/// exposure, or the lookback failed: the real load may be higher than [cns].
/// It carries down the chain with the load, so the mark expires with it: an
/// unknown dive stops mattering once the recovery window has passed, however
/// many dives have followed it.
Future<({double cns, Duration? unknownDiveAge})> _computeResidualCns(
  Ref ref,
  String diveId,
  AnalysisSettings inputs,
) async {
  try {
    final lookback = await _lookBackPastUnknownDives(
      ref,
      diveId,
      window: CnsTable.cnsRecoveryWindow,
      readPrevious: (previousDiveId) =>
          _knownCnsEnd(ref, previousDiveId, inputs),
    );
    final known = lookback.known;
    final carriedAge = known?.unknownDiveAge;
    final unknownDiveAge =
        lookback.unknownDiveAge ??
        (carriedAge == null ? null : carriedAge + lookback.surfaceTime);
    return (
      cns: known == null
          ? 0.0
          : CnsTable.cnsAfterSurfaceInterval(
              known.cnsEnd,
              lookback.surfaceTime.inMinutes,
            ),
      unknownDiveAge:
          unknownDiveAge != null && unknownDiveAge < CnsTable.cnsRecoveryWindow
          ? unknownDiveAge
          : null,
    );
  } catch (e, stackTrace) {
    _log.error(
      'Failed to calculate residual CNS for: $diveId',
      error: e,
      stackTrace: stackTrace,
    );
    return (cns: 0.0, unknownDiveAge: Duration.zero);
  }
}

/// The CNS% [diveId] ended on, or null when its oxygen exposure is unknown.
Future<({double cnsEnd, Duration? unknownDiveAge})?> _knownCnsEnd(
  Ref ref,
  String diveId,
  AnalysisSettings inputs,
) async {
  // Short-circuit: if the legend's CNS source is set to computer and the
  // dive has computer CNS, use its last CNS reading directly instead of
  // full analysis. The samples are fetched only when this branch is taken
  // (times-only lookup otherwise), and they are the series the dive's own
  // analysis replays: on a dive with several computers the merged samples
  // interleave every computer's CNS, so their last reading may be another
  // computer's (#2545).
  if (inputs.cnsSource == MetricDataSource.computer) {
    final series = await ref.container.awaitFuture(
      diveAnalysisSeriesProvider(diveId).future,
    );
    // No series means overlapping computers with no one recording to
    // analyse, and no analysis to fall back to below either, so the
    // residual would drop to zero. Take the highest of the computers' own
    // last readings instead: the conservative one, never a mix of two.
    final computerCnsEnd = series == null
        ? await _highestSourceCnsEnd(ref, diveId)
        : extractComputerCns(series.points)?.cnsEnd;
    if (computerCnsEnd != null) {
      return (cnsEnd: computerCnsEnd, unknownDiveAge: null);
    }
  }

  // Await (not watch) the dive's full analysis to avoid cascading Riverpod
  // invalidations. Each profileAnalysisProvider independently watches
  // settings, so a one-shot lookback is sufficient. Not ref.read: nothing
  // else may be listening to it, and an invalidation mid-load would then
  // strand this dive and every dive after it (#3807).
  final analysis = await ref.container.awaitFuture(
    profileAnalysisProvider(diveId).future,
  );
  if (analysis == null) return null;

  final exposure = analysis.o2Exposure;
  return (cnsEnd: exposure.cnsEnd, unknownDiveAge: exposure.cnsUnknownDiveAge);
}

/// The highest last computer CNS reading among [diveId]'s data sources, each
/// read from that source's own samples; null when none logged a CNS series.
Future<double?> _highestSourceCnsEnd(Ref ref, String diveId) async {
  final profiles = await ref.container.awaitFuture(
    sourceProfilesProvider(diveId).future,
  );
  double? highest;
  for (final profile in profiles.values) {
    final cnsEnd = extractComputerCns(profile.points)?.cnsEnd;
    if (cnsEnd != null && (highest == null || cnsEnd > highest)) {
      highest = cnsEnd;
    }
  }
  return highest;
}

/// Computes residual tissue compartment state from previous dives.
///
/// Mirrors the recursive CNS lookback pattern: fetches the full analysis of
/// the nearest dive with tissue data (which recursively accounts for even
/// earlier dives), extracts end-of-dive compartments, then applies Schreiner
/// off-gassing for the surface time since, at the surface
/// [DiveEnvironment.surfaceIntervalBetween] picks across every dive in that
/// time: [dive], the known dive, and any walked past to reach it.
///
/// Returns null if no earlier dive has tissue data within 48 hours of surface
/// time (tissues are effectively surface-saturated).
Future<List<TissueCompartment>?> _computeResidualTissueState(
  Ref ref,
  Dive dive,
  AnalysisSettings inputs,
) async {
  try {
    var surface = dive.environment;
    final lookback = await _lookBackPastUnknownDives<List<TissueCompartment>>(
      ref,
      dive.id,
      window: kResidualLookback,
      readPrevious: (previousDiveId) async {
        // One-shot await (not watch), as in [_knownCnsEnd].
        final previousAnalysis = await ref.container.awaitFuture(
          profileAnalysisProvider(previousDiveId).future,
        );
        // Loaded by that analysis. Read as a value, not awaited: a dive that
        // failed to load is an unknown dive to walk past, as the analysis
        // reports it, not a failed lookback. `value`, not `valueOrNull`, keeps
        // the dive through a reload.
        final previousDive = ref.container
            .read(analysisDiveProvider(previousDiveId))
            .value;
        if (previousDive != null) {
          surface = DiveEnvironment.surfaceIntervalBetween(
            previousDive.environment,
            surface,
          );
        }
        // Extract end-of-dive compartment state
        return previousAnalysis?.decoStatuses.lastOrNull?.compartments;
      },
    );
    final endOfDiveCompartments = lookback.known;
    if (endOfDiveCompartments == null) return null;

    // Apply Schreiner off-gassing for the surface time
    final algorithm = BuhlmannAlgorithm(
      gfLow: inputs.gfLowFraction,
      gfHigh: inputs.gfHighFraction,
      environment: surface,
    );
    algorithm.setCompartments(List.from(endOfDiveCompartments));
    algorithm.calculateSegment(
      depthMeters: 0,
      durationSeconds: lookback.surfaceTime.inSeconds,
      fN2: airN2Fraction,
      fHe: 0.0,
    );

    return algorithm.compartments;
  } catch (e, stackTrace) {
    _log.error(
      'Failed to calculate residual tissue state for: ${dive.id}',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

/// Computes cumulative OTU accrued earlier on the same calendar day, before
/// this dive started.
///
/// Non-recursive: queries the dive's own diver's dives around that day
/// (#3923), gets each earlier dive's profile analysis, and sums the OTU it
/// accrued between midnight and this dive's start. A dive that began the
/// evening before and crossed midnight contributes only its post-midnight
/// part (see [sumOtuInWindow]).
///
/// Returns 0.0 if no earlier dives exist on the same day.
Future<double> _computeResidualOtu(Ref ref, String diveId) async {
  try {
    final repository = ref.watch(diveRepositoryProvider);

    // Get current dive's date (times-only projection; WS2)
    final currentDive = await repository.getDiveTimes(diveId);
    if (currentDive == null) return 0.0;

    final diveDate = currentDive.effectiveEntryTime;
    final startOfDay = DateTime.utc(
      diveDate.year,
      diveDate.month,
      diveDate.day,
    );
    final endOfDay = startOfDay.add(const Duration(days: 1));

    final nearbyDives = await repository.getDiveTimesInRange(
      startOfDay.subtract(otuWindowLookback),
      endOfDay,
      diverId: currentDive.diverId,
    );

    // Only dives that began BEFORE this one count toward its residual.
    return await sumOtuInWindow(
      dives: withoutUndivedPlans(currentDive, nearbyDives).where(
        (dive) =>
            dive.id != diveId && dive.effectiveEntryTime.isBefore(diveDate),
      ),
      from: startOfDay,
      to: diveDate,
      // One-shot await (not watch), as in [_knownCnsEnd].
      analysisOf: (id) =>
          ref.container.awaitFuture(profileAnalysisProvider(id).future),
    );
  } catch (e, stackTrace) {
    _log.error(
      'Failed to calculate residual OTU for: $diveId',
      error: e,
      stackTrace: stackTrace,
    );
    return 0.0;
  }
}

/// Provider that exposes the residual CNS% for a dive.
///
/// This is a convenience provider for synchronous consumers (like
/// [diveProfileAnalysisProvider]) that need the residual CNS value.
/// It derives the value from [profileAnalysisProvider]'s computed cnsStart.
final residualCnsProvider = FutureProvider.autoDispose.family<double, String>((
  ref,
  diveId,
) async {
  retainDiveData(ref);
  final analysis = await ref.watch(profileAnalysisProvider(diveId).future);
  return analysis?.o2Exposure.cnsStart ?? 0.0;
});

/// Provider that exposes the residual tissue compartment state for a dive.
///
/// Convenience provider for synchronous consumers (like
/// [diveProfileAnalysisProvider]) that need pre-loaded tissue compartments.
final residualTissueStateProvider = FutureProvider.autoDispose
    .family<List<TissueCompartment>?, String>((ref, diveId) async {
      retainDiveData(ref);
      // Reads earlier dives' analyses once, so it goes stale when any of them
      // changes. The tick its neighbour residualCnsProvider inherits from
      // profileAnalysisProvider keeps the three in step for Compare.
      ref.invalidateSelfWhen(
        ref.watch(diveRepositoryProvider).watchAnalysisInputChanges(),
      );
      await awaitCurrentDiverSettings(ref);
      final dive = await ref.watch(analysisDiveProvider(diveId).future);
      if (dive == null) return null;
      return _computeResidualTissueState(
        ref,
        dive,
        ref.watch(analysisSettingsProvider),
      );
    });

/// Provider that exposes the residual OTU from earlier same-day dives.
///
/// Convenience provider for synchronous consumers (like
/// [diveProfileAnalysisProvider]) that need cumulative OTU.
final residualOtuProvider = FutureProvider.family<double, String>((
  ref,
  diveId,
) async {
  // As in [residualTissueStateProvider].
  ref.invalidateSelfWhen(
    ref.watch(diveRepositoryProvider).watchAnalysisInputChanges(),
  );
  return _computeResidualOtu(ref, diveId);
});

/// OTU over the run of consecutive diving days that ends with a dive, the
/// figure REPEX limits (#5215).
///
/// Counts the dive's own diver's dives (#3923) at or before it: a dive later
/// the same day must not show up as this dive's prior exposure (issue #407).
/// A plan a logged dive never followed is excluded too (issue #3924, see
/// [withoutUndivedPlans]).
final otuRunProvider = FutureProvider.family<OtuRun, String>((
  ref,
  diveId,
) async {
  final repository = ref.watch(diveRepositoryProvider);
  // Sums OTU across every dive in the run, so it goes stale when ANY of them
  // is added or removed, not just this one (issue #974).
  ref.invalidateSelfWhen(repository.watchDivesChanges());
  try {
    final currentDive = await repository.getDiveTimes(diveId);
    if (currentDive == null) return const OtuRun.singleDay(0);

    final diveDate = currentDive.effectiveEntryTime;
    final currentEnd = currentDive.effectiveExitTime;
    final endOfDay = DateTime.utc(
      diveDate.year,
      diveDate.month,
      diveDate.day,
    ).add(const Duration(days: 1));

    final runDives = await repository.getDiveTimesInRange(
      otuRunQueryStart(diveDate),
      endOfDay,
      diverId: currentDive.diverId,
    );
    final counted = withoutUndivedPlans(currentDive, runDives).where(
      (dive) => dive.id == diveId || !dive.effectiveEntryTime.isAfter(diveDate),
    );

    // The dive counts whole on the day it started, so its own Daily row
    // reads the earlier dives that day plus this one, as on its card.
    return await sumOtuRun(
      dives: counted,
      lastDay: diveDate,
      to: currentEnd.isAfter(endOfDay) ? currentEnd : endOfDay,
      // One-shot await (not watch), as in [_knownCnsEnd].
      analysisOf: (id) =>
          ref.container.awaitFuture(profileAnalysisProvider(id).future),
    );
  } catch (e, stackTrace) {
    // Reported, not read as a fresh diver: the card falls back to the dive's
    // own day and a planner follow to its logged dives.
    _log.error(
      'Failed to calculate the OTU run for: $diveId',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
});

/// Provider for profile analysis using a Dive object directly.
///
/// Note: This synchronous provider always uses [MetricDataSource.computer]
/// for all four metrics (NDL, ceiling, TTS, CNS) when data is present.
/// It does not read per-metric source preferences from the legend state.
/// Use [profileAnalysisProvider] (by diveId) for preference-aware handling.
final diveProfileAnalysisProvider = Provider.autoDispose
    .family<ProfileAnalysis?, Dive>((ref, dive) {
      retainDiveData(ref);
      if (dive.profile.isEmpty) {
        return null;
      }

      try {
        if (dive.isGauge) {
          // Gauge dives log depth+time only: no gas or decompression. Use the
          // user-configured analysis service (ascent-rate thresholds) but skip the
          // gas/GF/residual work; return a profile-only analysis.
          return ref
              .watch(profileAnalysisServiceProvider)
              .analyze(
                diveId: dive.id,
                depths: dive.profile.map((p) => p.depth).toList(),
                timestamps: dive.profile.map((p) => p.timestamp).toList(),
                diveMode: DiveMode.gauge,
              );
        }
        // Use dive-specific GF if the dive computer provided them,
        // otherwise fall back to user settings
        if (dive.gradientFactorLow != null && dive.gradientFactorHigh != null) {
          _log.debug(
            'Using dive-specific GF ${dive.gradientFactorLow}/'
            '${dive.gradientFactorHigh} for dive ${dive.id}',
          );
        }
        final environment = dive.environment;
        final service = _resolveAnalysisService(
          ref,
          dive.gradientFactorLow,
          dive.gradientFactorHigh,
          environment: environment,
          recordedAlgorithm: dive.decoAlgorithm,
        );

        // Extract profile data
        final depths = dive.profile.map((p) => p.depth).toList();
        final timestamps = dive.profile.map((p) => p.timestamp).toList();
        // Get gas mix from the first breathing cylinder (issue #4243)
        double o2Fraction = 0.21; // Default to air
        double heFraction = 0.0;
        if (dive.breathingTanks case [final primaryTank, ...]) {
          o2Fraction = primaryTank.gasMix.o2 / 100.0;
          heFraction = primaryTank.gasMix.he / 100.0;
        }

        // Get residual CNS from previous dive (0.0 while loading or if unavailable)
        final startCns =
            ref.watch(residualCnsProvider(dive.id)).valueOrNull ?? 0.0;

        // Get residual tissue state from previous dives (null while loading)
        final startCompartments = ref
            .watch(residualTissueStateProvider(dive.id))
            .valueOrNull;

        // Get cumulative OTU from earlier same-day dives (0.0 while loading)
        final startOtu =
            ref.watch(residualOtuProvider(dive.id)).valueOrNull ?? 0.0;

        // Resolve rebreather loop ppO2 once and reuse it for both the analysis
        // (CNS/OTU) and the display overlay so the two always agree.
        final rebreatherPpO2 = dive.diveMode == DiveMode.oc
            ? null
            : resolveRebreatherPpO2(
                dive.profile,
                measuredOnly: dive.diveMode == DiveMode.scr,
              );

        final gasSegments = buildRebreatherProfileGasSegments(
          dive,
          profile: dive.profile,
          rebreatherPpO2: rebreatherPpO2,
        );

        final ascentGases = dive.diveMode == DiveMode.oc
            ? buildAvailableGases(
                dive,
                maxPpO2: ref.watch(ppO2MaxDecoProvider),
                gasSet: ref.watch(ascentGasSetProvider),
                environment: environment,
              )
            : null;
        final ascentGasPlan = ascentGases != null && ascentGases.isNotEmpty
            ? OptimalOcAscentGas(
                gases: ascentGases,
                maxPpO2: ref.watch(ppO2MaxDecoProvider),
              )
            : null;

        final analysis = service.analyze(
          diveId: dive.id,
          depths: depths,
          timestamps: timestamps,
          o2Fraction: o2Fraction,
          heFraction: heFraction,
          startCns: startCns,
          startCompartments: startCompartments,
          startOtu: startOtu,
          pressures: null,
          // CCR/SCR parameters
          diveMode: dive.diveMode,
          setpointHigh: dive.setpointHigh,
          setpointLow: dive.setpointLow,
          scrInjectionRate: dive.scrInjectionRate,
          scrSupplyO2Percent: dive.diluentGas?.o2,
          scrVo2: dive.assumedVo2 ?? 1.3,
          gasSegments: gasSegments,
          ascentGasPlan: ascentGasPlan,
          rebreatherPpO2Curve: rebreatherPpO2?.curve,
        );

        // Overlay computer-reported deco data where available
        final (overlaid, _) = overlayComputerDecoData(
          analysis,
          dive.profile,
          ndlSource: MetricDataSource.computer,
          ceilingSource: MetricDataSource.computer,
          ttsSource: MetricDataSource.computer,
          cnsSource: MetricDataSource.computer,
          decoStopSource: MetricDataSource.computer,
          gtrSource: MetricDataSource.computer,
          rebreatherPpO2: rebreatherPpO2,
          measuredPpO2Only: dive.diveMode == DiveMode.scr,
        );
        return overlaid;
      } catch (e, stackTrace) {
        _log.error(
          'Failed to analyze profile for dive: ${dive.id}',
          error: e,
          stackTrace: stackTrace,
        );
        return null;
      }
    });
