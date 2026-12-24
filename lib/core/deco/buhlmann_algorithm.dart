import 'dart:math' as math;

import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/ascent/ccr_loop_ascent_gas.dart';
import 'package:submersion/core/deco/ascent/loop_ascent_gas.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/deco/schedule_policy.dart';

/// Bühlmann ZH-L16C decompression algorithm implementation.
///
/// This class implements the Bühlmann ZH-L16C decompression model with
/// gradient factors for added conservatism. It calculates:
/// - Tissue loading for all 16 compartments
/// - No-Decompression Limit (NDL)
/// - Decompression ceiling
/// - Time To Surface (TTS)
/// - Decompression stop schedule
class BuhlmannAlgorithm {
  /// Gradient Factor Low (0.0-1.0)
  final double gfLow;

  /// Gradient Factor High (0.0-1.0)
  final double gfHigh;

  /// Last stop depth in meters (typically 3 or 6)
  final double lastStopDepth;

  /// Deco stop depth increment in meters (typically 3)
  final double stopIncrement;

  /// Ascent rate in meters per minute
  final double ascentRate;

  /// Physical environment (surface pressure, water density).
  final DiveEnvironment environment;

  /// Current tissue compartments state
  List<TissueCompartment> _compartments;

  /// Deepest GF-low ceiling (metres) reached so far this dive -- the fixed
  /// anchor for gradient-factor interpolation, mirroring Subsurface's
  /// `gf_low_pressure_this_dive`. It is a running maximum, never re-derived from
  /// the current (off-gassing) tissue state, so shallow stops interpolate toward
  /// GF-high instead of collapsing to GF-low.
  double _gfLowCeilingAnchor = 0.0;

  BuhlmannAlgorithm({
    this.gfLow = 0.30,
    this.gfHigh = 0.70,
    this.lastStopDepth = 3.0,
    this.stopIncrement = 3.0,
    this.ascentRate = 9.0,
    this.environment = DiveEnvironment.standard,
  }) : _compartments = _createSurfaceSaturatedCompartments(environment);

  /// Get current compartments state (read-only copy).
  List<TissueCompartment> get compartments => List.unmodifiable(_compartments);

  /// A new engine with this one's configuration and surface-saturated
  /// tissues, for read-only replays that must decompress exactly like this
  /// engine without disturbing its state.
  BuhlmannAlgorithm withSameConfig() => BuhlmannAlgorithm(
    gfLow: gfLow,
    gfHigh: gfHigh,
    lastStopDepth: lastStopDepth,
    stopIncrement: stopIncrement,
    ascentRate: ascentRate,
    environment: environment,
  );

  /// Create compartments saturated at surface.
  static List<TissueCompartment> _createSurfaceSaturatedCompartments(
    DiveEnvironment environment,
  ) {
    final compartments = <TissueCompartment>[];

    // Surface N2 tension = inspired N2 at the site's surface pressure.
    final surfaceN2 = calculateInspiredN2(
      environment.surfacePressureBar,
      airN2Fraction,
    );

    for (int i = 0; i < zhl16CompartmentCount; i++) {
      compartments.add(
        TissueCompartment(
          compartmentNumber: i + 1,
          halfTimeN2: zhl16cN2HalfTimes[i],
          halfTimeHe: zhl16cHeHalfTimes[i],
          mValueAN2: zhl16cN2A[i],
          mValueBN2: zhl16cN2B[i],
          mValueAHe: zhl16cHeA[i],
          mValueBHe: zhl16cHeB[i],
          currentPN2: surfaceN2,
          currentPHe: 0.0,
        ),
      );
    }

    return compartments;
  }

  /// Reset compartments to surface-saturated state.
  void reset() {
    _compartments = _createSurfaceSaturatedCompartments(environment);
    _gfLowCeilingAnchor = 0.0;
  }

  /// Set compartments to a specific state (for loading from saved data).
  ///
  /// Treats [compartments] as the start of a new dive: the GF-low anchor is
  /// re-derived from that loading via [deriveGfAnchorFromLoading].
  void setCompartments(List<TissueCompartment> compartments) {
    if (compartments.length == zhl16CompartmentCount) {
      _compartments = List.from(compartments);
      deriveGfAnchorFromLoading();
    }
  }

  /// Re-derive the GF-low anchor from the current loading, discarding any
  /// previously recorded maximum.
  ///
  /// Only for starting a new dive from a seeded state, once that state is
  /// final -- notably after off-gassing a surface interval, so the anchor
  /// reflects the loading the dive actually begins with rather than the prior
  /// dive's. Never call this mid-dive: within a dive the anchor is deliberately
  /// a running maximum (see [_gfLowCeilingAnchor]), and resetting it would
  /// collapse shallow stops toward GF-low.
  void deriveGfAnchorFromLoading() {
    _gfLowCeilingAnchor = 0.0;
    _updateGfAnchor();
  }

  /// Deepest GF-low ceiling reached so far this dive (meters).
  double get gfLowCeilingAnchor => _gfLowCeilingAnchor;

  /// Restore a previously captured tissue state (compartments + GF anchor).
  /// Unlike [setCompartments], this does NOT re-derive the anchor: pass the
  /// anchor captured alongside the compartments so mid-dive state (e.g. the
  /// DecoModel facade) round-trips exactly.
  void restoreState(
    List<TissueCompartment> compartments, {
    double gfLowCeilingAnchor = 0.0,
  }) {
    if (compartments.length == zhl16CompartmentCount) {
      _compartments = List.from(compartments);
      _gfLowCeilingAnchor = gfLowCeilingAnchor;
    }
  }

  /// Calculate tissue loading for a time segment at constant depth.
  ///
  /// Uses the Schreiner equation for exponential gas loading/unloading.
  /// [depthMeters] is the depth in meters.
  /// [durationSeconds] is time at depth in seconds.
  /// [fN2] is nitrogen fraction (0.0-1.0).
  /// [fHe] is helium fraction (0.0-1.0).
  void calculateSegment({
    required double depthMeters,
    required int durationSeconds,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
    BreathingConfig? breathing,
  }) {
    final (inspiredN2, inspiredHe) = _inspiredInert(
      environment.pressureAtDepth(depthMeters),
      fN2: fN2,
      fHe: fHe,
      breathing: breathing,
    );
    final durationMinutes = durationSeconds / 60.0;

    final newCompartments = <TissueCompartment>[];

    for (final comp in _compartments) {
      // Calculate new N2 tension using Schreiner equation
      final newN2 = _schreinerEquation(
        comp.currentPN2,
        inspiredN2,
        durationMinutes,
        comp.halfTimeN2,
      );

      // Calculate new He tension
      final newHe = _schreinerEquation(
        comp.currentPHe,
        inspiredHe,
        durationMinutes,
        comp.halfTimeHe,
      );

      newCompartments.add(comp.copyWith(currentPN2: newN2, currentPHe: newHe));
    }

    _compartments = newCompartments;
    _updateGfAnchor();
  }

