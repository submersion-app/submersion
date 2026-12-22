import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';

/// Represents oxygen toxicity exposure during a dive.
///
/// Tracks both CNS (Central Nervous System) toxicity percentage and
/// OTU (Oxygen Tolerance Units) for pulmonary oxygen toxicity.
class O2Exposure extends Equatable {
  /// CNS% at start of dive (from previous dives/surface interval)
  final double cnsStart;

  /// CNS% at end of dive
  final double cnsEnd;

  /// Surface time since the nearest earlier dive with no known oxygen exposure
  /// (no profile, or a gauge dive), up to this dive's start, or null when no
  /// such dive is inside [CnsTable.cnsRecoveryWindow]. The carried history
  /// leaves that dive's dose out; see [cnsIsMinimum].
  final Duration? cnsUnknownDiveAge;

  /// OTU accumulated during this dive
  final double otu;

  /// OTU accumulated from earlier dives on the same calendar day
  final double otuStart;

  /// ESOT (DMAC 35) accumulated during this dive alone. What earlier dives
  /// carry into it is read from the dive's history, not stored here.
  final double esot;

  /// Maximum ppO2 reached during the dive
  final double maxPpO2;

  /// Depth at which max ppO2 occurred (meters)
  final double maxPpO2Depth;

  /// Time spent above [warningThreshold] in seconds
  final int timeAboveWarning;

  /// Time spent above [criticalThreshold] in seconds
  final int timeAboveCritical;

  /// ppO2 working limit this exposure was evaluated against, in bar. Defaults
  /// to the 1.4 bar recreational working limit; the diver can raise or lower
  /// it in decompression settings.
  final double warningThreshold;

  /// ppO2 maximum (deco/contingency) limit this exposure was evaluated
  /// against, in bar. Defaults to the 1.6 bar limit.
  final double criticalThreshold;

  const O2Exposure({
    this.cnsStart = 0.0,
    this.cnsEnd = 0.0,
    this.cnsUnknownDiveAge,
    this.otu = 0.0,
    this.otuStart = 0.0,
    this.esot = 0.0,
    this.maxPpO2 = 0.0,
    this.maxPpO2Depth = 0.0,
    this.timeAboveWarning = 0,
    this.timeAboveCritical = 0,
    this.warningThreshold = 1.4,
    this.criticalThreshold = 1.6,
  });

  /// CNS% accumulated during this dive
  double get cnsDelta => cnsEnd - cnsStart;

  /// Whether [cnsStart], and so [cnsEnd], is a minimum rather than the whole
  /// load, because of the unknown dive [cnsUnknownDiveAge] measures from.
  bool get cnsIsMinimum => cnsUnknownDiveAge != null;

  /// CNS% at or above which the oxygen clock is in its warning zone.
  static const double cnsWarningPercent = 80.0;

  /// CNS% at or above which the oxygen clock is critical.
  static const double cnsCriticalPercent = 100.0;

  /// Whether CNS is in warning zone (>80%)
  bool get cnsWarning => cnsEnd >= cnsWarningPercent;

  /// Whether CNS is critical (>100%)
  bool get cnsCritical => cnsEnd >= cnsCriticalPercent;

  /// Whether ppO2 exceeded the diver's working limit ([warningThreshold])
  bool get ppO2Warning => maxPpO2 > warningThreshold;

  /// Whether ppO2 exceeded the diver's maximum deco limit ([criticalThreshold])
  bool get ppO2Critical => maxPpO2 > criticalThreshold;

  /// Total OTU for the day (prior dives + this dive)
  double get otuDaily => otuStart + otu;

  /// The dive's own day as a one-day run, for showing before the real run
  /// (which can reach back over earlier days) has loaded.
  OtuRun get ownDayOtuRun => OtuRun.singleDay(otuDaily);

  /// CNS formatted as percentage string
  String get cnsFormatted => '${cnsEnd.toStringAsFixed(0)}%';

  /// OTU formatted with units
  String get otuFormatted => '${otu.toStringAsFixed(0)} OTU';

  /// Max ppO2 formatted with units
  String get maxPpO2Formatted => '${maxPpO2.toStringAsFixed(2)} bar';

  /// Create zero exposure (no O2 toxicity)
  factory O2Exposure.zero() {
    return const O2Exposure();
  }

  O2Exposure copyWith({
    double? cnsStart,
    double? cnsEnd,
    Duration? cnsUnknownDiveAge,
    double? otu,
    double? otuStart,
    double? esot,
    double? maxPpO2,
    double? maxPpO2Depth,
    int? timeAboveWarning,
    int? timeAboveCritical,
    double? warningThreshold,
    double? criticalThreshold,
  }) {
    return O2Exposure(
      cnsStart: cnsStart ?? this.cnsStart,
      cnsEnd: cnsEnd ?? this.cnsEnd,
      cnsUnknownDiveAge: cnsUnknownDiveAge ?? this.cnsUnknownDiveAge,
      otu: otu ?? this.otu,
      otuStart: otuStart ?? this.otuStart,
      esot: esot ?? this.esot,
      maxPpO2: maxPpO2 ?? this.maxPpO2,
      maxPpO2Depth: maxPpO2Depth ?? this.maxPpO2Depth,
      timeAboveWarning: timeAboveWarning ?? this.timeAboveWarning,
      timeAboveCritical: timeAboveCritical ?? this.timeAboveCritical,
      warningThreshold: warningThreshold ?? this.warningThreshold,
      criticalThreshold: criticalThreshold ?? this.criticalThreshold,
    );
  }