  /// Inspired (N2, He) partial pressures at [ambientPressure]: from
  /// [breathing] when given (a rebreather loop), else open circuit on
  /// [fN2]/[fHe].
  static (double, double) _inspiredInert(
    double ambientPressure, {
    required double fN2,
    required double fHe,
    BreathingConfig? breathing,
  }) {
    if (breathing != null) {
      final inspired = breathing.inspiredAt(ambientPressure);
      return (inspired.pN2, inspired.pHe);
    }
    return (
      calculateInspiredN2(ambientPressure, fN2),
      calculateInspiredHe(ambientPressure, fHe),
    );
  }

  /// Grow the GF-low anchor to the current deepest GF-low ceiling. Runs after
  /// every loading step so it records the dive's deepest stop; it only ever
  /// increases. Simulated look-ahead (NDL, deco schedule) saves/restores it so
  /// their transient loading cannot pollute it.
  void _updateGfAnchor() {
    double ceiling = 0;
    for (final comp in _compartments) {
      final c = _ceilingMetersFor(comp, gfLow);
      if (c > ceiling) ceiling = c;
    }
    if (ceiling > _gfLowCeilingAnchor) _gfLowCeilingAnchor = ceiling;
  }

  /// Compartment ceiling in meters under this algorithm's environment.
  double _ceilingMetersFor(TissueCompartment comp, double gf) {
    final meters = environment.depthAtPressure(comp.ceilingPressureBar(gf: gf));
    return meters < 0 ? 0 : meters;
  }

  /// Schreiner equation for gas loading/unloading.
  ///
  /// P(t) = P_inspired + (P_initial - P_inspired) * e^(-k*t)
  /// where k = ln(2) / half_time
  double _schreinerEquation(
    double initialPressure,
    double inspiredPressure,
    double timeMinutes,
    double halfTimeMinutes,
  ) {
    final k = math.log(2) / halfTimeMinutes;
    return inspiredPressure +
        (initialPressure - inspiredPressure) * math.exp(-k * timeMinutes);
  }

  /// Deepest compartment ceiling in meters at a single gradient factor.
  double _ceilingAtGf(double gf) {
    double maxCeiling = 0;
    for (final comp in _compartments) {
      final ceiling = _ceilingMetersFor(comp, gf);
      if (ceiling > maxCeiling) maxCeiling = ceiling;
    }
    return maxCeiling;
  }

  /// Iterations allowed when solving for the GF ceiling. Each step roughly
  /// halves the residual, so single-centimetre agreement is reached in a
  /// handful; the cap only bounds pathological input.
  static const int _ceilingSolveIterations = 24;

  /// Agreement required between successive ceiling estimates, in meters.
  /// One millimetre is far below anything displayed or compared against a
  /// 3 m stop grid.
  static const double _ceilingSolveToleranceMeters = 0.001;

  /// The current decompression ceiling in meters (0 = clear to the surface
  /// at GF-high).
  ///
  /// The gradient factor is a function of depth - GF-low at the dive's
  /// deepest ceiling, GF-high at the surface - so the ceiling is the depth
  /// at which the tissues are tolerated *under the gradient factor that
  /// applies at that same depth*. That is a fixed point, and it is what makes
  /// the ceiling a property of the tissue state alone rather than of wherever
  /// the diver happens to be floating.
  ///
  /// It used to evaluate the GF at the diver's current depth, which reported
  /// the GF-low ceiling for anyone deeper than the anchor. That number is not
  /// a ceiling the diver has to respect: it is the tolerance at a gradient
  /// factor that only applies far shallower. The consequence was a ceiling
  /// that contradicted the schedule computed from the same tissues - a plan
  /// showing a 4.2 m ceiling whose only stop was at 3 m - because the trial
  /// ascent in [_calculateStopTime] evaluated its GF at the shallower target
  /// depth and so cleared stops the displayed ceiling said were needed.
  ///
  /// [_ceilingAtGf] is monotonically shallower as the GF rises, and
  /// [_interpolateGf] rises as the depth shallows, so iterating from the
  /// GF-low ceiling (the deepest the answer can be) descends monotonically
  /// onto the fixed point.
  double calculateCeiling() {
    var ceiling = _ceilingAtGf(gfLow);
    if (ceiling <= 0) return 0;

    // No anchor yet means no ceiling has ever been owed, so the GF is
    // GF-high everywhere; there is nothing to interpolate between.
    if (_gfLowCeilingAnchor <= 0) return _ceilingAtGf(gfHigh);

    for (var i = 0; i < _ceilingSolveIterations; i++) {
      final next = _ceilingAtGf(_interpolateGf(ceiling));
      final converged = (next - ceiling).abs() < _ceilingSolveToleranceMeters;
      ceiling = next;
      if (converged) break;
    }
    return ceiling;
  }

  /// Interpolate the gradient factor that applies at [depthMeters].
  ///
  /// GF-low at the first stop depth, rising linearly to GF-high at the
  /// surface.
  double _interpolateGf(double depthMeters) {
    if (depthMeters <= 0) return gfHigh;

    // Anchor GF-low at the dive's deepest ceiling, fixed for the whole ascent
    // (Subsurface's gf_low_pressure_this_dive), not the current stop.
    final anchorDepth = _gfLowCeilingAnchor;
    if (anchorDepth <= 0) return gfHigh;

    if (depthMeters >= anchorDepth) return gfLow;

    // Linear interpolation from GF-low at the anchor to GF-high at the surface.
    final ratio = depthMeters / anchorDepth;
    return gfHigh - (gfHigh - gfLow) * ratio;
  }

  /// Ceiling in meters using GF-high alone: the surface target.
  ///
  /// Answers "may the diver ascend directly to the surface?" - zero means
  /// yes. This is the correct GF for deciding whether decompression is owed
  /// at all, which is a different question from [calculateCeiling]'s "how
  /// shallow may the diver go right now". A dive can be mid-ascent with a
  /// real GF ceiling and still owe nothing at the surface.
  double surfaceTargetCeiling() => _ceilingAtGf(gfHigh);

  /// Calculate No-Decompression Limit (NDL) at current depth.
  ///
  /// [depthMeters] is the depth to calculate NDL for.
  /// [fN2] is nitrogen fraction (default air).
  /// [fHe] is helium fraction (default 0).
  /// [maxNdl] is maximum NDL to return in seconds (default 999 minutes).
  /// Returns NDL in seconds, or -1 if already in deco obligation.
  int calculateNdl({
    required double depthMeters,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
    int maxNdl = 999 * 60,
    BreathingConfig? breathing,
  }) {
    // Check if already in deco using GF High (surface target).
    // NDL is about whether we can ascend directly to the surface.
    if (surfaceTargetCeiling() > 0) {
      return -1;
    }

    // Binary search for NDL
    int low = 0;
    int high = maxNdl;

    // Create a copy of current compartments for simulation
    final savedCompartments = List<TissueCompartment>.from(_compartments);
    final savedAnchor = _gfLowCeilingAnchor;

    while (high - low > 1) {
      final mid = (low + high) ~/ 2;

      // Reset to saved state
      _compartments = List<TissueCompartment>.from(savedCompartments);

      // Simulate staying at depth for 'mid' seconds
      calculateSegment(
        depthMeters: depthMeters,
        durationSeconds: mid,
        fN2: fN2,
        fHe: fHe,
        breathing: breathing,
      );

      // Check if this creates a deco obligation using GF High
      if (surfaceTargetCeiling() > 0) {
        high = mid;
      } else {
        low = mid;
      }
    }

    // Restore original compartments and anchor.
    _compartments = savedCompartments;
    _gfLowCeilingAnchor = savedAnchor;

    return low;
  }