  @override
  List<Object?> get props => [
    cnsStart,
    cnsEnd,
    cnsUnknownDiveAge,
    otu,
    otuStart,
    esot,
    maxPpO2,
    maxPpO2Depth,
    timeAboveWarning,
    timeAboveCritical,
    warningThreshold,
    criticalThreshold,
  ];
}

/// NOAA CNS clock table for calculating CNS% per minute at given ppO2.
///
/// Based on NOAA Diving Manual oxygen exposure limits.
class CnsTable {
  /// CNS %/min at [ppO2] using [method] (default: Shearwater-style).
  ///
  /// Returns 0 if ppO2 is at or below 0.5 bar (no CNS accumulation).
  static double cnsPerMinute(
    double ppO2, {
    CnsCalculationMethod method = CnsCalculationMethod.shearwater,
  }) {
    return method.cnsPerMinute(ppO2);
  }

  /// CNS% for a segment of [durationSeconds] at constant [ppO2].
  static double cnsForSegment(
    double ppO2,
    int durationSeconds, {
    CnsCalculationMethod method = CnsCalculationMethod.shearwater,
  }) {
    return cnsPerMinute(ppO2, method: method) * (durationSeconds / 60.0);
  }

  /// Half-time for CNS recovery at surface (approximately 90 minutes)
  static const double cnsHalfTimeMinutes = 90.0;

  /// Surface time after which a dive's CNS no longer carries into the next.
  static const Duration cnsRecoveryWindow = Duration(hours: 24);

  /// Calculate remaining CNS% after surface interval
  static double cnsAfterSurfaceInterval(
    double currentCns,
    int surfaceIntervalMinutes,
  ) {
    if (currentCns <= 0) return 0.0;
    // Exponential decay with 90-minute half-time
    final halfTimes = surfaceIntervalMinutes / cnsHalfTimeMinutes;
    return currentCns * math.pow(0.5, halfTimes);
  }
}

/// OTU (Oxygen Tolerance Units) calculator.
///
/// OTU formula: t * ((ppO2 - 0.5) / 0.5)^0.833
/// where t is time in minutes and ppO2 is partial pressure in bar.
class OtuCalculator {
  /// Calculate OTU for a time segment at constant ppO2
  ///
  /// Returns 0 if ppO2 is at or below 0.5 bar (no pulmonary toxicity).
  static double otuForSegment(double ppO2, int durationSeconds) {
    if (ppO2 <= 0.5) return 0.0;

    final minutes = durationSeconds / 60.0;
    final factor = (ppO2 - 0.5) / 0.5;
    // Using the standard OTU formula with exponent ~0.833 (5/6)
    return minutes * _power(factor, 5.0 / 6.0);
  }

  /// Helper for power calculation
  static double _power(double base, double exponent) {
    if (base <= 0) return 0;
    return base.isFinite ? _exp(exponent * _ln(base)) : 0;
  }

  static double _exp(double x) {
    // Use dart:math exp
    return x.isFinite
        ? (2.718281828459045 * x).abs() < 700
              ? _expImpl(x)
              : 0
        : 0;
  }

  static double _expImpl(double x) {
    // Simple implementation using dart's built-in
    double result = 1.0;
    double term = 1.0;
    for (int i = 1; i <= 20; i++) {
      term *= x / i;
      result += term;
    }
    return result;
  }

  static double _ln(double x) {
    if (x <= 0) return double.negativeInfinity;
    // Natural log approximation
    double result = 0;
    final double y = (x - 1) / (x + 1);
    final double y2 = y * y;
    double term = y;
    for (int i = 1; i <= 50; i += 2) {
      result += term / i;
      term *= y2;
    }
    return 2 * result;
  }
}

/// ESOT (Equivalent Surface Oxygen Time) calculator, after DMAC 35 Rev. 1.
///
/// ESOT = t * pO2^2.285, with t in minutes and pO2 in bar. Unlike OTU there
/// is no threshold: every minute breathing oxygen counts.
class EsotCalculator {
  /// The power DMAC 35 raises pO2 to.
  static const double exponent = 2.285;

  /// ESOT for [durationSeconds] at a constant [ppO2]. Zero for no pO2 or no
  /// time.
  static double esotForSegment(double ppO2, int durationSeconds) {
    if (ppO2 <= 0 || durationSeconds <= 0) return 0.0;
    return durationSeconds / 60.0 * math.pow(ppO2, exponent);
  }
}