  /// The policy to use when a caller passes none: this algorithm's own stop
  /// grid and ascent rate, with a single rate everywhere (SchedulePolicy
  /// defaults the deco and final rates to it). Only the planner configures
  /// the three rates separately, so every other consumer keeps its previous
  /// behaviour.
  SchedulePolicy _defaultPolicy() => SchedulePolicy(
    stopIncrement: stopIncrement,
    lastStopDepth: lastStopDepth,
    ascentRate: ascentRate,
  );

  /// Calculate complete decompression schedule.
  ///
  /// [currentDepth] is starting depth in meters.
  /// [fN2] is nitrogen fraction for ascent gas.
  /// [fHe] is helium fraction for ascent gas.
  /// [ascentGas] optional multi-gas plan; omit for single-gas behavior.
  /// Returns list of [DecoStop] required.
  /// [clockStartSeconds] is the dive's runtime when the ascent starts: a
  /// snapped stop ends on a whole minute of the dive, not of the ascent
  /// (#5160).
  List<DecoStop> calculateDecoSchedule({
    required double currentDepth,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
    AscentGasPlan? ascentGas,
    SchedulePolicy? policy,
    int clockStartSeconds = 0,
  }) {
    final plan = ascentGas ?? FixedAscentGas(fN2: fN2, fHe: fHe);
    final p = policy ?? _defaultPolicy();
    final stops = <DecoStop>[];

    final savedCompartments = List<TissueCompartment>.from(_compartments);
    final savedAnchor = _gfLowCeilingAnchor;

    // A loop's own gas bookkeeping (LoopAscentGas.gasForDepth) is a
    // continuously pAlv-normalized fraction for the tissue simulation, not
    // the gas the diver actually feeds the loop. That fraction drifts with
    // every depth change even on a single diluent or supply gas the whole
    // ascent, which made [switched] fire at nearly every stop and floor every
    // one of them to [SchedulePolicy.gasSwitchStopSeconds] as if the diver
    // had genuinely switched cylinders there (#3225). Real gas switches (an
    // OC plan's ascent, and a bailout schedule's own OptimalOcAscentGas) are
    // unaffected: only a loop's own drift is excluded.
    final isLoop = plan is LoopAscentGas;

    final double ceiling = calculateCeiling();
    // The deco walk starts at the grid level at or below the ceiling, but
    // never shallower than the last stop, which is where a diver who owes
    // anything at all has chosen to hold. 0 when nothing is owed. A switch
    // stop held deeper can move it down (see the end of the walk below).
    double decoStart = ceiling > 0
        ? math.max(
            (ceiling / p.stopIncrement).ceil() * p.stopIncrement,
            p.lastStopDepth,
          )
        : 0.0;

    // Gas switches the deco walk would never reach: deeper than its first
    // level, or on a dive that owes nothing at all. Each is held at its own
    // level when a switch stop is configured (issue #4160), instead of
    // flooring whichever deco stop happens to come next.
    final switchLevels = p.gasSwitchStopSeconds > 0 && !isLoop
        ? _switchLevelsDeeperThan(decoStart, currentDepth, plan, p)
        : const <double>[];

    if (decoStart <= 0 && switchLevels.isEmpty) {
      _compartments = savedCompartments;
      _gfLowCeilingAnchor = savedAnchor;
      return stops; // No deco required
    }

    // The level after [depth]: the next pending switch level, then the deco
    // walk's first level, then the stop grid. A switch level at or above
    // [decoStart] is on the grid the deco walk visits anyway.
    double nextLevelAfter(double depth) {
      for (final level in switchLevels) {
        if (level < depth - _levelEpsilon &&
            level > decoStart + _levelEpsilon) {
          return level;
        }
      }
      if (depth > decoStart + _levelEpsilon) return decoStart;
      return decoStart > 0 ? _nextLevel(depth, p) : 0.0;
    }

    double currentStopDepth = switchLevels.isNotEmpty
        ? switchLevels.first
        : decoStart;

    // Travel to first stop may cross a gas MOD: _simulateAscent splits it.
    _simulateAscent(currentDepth, currentStopDepth, plan, p);

    // The ascent clock, counted the way its consumers count it: calculateTts
    // and the planner both time the legs between the stops they are HANDED
    // (SchedulePolicy.ascentTravelSeconds), so a grid level that clears on
    // arrival contributes no leg of its own and no rate change of its own.
    // The whole-minute snap has to run on that same clock, or the rows it
    // exists to line up land on odd seconds anyway.
    //
    // [clockPhase] is the single source of truth for which ascent rate is in
    // force, so the tissue simulation below reads it too. A diver who has not
    // stopped yet is still on the working ascent off the bottom, however many
    // grid levels they have passed through: loading those legs at the
    // between-stops rate made the tissues fly an ascent minutes longer than
    // the one the schedule printed. A stop held only to switch gas does not
    // end the working ascent either (AscentPhase.afterStop).
    var clockSeconds = 0;
    var clockDepth = currentDepth;
    var clockPhase = AscentPhase.toFirstStop;

    AscentGas previousGas = plan.gasForDepth(currentDepth);
    while (currentStopDepth > 0) {
      final stopGas = plan.gasForDepth(currentStopDepth);
      final switched =
          !isLoop &&
          (stopGas.fN2 != previousGas.fN2 || stopGas.fHe != previousGas.fHe);
      // A switch level the deco walk would not have visited: anything held
      // there is held for the switch alone.
      final onDecoWalk =
          decoStart > 0 && currentStopDepth <= decoStart + _levelEpsilon;

      final arrivalSeconds =
          clockSeconds +
          p.ascentSeconds(
            fromDepth: clockDepth,
            toDepth: currentStopDepth,
            phase: clockPhase,
          );
      // Snapping, the search tests the clearance at whole minutes of the
      // dive clock, the first one after the arrival and every minute after
      // it, as Subsurface's wait_until() does: one rounding, so a stop is
      // never a minute or more over the model (#5929).
      final decoSeconds = _calculateStopTime(
        currentStopDepth,
        plan,
        p,
        clockPhase,
        firstStepSeconds: p.snapStopsToWholeMinutes
            ? 60 - (clockStartSeconds + arrivalSeconds) % 60
            : 60,
      );
      int stopTime = decoSeconds;
      if (switched && p.gasSwitchStopSeconds > 0) {
        stopTime = math.max(stopTime, p.gasSwitchStopSeconds);
      }
      final heldForSwitch = decoSeconds == 0 && stopTime > 0;
      // A minimum never turns a level the deco walk does not visit into a
      // stop, but it does lengthen a switch stop held there anyway.
      final minStopSeconds = p.minStopSecondsByDepth[currentStopDepth.round()];
      if (minStopSeconds != null &&
          minStopSeconds > 0 &&
          (onDecoWalk || stopTime > 0)) {
        stopTime = math.max(stopTime, minStopSeconds);
      }
      // Held for the switch alone only when nothing is owed here and the
      // switch time, not a longer stop minimum the diver set, is what sets
      // its length.
      final gasSwitchOnly = heldForSwitch && stopTime == p.gasSwitchStopSeconds;
      if (p.snapStopsToWholeMinutes && stopTime > 0 && !gasSwitchOnly) {
        // A decompression stop already ends on a whole minute of the dive
        // clock, its search having tested only those. A stop lengthened past
        // it, by a stop minimum or a gas switch, is not, so it absorbs the
        // odd seconds here. Only a stop that is actually held snaps: a level
        // cleared on arrival is not a stop, and a switch stop is held for
        // exactly as long as the diver asked, the next deco stop absorbing
        // its odd seconds instead.
        stopTime +=
            (60 - (clockStartSeconds + arrivalSeconds + stopTime) % 60) % 60;
      }

      if (stopTime > 0) {
        stops.add(
          DecoStop(
            depthMeters: currentStopDepth,
            durationSeconds: stopTime,
            isDeepStop: currentStopDepth > 9 && !gasSwitchOnly,
            // Derived from the FINAL stop time (a gas-switch minimum may extend
            // it past the natural clearance) using the same gas sequence
            // _loadStopMinutes applies, so the annotation cannot diverge from
            // the break gas actually loaded onto the tissues.
            airBreakSeconds: _breakSecondsForStop(
              currentStopDepth,
              stopTime,
              plan,
              p,
            ),
            isGasSwitchOnly: gasSwitchOnly,
          ),
        );

        _loadStopMinutes(currentStopDepth, stopTime, plan, p);

        clockSeconds = arrivalSeconds + stopTime;
        clockDepth = currentStopDepth;
        clockPhase = clockPhase.afterStop(gasSwitchOnly: gasSwitchOnly);
      }
      previousGas = stopGas;

      var nextStop = nextLevelAfter(currentStopDepth);
      final gridNext = _nextLevel(currentStopDepth, p);
      // From a switch level the walk skips the grid levels down to the next
      // switch, the first deco stop or the surface. The stop time above only
      // asked about the next grid level, so check the leg actually flown,
      // after the switch hold. Should it not clear (a switch onto more helium
      // can raise the ceiling), the deco walk starts at the next grid level
      // instead of leaving the diver above their ceiling.
      if (nextStop < gridNext - _levelEpsilon &&
          !_trialAscentClears(
            currentStopDepth,
            nextStop,
            plan,
            p,
            clockPhase,
          )) {
        decoStart = gridNext;
        nextStop = gridNext;
      }
      if (nextStop > 0) {
        _simulateAscent(currentStopDepth, nextStop, plan, p, phase: clockPhase);
      }
      currentStopDepth = nextStop;
    }

    // Restore original compartments and anchor.
    _compartments = savedCompartments;
    _gfLowCeilingAnchor = savedAnchor;

    return stops;
  }

  /// Slack when comparing stop levels, which are built by repeated
  /// arithmetic on the stop increment.
  static const double _levelEpsilon = 1e-9;

  /// The stop level a gas switched to at [switchDepth] is first breathed at:
  /// the deepest level of the stop grid at or above it, the last stop
  /// counting as a level. Null for a switch shallower than the last stop,
  /// where there is no level left to hold it at.
  ///
  /// A switch depth is the gas's MOD in the plan's water, rarely a whole
  /// stop: EAN50 at 1.6 bar is 21.86 m in seawater. A diver switches on the
  /// way through it and holds the switch at the next stop up, 21 m, the same
  /// level the schedule's grid and its table are read at.
  double? _switchLevel(double switchDepth, SchedulePolicy p) {
    if (switchDepth < p.lastStopDepth - _levelEpsilon) return null;
    final grid =
        ((switchDepth + _levelEpsilon) / p.stopIncrement).floor() *
        p.stopIncrement;
    return math.max(grid, p.lastStopDepth);
  }

  /// The levels, deepest first, of every gas switch on an ascent from
  /// [currentDepth] that is held deeper than [decoStart], the first level the
  /// deco walk visits (0 when nothing is owed, so every switch counts).
  /// Switches at or above [decoStart] fall on levels the deco walk visits
  /// itself.
  List<double> _switchLevelsDeeperThan(
    double decoStart,
    double currentDepth,
    AscentGasPlan plan,
    SchedulePolicy p,
  ) {
    final levels = <double>{};
    for (final switchDepth in plan.switchDepthsBetween(currentDepth, 0)) {
      final level = _switchLevel(switchDepth, p);
      if (level != null && level > decoStart + _levelEpsilon) {
        levels.add(level);
      }
    }
    return levels.toList()..sort((a, b) => b.compareTo(a));
  }

  /// The level the diver goes to after [stopDepth]: the next grid stop, the
  /// last stop when the grid would step past it, or the surface (0) from the
  /// last stop itself.
  ///
  /// The last stop need not sit on the grid. A diver who holds their final
  /// stop at 4 or 5 m gets the 3 m grid down to 6 m and then that depth, so
  /// the stop increment and the last stop are independent choices.
  double _nextLevel(double stopDepth, SchedulePolicy p) {
    if (stopDepth <= p.lastStopDepth) return 0;
    return math.max(stopDepth - p.stopIncrement, p.lastStopDepth);
  }

  /// Gas to breathe during minute [minuteIndex] of a stop at [stopDepth]:
  /// the plan's stop gas, interrupted by air breaks per policy when the
  /// stop gas is effectively pure O2 and the plan offers a break gas.
  AscentGas _gasForStopMinute(
    double stopDepth,
    int minuteIndex,
    AscentGasPlan plan,
    SchedulePolicy policy,
  ) {
    final primary = plan.gasForDepth(stopDepth);
    final breaks = policy.airBreaks;
    final isPureO2 = (primary.fN2 + primary.fHe) < 0.01;
    if (breaks == null || !isPureO2) return primary;
    final breakGas = plan.breakGasForDepth(stopDepth);
    if (breakGas == null) return primary;
    final cycle = breaks.o2Seconds + breaks.breakSeconds;
    final posInCycle = (minuteIndex * 60) % cycle;
    return posInCycle < breaks.o2Seconds ? primary : breakGas;
  }

  /// Whether O2 air breaks apply at [stopDepth]: the plan's stop gas is
  /// effectively pure O2, the policy defines a break cycle, and the plan offers
  /// a non-O2 break gas here. When false, the stop breathes one gas throughout.
  bool _airBreaksActive(
    double stopDepth,
    AscentGasPlan plan,
    SchedulePolicy policy,
  ) {
    final primary = plan.gasForDepth(stopDepth);
    return policy.airBreaks != null &&
        (primary.fN2 + primary.fHe) < 0.01 &&
        plan.breakGasForDepth(stopDepth) != null;
  }

  /// Calculate time required at a stop depth, breathing the plan's gas there
  /// (with air breaks per policy).
  ///
  /// This method only COMPUTES the stop time; the loop loads minutes onto the
  /// tissues to search for the clearance time, but the caller
  /// (calculateDecoSchedule) applies the stop's loading once via
  /// _loadStopMinutes. Snapshot the entry state and restore it before
  /// returning so those search minutes do not persist and get double-counted.
  ///
  /// The search tests the clearance every minute, the first test
  /// [firstStepSeconds] after the arrival: a whole minute counted from the
  /// arrival by default, or what is left of the dive clock's minute when
  /// the planner lands stops on its minutes (#5929).
  int _calculateStopTime(
    double stopDepth,
    AscentGasPlan ascentGas,
    SchedulePolicy policy,
    AscentPhase walked, {
    int firstStepSeconds = 60,
  }) {
    final nextStopDepth = _nextLevel(stopDepth, policy);
    int stopTime = 0;
    const maxStopTime = 120 * 60;

    final entryCompartments = List<TissueCompartment>.from(_compartments);
    final entryAnchor = _gfLowCeilingAnchor;

    while (stopTime < maxStopTime) {
      // Leave the stop once the diver could ascend to the NEXT (shallower)
      // level without the ceiling ever rising above them: Subsurface's
      // trial_ascent, simulated leg and all. At the last stop the next level
      // is the surface, where the GF is GF-high -- the same criterion the
      // deco-cleared check uses -- so TTS counts down to surfacing instead of
      // collapsing in one sample.
      //
      // The test comes BEFORE the minute is loaded, and that ordering is the
      // whole point: it asks whether the diver may leave with the time spent
      // so far. Testing after a trial minute and then discarding the minute
      // credited off-gassing the schedule never actually spends, which
      // under-reported every stop by up to a minute and deleted outright any
      // stop that cleared inside its first minute -- a plan whose ceiling was
      // 6.6 m was told to ascend to 6 m.
      //
      // Leaving mid-break is fine: the cleared check is gas-independent.
      if (_trialAscentClears(
        stopDepth,
        nextStopDepth,
        ascentGas,
        policy,
        walked,
      )) {
        break;
      }

      final step = stopTime == 0 ? firstStepSeconds : 60;
      _loadStopInterval(
        stopDepth,
        stopTime,
        stopTime + step,
        ascentGas,
        policy,
      );
      stopTime += step;
    }

    // Undo the search loading; the caller applies the stop's loading once.
    _compartments = entryCompartments;
    _gfLowCeilingAnchor = entryAnchor;

    return stopTime;
  }

  /// Longest slice of a trial ascent loaded as one segment. Matches the ramp
  /// slicing in `BuhlmannGf.applySegment`, so the trial sees the leg at the
  /// same resolution the profile is loaded at.
  static const int _trialAscentSliceSeconds = 10;

  /// May the diver leave [stopDepth] for [nextStopDepth] now?
  ///
  /// Simulates the travel leg itself - at the rate the policy gives that
  /// phase, on the gas eligible at each depth - and requires the ceiling to
  /// stay at or below the diver the whole way, including on arrival. The
  /// leg's own off-gassing therefore counts toward clearing the stop being
  /// left, because that is what happens to the tissues in the water: a diver
  /// crawling off the last stop at 1 m/min spends three minutes shallower
  /// than the stop, and a criterion that ignored those minutes held them at
  /// the stop for a further four. This is Subsurface's `trial_ascent` for
  /// Buhlmann. The tissue state is restored before returning, so the trial
  /// leaves nothing behind whichever way it answers.
  bool _trialAscentClears(
    double stopDepth,
    double nextStopDepth,
    AscentGasPlan ascentGas,
    SchedulePolicy policy,
    AscentPhase walked,
  ) {
    // The rate the diver would leave at, which is the rate the leg they are
    // being asked about is flown at: [walked] is still the working ascent
    // until a stop has actually been held, so a level that clears on arrival
    // is not credited with the slower between-stops off-gassing of a leg the
    // diver never flies that slowly.
    final phase = nextStopDepth > 0
        ? walked
        : AscentPhase.surfacingAfter(walked);
    final legSeconds = policy.ascentSeconds(
      fromDepth: stopDepth,
      toDepth: nextStopDepth,
      phase: phase,
    );
    // A leg with no duration (degenerate rate) has nothing to simulate: fall
    // back to asking whether the ceiling is already above the next level.
    if (legSeconds <= 0) return calculateCeiling() <= nextStopDepth;

    final saved = List<TissueCompartment>.from(_compartments);
    final savedAnchor = _gfLowCeilingAnchor;
    try {
      final span = stopDepth - nextStopDepth;
      var elapsed = 0;
      while (elapsed < legSeconds) {
        final dt = math.min(_trialAscentSliceSeconds, legSeconds - elapsed);
        final sliceStart = stopDepth - span * elapsed / legSeconds;
        // The last slice lands exactly on the next level, so the arrival
        // check below compares against it and not a rounding-error neighbour
        // (a cleared ceiling of 0 must not fail against a surface at -1e-16).
        final sliceEnd = elapsed + dt >= legSeconds
            ? nextStopDepth
            : stopDepth - span * (elapsed + dt) / legSeconds;
        // Gas eligible at the slice's deeper end, as _ascendLeg charges it.
        final gas = ascentGas.gasForDepth(sliceStart);
        calculateSegment(
          depthMeters: (sliceStart + sliceEnd) / 2.0,
          durationSeconds: dt,
          fN2: gas.fN2,
          fHe: gas.fHe,
        );
        elapsed += dt;
        // The diver is now at sliceEnd; the ceiling may not be above them.
        // On the final slice sliceEnd is the next level itself, which is the
        // arrival check the schedule's consistency tests rely on.
        if (calculateCeiling() > sliceEnd) return false;
      }
      return true;
    } finally {
      _compartments = saved;
      _gfLowCeilingAnchor = savedAnchor;
    }
  }

  /// The gas breathed over a stop of [stopSeconds] at [stopDepth], as
  /// (gas, seconds) chunks: one per whole minute plus a final sub-minute
  /// remainder. Every chunk — the remainder included — uses _gasForStopMinute
  /// for the minute it falls in, so a non-whole-minute stop time (possible when
  /// a gas-switch minimum is not a whole number of minutes) still follows the
  /// air-break cycle. Both tissue loading (_loadStopMinutes) and the annotation
  /// (_breakSecondsForStop) consume this one sequence so they cannot diverge.
  /// Only meaningful when _airBreaksActive is true.
  List<({AscentGas gas, int seconds})> _stopGasChunks(
    double stopDepth,
    int stopSeconds,
    AscentGasPlan plan,
    SchedulePolicy policy,
  ) {
    final chunks = <({AscentGas gas, int seconds})>[];
    final wholeMinutes = stopSeconds ~/ 60;
    for (int minute = 0; minute < wholeMinutes; minute++) {
      chunks.add((
        gas: _gasForStopMinute(stopDepth, minute, plan, policy),
        seconds: 60,
      ));
    }
    final remainder = stopSeconds % 60;
    if (remainder > 0) {
      chunks.add((
        gas: _gasForStopMinute(stopDepth, wholeMinutes, plan, policy),
        seconds: remainder,
      ));
    }
    return chunks;
  }

  /// Loads seconds [fromSeconds] to [toSeconds] of a stop at [stopDepth],
  /// counted from the arrival, on the gas of each minute of the stop they
  /// fall in: the same minutes, and so the same air-break cycle, as
  /// [_stopGasChunks] gives the whole stop.
  void _loadStopInterval(
    double stopDepth,
    int fromSeconds,
    int toSeconds,
    AscentGasPlan plan,
    SchedulePolicy policy,
  ) {
    var seconds = fromSeconds;
    while (seconds < toSeconds) {
      final minute = seconds ~/ 60;
      final end = math.min(toSeconds, (minute + 1) * 60);
      final gas = _gasForStopMinute(stopDepth, minute, plan, policy);
      calculateSegment(
        depthMeters: stopDepth,
        durationSeconds: end - seconds,
        fN2: gas.fN2,
        fHe: gas.fHe,
      );
      seconds = end;
    }
  }

  /// Seconds of a stop of [stopSeconds] at [stopDepth] spent breathing a break
  /// gas rather than the primary stop gas, from the same chunk sequence
  /// _loadStopMinutes applies. Zero unless air breaks are active here.
  int _breakSecondsForStop(
    double stopDepth,
    int stopSeconds,
    AscentGasPlan plan,
    SchedulePolicy policy,
  ) {
    if (!_airBreaksActive(stopDepth, plan, policy)) return 0;
    final primary = plan.gasForDepth(stopDepth);
    int seconds = 0;
    for (final chunk in _stopGasChunks(stopDepth, stopSeconds, plan, policy)) {
      final onBreak =
          chunk.gas.fN2 != primary.fN2 || chunk.gas.fHe != primary.fHe;
      if (onBreak) seconds += chunk.seconds;
    }
    return seconds;
  }

  /// Apply a stop's tissue loading using the same gas sequence the stop-time
  /// search used. When air breaks are not in play the gas cannot vary, so load
  /// in ONE Schreiner call — bit-identical to the legacy single-segment
  /// application, so pinned TTS tests stay exact.
  void _loadStopMinutes(
    double stopDepth,
    int stopSeconds,
    AscentGasPlan plan,
    SchedulePolicy policy,
  ) {
    if (!_airBreaksActive(stopDepth, plan, policy)) {
      final primary = plan.gasForDepth(stopDepth);
      calculateSegment(
        depthMeters: stopDepth,
        durationSeconds: stopSeconds,
        fN2: primary.fN2,
        fHe: primary.fHe,
      );
      return;
    }
    for (final chunk in _stopGasChunks(stopDepth, stopSeconds, plan, policy)) {
      calculateSegment(
        depthMeters: stopDepth,
        durationSeconds: chunk.seconds,
        fN2: chunk.gas.fN2,
        fHe: chunk.gas.fHe,
      );
    }
  }

  /// Simulate ascent between depths, splitting the leg at every gas-switch
  /// (MOD) depth it crosses so each sub-leg breathes the gas eligible at that
  /// sub-leg's deeper end. For [FixedAscentGas] there are no switch depths, so
  /// this collapses to a single average-depth segment (legacy behavior).
  /// [phase] picks the ascent rate: the leg down to the first stop is working
  /// travel, every leg after it is climbing the stop grid.
  void _simulateAscent(
    double fromDepth,
    double toDepth,
    AscentGasPlan ascentGas,
    SchedulePolicy policy, {
    AscentPhase phase = AscentPhase.toFirstStop,
  }) {
    if (fromDepth <= toDepth) return;

    final switches = ascentGas.switchDepthsBetween(fromDepth, toDepth);
    double segTop = fromDepth;
    for (final switchDepth in switches) {
      // switches is descending; each is strictly between toDepth and fromDepth.
      _ascendLeg(segTop, switchDepth, ascentGas, policy, phase);
      segTop = switchDepth;
    }
    _ascendLeg(segTop, toDepth, ascentGas, policy, phase);
  }

  /// Load one un-split ascent sub-leg on the gas eligible at its deeper end.
  void _ascendLeg(
    double fromDepth,
    double toDepth,
    AscentGasPlan ascentGas,
    SchedulePolicy policy,
    AscentPhase phase,
  ) {
    if (fromDepth <= toDepth) return;
    final gas = ascentGas.gasForDepth(fromDepth);
    final ascentTimeSeconds = policy.ascentSeconds(
      fromDepth: fromDepth,
      toDepth: toDepth,
      phase: phase,
    );
    final avgDepth = (fromDepth + toDepth) / 2.0;

    calculateSegment(
      depthMeters: avgDepth,
      durationSeconds: ascentTimeSeconds,
      fN2: gas.fN2,
      fHe: gas.fHe,
    );
  }

  /// Calculate Time To Surface (TTS) including all deco stops.
  ///
  /// [currentDepth] is starting depth in meters.
  /// [fN2] is nitrogen fraction for ascent gas.
  /// [fHe] is helium fraction for ascent gas.
  /// [ascentGas] optional multi-gas plan; omit for single-gas behavior.
  /// [clockStartSeconds] is the dive's runtime when the ascent starts, which
  /// a snapping [policy] lines its stops up with (#5160).
  /// Returns TTS in seconds.
  int calculateTts({
    required double currentDepth,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
    AscentGasPlan? ascentGas,
    SchedulePolicy? policy,
    int clockStartSeconds = 0,
  }) {
    final stops = calculateDecoSchedule(
      currentDepth: currentDepth,
      ascentGas: ascentGas ?? FixedAscentGas(fN2: fN2, fHe: fHe),
      policy: policy,
      clockStartSeconds: clockStartSeconds,
    );
    return _ttsOf(stops, currentDepth: currentDepth, policy: policy);
  }

  /// The time to surface of an ascent from [currentDepth] that holds [stops]:
  /// every stop, plus the travel between them.
  int _ttsOf(
    List<DecoStop> stops, {
    required double currentDepth,
    SchedulePolicy? policy,
  }) {
    final held = stops.fold(0, (total, stop) => total + stop.durationSeconds);
    return held +
        (policy ?? _defaultPolicy()).ascentTravelSeconds(
          fromDepth: currentDepth,
          stopDepths: stops.map((s) => s.depthMeters),
          gasSwitchOnlyDepths: gasSwitchOnlyDepthsOf(stops),
        );
  }

  /// Get current decompression status.
  ///
  /// [currentDepth] is current depth in meters.
  /// [fN2] is nitrogen fraction of current gas.
  /// [fHe] is helium fraction of current gas.
  /// [safetyStopTimeAccumulated] is seconds already spent in safety stop zone.
  DecoStatus getDecoStatus({
    required double currentDepth,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
    int safetyStopTimeAccumulated = 0,
    AscentGasPlan? ascentGas,
    BreathingConfig? breathing,
    SchedulePolicy? policy,
  }) {
    final plan = ascentGas ?? FixedAscentGas(fN2: fN2, fHe: fHe);
    final ndl = calculateNdl(
      depthMeters: currentDepth,
      fN2: fN2,
      fHe: fHe,
      breathing: breathing,
    );

    // Only calculate ceiling/stops when actually in deco (NDL < 0).
    // The GF-interpolated ceiling is for ascent planning during deco,
    // not for display when the diver can still ascend directly to surface.
    final ceiling = ndl < 0 ? calculateCeiling() : 0.0;
    final stops = ndl < 0
        ? calculateDecoSchedule(
            currentDepth: currentDepth,
            ascentGas: plan,
            policy: policy,
          )
        : <DecoStop>[];

    // TTS is the MANDATORY time to surface only: the ascent plus any required
    // decompression stops. The recommended safety stop is NOT folded in here --
    // it is reported separately in safetyStopSeconds. Baking the safety stop
    // into TTS made TTS drop when a dive entered deco (the safety stop vanished
    // as deco stops appeared), which reads backwards on the profile. Keeping TTS
    // mandatory-only means it can only ever rise as an obligation grows.
    final int tts;
    final int safetyStop;
    if (ndl < 0) {
      // In deco: full obligation (ascent + deco stops). The mandatory deco
      // stops supersede any recommended safety stop, so it is not reported.
      // Taken from the stops above: working the schedule out is most of the
      // cost of a sample in deco, and calculateTts would do it again.
      tts = _ttsOf(stops, currentDepth: currentDepth, policy: policy);
      safetyStop = 0;
    } else {
      // No deco obligation: TTS is the direct ascent to the surface at the
      // working rate, one AscentPhase.toFirstStop leg. The slower deco rates
      // describe climbing the stop grid and leaving the last stop, and this
      // diver does neither - see AscentPhase.surfacingAfter, which draws the
      // same line for the surfacing leg of a schedule that held no stop.
      tts = (policy ?? _defaultPolicy()).ascentSeconds(
        fromDepth: currentDepth,
        toDepth: 0,
      );

      // Report the recommended safety stop separately: a 3-minute stop, minus
      // time already accumulated in the 3-6 m safety-stop zone during the ascent
      // (see processProfileWithGasSegments; can't go negative).
      const safetyStopDuration = 180; // 3 minutes in seconds
      safetyStop = (safetyStopDuration - safetyStopTimeAccumulated).clamp(
        0,
        safetyStopDuration,
      );
    }

    final ambientPressure = environment.pressureAtDepth(currentDepth);
    final (inspiredN2, inspiredHe) = _inspiredInert(
      ambientPressure,
      fN2: fN2,
      fHe: fHe,
      breathing: breathing,
    );
    return DecoStatus(
      compartments: List.unmodifiable(_compartments),
      ndlSeconds: ndl,
      ceilingMeters: ceiling,
      ttsSeconds: tts,
      safetyStopSeconds: safetyStop,
      gfLow: gfLow,
      gfHigh: gfHigh,
      decoStops: stops,
      currentDepthMeters: currentDepth,
      ambientPressureBar: ambientPressure,
      surfacePressureBar: environment.surfacePressureBar,
      inspiredN2Bar: inspiredN2,
      inspiredHeBar: inspiredHe,
      gfLowCeilingAnchor: _gfLowCeilingAnchor,
    );
  }

  /// Process a dive profile and return deco status at each point.
  ///
  /// [depths] list of depths in meters.
  /// [timestamps] list of timestamps in seconds.
  /// [fN2] nitrogen fraction of gas.
  /// [fHe] helium fraction of gas.
  /// Returns list of [DecoStatus] for each point.
  List<DecoStatus> processProfile({
    required List<double> depths,
    required List<int> timestamps,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
  }) {
    return processProfileWithGasSegments(
      depths: depths,
      timestamps: timestamps,
      gasSegments: [ProfileGasSegment(startTimestamp: 0, fN2: fN2, fHe: fHe)],
    );
  }

  /// Process a dive profile with explicit gas changes over time.
  ///
  /// [gasSegments] must be non-empty and sorted by [startTimestamp].
  /// Each segment becomes active from its start timestamp onward until
  /// superseded by the next segment.
  /// [ascentGasPlan] optionally sets the ascent gas selection for TTS and
  /// deco-schedule calculations on open-circuit segments; null reproduces the
  /// legacy per-sample single-gas behavior. A segment carrying a
  /// [ProfileGasSegment.setpoint] always ascends on the loop itself (see
  /// [_loopAscentPlanFor]), so a CCR dive that bails out ascends on the loop
  /// before the bailout and on [ascentGasPlan] after it.
  List<DecoStatus> processProfileWithGasSegments({
    required List<double> depths,
    required List<int> timestamps,
    required List<ProfileGasSegment> gasSegments,
    AscentGasPlan? ascentGasPlan,
  }) => replayProfile(
    depths: depths,
    timestamps: timestamps,
    gasSegments: gasSegments,
    ascentGasPlan: ascentGasPlan,
  ).toList();

  /// [processProfileWithGasSegments], one status at a time.
  ///
  /// Each status is worked out only when it is asked for, so a caller with no
  /// isolate to run on can do other work between them (#6050). It moves this
  /// algorithm's tissues along as it goes: iterate it once, and to the end.
  Iterable<DecoStatus> replayProfile({
    required List<double> depths,
    required List<int> timestamps,
    required List<ProfileGasSegment> gasSegments,
    AscentGasPlan? ascentGasPlan,
  }) sync* {
    if (depths.length != timestamps.length || depths.isEmpty) return;
    if (gasSegments.isEmpty) {
      throw ArgumentError('gasSegments must not be empty');
    }
    if (gasSegments.first.startTimestamp > timestamps.first) {
      throw ArgumentError(
        'gasSegments.first.startTimestamp must be less than or equal to '
        'the first profile timestamp',
      );
    }
    for (int i = 1; i < gasSegments.length; i++) {
      if (gasSegments[i].startTimestamp < gasSegments[i - 1].startTimestamp) {
        throw ArgumentError('gasSegments must be sorted by startTimestamp');
      }
    }

    // Track time spent in the safety-stop zone (3-6m / 10-20ft) so the
    // recommended safety stop reported on DecoStatus counts down as the diver
    // completes it. Only count time during the ascent phase -- after the dive's
    // deepest sample -- so descent through the zone and mid-dive shallow
    // excursions don't pre-drain the recommendation. This mirrors
    // profile_analysis_service's safety-stop detection (which anchors on the
    // last occurrence of max depth).
    // Divers hold this stop by eye, in surge, on a computer that reads a
    // little differently from the one in the log. Crediting only 3-6 m meant
    // a deliberate four-minute hold at 8-10 ft earned nothing and the review
    // reported an omitted stop. Off-gassing shallower than 3 m is better, not
    // worse, so the floor is a noise guard against crediting the final ascent
    // rather than a judgement about stop depth.
    const safetyStopZoneMin = 2.0; // meters (6.6 ft)
    const safetyStopZoneMax = 6.5; // meters (21 ft)
    final maxDepth = depths.reduce(math.max);
    final maxDepthIndex = depths.lastIndexOf(maxDepth);
    int safetyStopTimeAccumulated = 0;

    for (int i = 0; i < depths.length; i++) {
      if (i > 0) {
        final intervalStart = timestamps[i - 1];
        final intervalEnd = timestamps[i];
        final intervalBoundaries = <int>[
          intervalStart,
          ...gasSegments
              .where(
                (segment) =>
                    segment.startTimestamp > intervalStart &&
                    segment.startTimestamp < intervalEnd,
              )
              .map((segment) => segment.startTimestamp),
          intervalEnd,
        ];

        for (
          int boundaryIndex = 1;
          boundaryIndex < intervalBoundaries.length;
          boundaryIndex++
        ) {
          final subIntervalStart = intervalBoundaries[boundaryIndex - 1];
          final subIntervalEnd = intervalBoundaries[boundaryIndex];
          final duration = subIntervalEnd - subIntervalStart;
          final startDepth = _interpolateDepth(
            startTimestamp: intervalStart,
            endTimestamp: intervalEnd,
            startDepth: depths[i - 1],
            endDepth: depths[i],
            targetTimestamp: subIntervalStart,
          );
          final endDepth = _interpolateDepth(
            startTimestamp: intervalStart,
            endTimestamp: intervalEnd,
            startDepth: depths[i - 1],
            endDepth: depths[i],
            targetTimestamp: subIntervalEnd,
          );
          final avgDepth = (startDepth + endDepth) / 2.0;
          final gas = _activeGasAtTimestamp(subIntervalStart, gasSegments);

          calculateSegment(
            depthMeters: avgDepth,
            durationSeconds: duration,
            fN2: gas.fN2,
            fHe: gas.fHe,
            breathing: _breathingFor(gas),
          );

          // Accumulate time if average depth was in the safety-stop zone,
          // but only on the ascent (after the deepest sample) so descent and
          // mid-dive shallow excursions don't count.
          if (i > maxDepthIndex &&
              avgDepth >= safetyStopZoneMin &&
              avgDepth <= safetyStopZoneMax) {
            safetyStopTimeAccumulated += duration;
          }
        }
      }

      final sampleGas = _activeGasAtTimestamp(timestamps[i], gasSegments);
      yield getDecoStatus(
        currentDepth: depths[i],
        fN2: sampleGas.fN2,
        fHe: sampleGas.fHe,
        safetyStopTimeAccumulated: safetyStopTimeAccumulated,
        // A loop sample ascends on the loop; a bailout (open-circuit)
        // sample on the supplied plan (issue #577).
        ascentGas: sampleGas.setpoint != null
            ? _loopAscentPlanFor(sampleGas, depths[i])
            : ascentGasPlan,
        breathing: _breathingFor(sampleGas),
      );
    }
  }

  double _interpolateDepth({
    required int startTimestamp,
    required int endTimestamp,
    required double startDepth,
    required double endDepth,
    required int targetTimestamp,
  }) {
    if (endTimestamp == startTimestamp) {
      return endDepth;
    }

    final progress =
        (targetTimestamp - startTimestamp) / (endTimestamp - startTimestamp);
    return startDepth + ((endDepth - startDepth) * progress);
  }

  /// Breathing config for a profile gas segment: constant-ppO2 CCR when the
  /// segment carries a setpoint (fN2/fHe describe the diluent), else null
  /// (open-circuit fractions).
  BreathingConfig? _breathingFor(ProfileGasSegment gas) {
    final setpoint = gas.setpoint;
    if (setpoint == null) return null;
    return ClosedCircuit(
      setpoint: setpoint,
      diluentFO2: 1.0 - gas.fN2 - gas.fHe,
      diluentFHe: gas.fHe,
    );
  }

  /// Ascent plan implied by a setpoint-bearing segment: the loop itself, held
  /// at the segment's setpoint all the way to the surface, so the TTS/schedule
  /// simulation keeps constant-ppO2 physics (inert fraction changes with depth
  /// as ppO2 stays fixed). Null for open-circuit segments.
  ///
  /// A semi-closed loop ([ProfileGasSegment.loopHoldsSetpoint] false) does not
  /// hold its measured ppO2 on the way up. Its ascent breathes the loop's
  /// inert fractions at [depthMeters] instead: a constant loop FO2, close to a
  /// constant-mass-flow SCR and conservative for a passive one, whose loop
  /// gets richer as it shallows.
  ///
  /// Memoized on (setpoint, fN2, fHe): the plan is requested once per profile
  /// sample but only changes when the active segment changes, so reusing the
  /// last instance avoids an allocation per sample on long profiles.
  AscentGasPlan? _loopAscentPlanFor(ProfileGasSegment gas, double depthMeters) {
    final setpoint = gas.setpoint;
    if (setpoint == null) return null;
    if (!gas.loopHoldsSetpoint) {
      final ambient = environment.pressureAtDepth(depthMeters);
      final pAlv = ambient - waterVaporPressure;
      final inspired = _breathingFor(gas)!.inspiredAt(ambient);
      if (pAlv <= 0) return FixedAscentGas(fN2: gas.fN2, fHe: gas.fHe);
      return FixedAscentGas(fN2: inspired.pN2 / pAlv, fHe: inspired.pHe / pAlv);
    }
    final cached = _loopPlanCache;
    if (cached != null &&
        _loopPlanSetpoint == setpoint &&
        _loopPlanFN2 == gas.fN2 &&
        _loopPlanFHe == gas.fHe) {
      return cached;
    }
    final plan = CcrLoopAscentGas(
      environment: environment,
      setpointLow: setpoint,
      setpointHigh: setpoint,
      switchDepth: 0.0,
      diluentFO2: 1.0 - gas.fN2 - gas.fHe,
      diluentFHe: gas.fHe,
    );
    _loopPlanSetpoint = setpoint;
    _loopPlanFN2 = gas.fN2;
    _loopPlanFHe = gas.fHe;
    _loopPlanCache = plan;
    return plan;
  }

  CcrLoopAscentGas? _loopPlanCache;
  double? _loopPlanSetpoint;
  double? _loopPlanFN2;
  double? _loopPlanFHe;

  ProfileGasSegment _activeGasAtTimestamp(
    int timestamp,
    List<ProfileGasSegment> gasSegments,
  ) {
    var active = gasSegments.first;
    for (final segment in gasSegments) {
      if (segment.startTimestamp <= timestamp) {
        active = segment;
      } else {
        break;
      }
    }
    return active;
  }

  /// Get ceiling curve for a dive profile.
  ///
  /// Returns list of ceiling depths corresponding to each profile point.
  List<double> getCeilingCurve({
    required List<double> depths,
    required List<int> timestamps,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
  }) {
    reset();
    final statuses = processProfile(
      depths: depths,
      timestamps: timestamps,
      fN2: fN2,
      fHe: fHe,
    );

    return statuses.map((s) => s.ceilingMeters).toList();
  }

  /// Get NDL curve for a dive profile.
  ///
  /// Returns list of NDL values in seconds for each profile point.
  /// Values of -1 indicate deco obligation.
  List<int> getNdlCurve({
    required List<double> depths,
    required List<int> timestamps,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
  }) {
    reset();
    final statuses = processProfile(
      depths: depths,
      timestamps: timestamps,
      fN2: fN2,
      fHe: fHe,
    );

    return statuses.map((s) => s.ndlSeconds).toList();
  }
}
