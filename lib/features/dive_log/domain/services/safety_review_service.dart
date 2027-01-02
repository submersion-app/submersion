import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/gas_sharing_detector.dart';
import 'package:submersion/features/dive_log/domain/services/safety_finding_identity.dart';
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart'
    show IcdSeverity;

/// Pure rules engine for the post-dive safety review.
///
/// Consumes a completed [ProfileAnalysis] (the Buhlmann replay of a recorded
/// profile) and emits neutral [SafetyFinding]s. Every rule runs every time;
/// per-rule visibility toggles are applied at display time so stored results
/// do not depend on settings.
class SafetyReviewService {
  /// Bump when rule logic or thresholds change. Stored reviews with an older
  /// version are recomputed lazily, so history is re-graded honestly instead
  /// of silently diverging from what the user was shown.
  /// v2: reject corrupt depth samples before analysis, measure a rapid ascent
  /// over the excursion that caused it (3 m minimum rise), report the span the
  /// violating rates were measured over instead of a zero-length range, raise
  /// the sawtooth bar to four 6 m teeth, and credit safety-stop time from
  /// 2 m to 6.5 m.
  /// v3: rebreather dives are graded on the loop, never on the first
  /// cylinder breathed as open circuit; one whose loop cannot be modelled has
  /// no tissue loading to grade (issue #2593).
  /// v4: with the NDL source set to the dive computer, a sample at the
  /// computer's deco stop reads as in deco instead of taking the calculated
  /// NDL, which can change the missed deco stop rule's answer (#2551).
  /// v5: a dive with several computers is graded on the primary source's own
  /// samples, not every computer's interleaved by timestamp, whose clock
  /// offsets read as rapid ascents no computer recorded (#2888). A finding
  /// whose span moves onto the primary's own samples is a new finding, so a
  /// dismissal made on the interleaved one does not carry over.
  /// v6: late and missed deco gas switches against the ideal ascent (#2939).
  /// v7: a depth spike is repaired by time-weighted interpolation rather than
  /// the midpoint of its neighbours, which changes the rates and tissue
  /// loading graded on an unevenly sampled dive (#3910).
  /// v8: ppO2, CNS and OTU read the dive's own water and surface pressure,
  /// which changes the oxygen findings of an altitude or fresh water dive
  /// (#3958).
  /// v9: a logged dive's residual tissue load no longer starts from a plan
  /// that was never dived, which changes what is graded on the dive after it
  /// (#3924).
  /// v10: tissues carried between dives off-gas at the dives' own surface, not
  /// at 1.0 bar, which changes the ceilings graded on a repetitive dive with a
  /// known surface pressure, at altitude above all (#3925).
  /// v11: a dive's residual tissue load comes from its own diver's dives only,
  /// which changes what is graded on a dive in a shared logbook (#3923).
  /// v12: isobaric counterdiffusion, from the tissue model and from gas
  /// switches that break the rule of fifths (#4530).
  /// v13: a dive with no altitude of its own reads its site's, which changes
  /// the deco and oxygen findings of a dive at an altitude site (#5040).
  /// v14: gas sharing, from the pressure series of the diver and of a buddy
  /// who logged the same dive in another profile (#5709).
  static const int engineVersion = 14;

  const SafetyReviewService();

  List<SafetyFinding> review({
    required String diveId,
    required ProfileAnalysis analysis,
    required DateTime now,
    List<GasSharingPeriod> gasSharing = const [],
    String Function()? idGenerator,
  }) {
    // Deterministic by default (see withDeterministicIds), so two devices
    // reviewing the same dive converge on one set of rows; the counter only
    // keeps the ids distinct until then. A caller-supplied generator is kept
    // verbatim for tests that pin ids.
    var placeholder = 0;
    final nextId = idGenerator ?? () => 'pending-${placeholder++}';
    final findings = <SafetyFinding>[];

    findings.addAll(_rapidAscentFindings(diveId, analysis, now, nextId));
    findings.addAll(_missedDecoStopFindings(diveId, analysis, now, nextId));
    findings.addAll(_omittedSafetyStopFindings(diveId, analysis, now, nextId));
    findings.addAll(_sawtoothFindings(diveId, analysis, now, nextId));
    findings.addAll(_highSurfaceGfFindings(diveId, analysis, now, nextId));
    findings.addAll(_lateGasSwitchFindings(diveId, analysis, now, nextId));
    findings.addAll(_counterdiffusionFindings(diveId, analysis, now, nextId));
    findings.addAll(_gasSharingFindings(diveId, gasSharing, now, nextId));

    return idGenerator == null
        ? withDeterministicIds(diveId, findings)
        : findings;
  }

  /// One info finding per period in which the diver and a buddy breathed
  /// from one cylinder (#5709). The periods come from [GasSharingDetector],
  /// which needs the buddy's dive and so runs before the review. A share is
  /// an event of the dive and not a fault, so it is never more than info.
  List<SafetyFinding> _gasSharingFindings(
    String diveId,
    List<GasSharingPeriod> periods,
    DateTime now,
    String Function() nextId,
  ) => [
    for (final period in periods)
      SafetyFinding(
        id: nextId(),
        diveId: diveId,
        ruleId: SafetyRuleId.gasSharing,
        severity: SafetySeverity.info,
        startTimestamp: period.startTimestamp,
        endTimestamp: period.endTimestamp,
        value: period.rateRatio,
        engineVersion: engineVersion,
        createdAt: now,
      ),
  ];

  /// Extra deco from one late or missed gas switch at or above which the
  /// finding is significant rather than a caution. A late switch that cost
  /// no deco at all is only info.
  static const int _significantExtraDecoSeconds = 300;

  List<SafetyFinding> _lateGasSwitchFindings(
    String diveId,
    ProfileAnalysis analysis,
    DateTime now,
    String Function() nextId,
  ) {
    final efficiency = analysis.gasSwitchEfficiency;
    if (efficiency == null || !efficiency.evaluated) return const [];
    return [
      for (final window in efficiency.windows)
        SafetyFinding(
          id: nextId(),
          diveId: diveId,
          ruleId: SafetyRuleId.lateGasSwitch,
          severity: window.extraDecoSeconds >= _significantExtraDecoSeconds
              ? SafetySeverity.significant
              : window.extraDecoSeconds > 0
              ? SafetySeverity.caution
              : SafetySeverity.info,
          startTimestamp: window.idealTimestamp,
          endTimestamp: window.endTimestamp,
          value: window.extraDecoSeconds.toDouble(),
          engineVersion: engineVersion,
          createdAt: now,
        ),
    ];
  }

  /// One caution per span in which the tissue model shows isobaric
  /// counterdiffusion, and one at the instant of each gas switch that breaks
  /// the rule of fifths (#4530). Switch cautions and phases in which the
  /// gases only move in opposite directions stay on the chart.
  List<SafetyFinding> _counterdiffusionFindings(
    String diveId,
    ProfileAnalysis analysis,
    DateTime now,
    String Function() nextId,
  ) {
    final counterdiffusion = analysis.counterdiffusion;
    SafetyFinding finding(int start, int end) => SafetyFinding(
      id: nextId(),
      diveId: diveId,
      ruleId: SafetyRuleId.isobaricCounterdiffusion,
      severity: SafetySeverity.caution,
      startTimestamp: start,
      endTimestamp: end,
      engineVersion: engineVersion,
      createdAt: now,
    );
    return [
      for (final range in counterdiffusion.icdRanges)
        finding(range.startSeconds, range.endSeconds),
      for (final marker in counterdiffusion.switchMarkers)
        if (marker.severity == IcdSeverity.violation)
          finding(marker.timestamp, marker.timestamp),
    ];
  }

  /// Contiguous ceiling-violation ranges shorter than this are ignored as
  /// sample noise.
  static const int _minViolationSeconds = 10;
  static const double _ceilingToleranceMeters = 0.5;

  /// The rate, in m/min, above which an ascent counts as rapid. A rapid-ascent
  /// finding lasts as long as the rate stayed above this, while its value is
  /// the peak rate, so a title has to name both.
  static const double rapidAscentLimit =
      AscentRateCalculator.defaultWarningThreshold;

  /// Fixed design thresholds for the rapid-ascent rule (9 m/min caution,
  /// 12 m/min significant). Deliberately independent of the diver's
  /// configurable ascent-rate alarm settings so that changing those settings
  /// cannot silently alter safety findings without an [engineVersion] bump.
  static const AscentRateCalculator _rapidAscentCalculator =
      AscentRateCalculator(
        warningThreshold: rapidAscentLimit,
        criticalThreshold: AscentRateCalculator.defaultCriticalThreshold,
      );

  /// How far the diver must actually rise for a threshold crossing to be worth
  /// reporting. Below this the excursion is a buoyancy correction, a swim over
  /// a reef, or a pool skills drill -- the rate may be brisk but no
  /// decompression consequence follows from 2 m of water.
  static const double _minAscentRiseMeters = 3.0;

  /// Rates are smoothed with a centered moving average this many seconds wide
  /// (see [AscentRateCalculator.smoothingWindowSeconds]), so the samples that
  /// produced a violating rate extend this far either side of it. The
  /// excursion is measured over that span rather than over the crossing alone.
  static const int _rateSmoothingSeconds =
      AscentRateCalculator.defaultSmoothingWindowSeconds;

  List<SafetyFinding> _rapidAscentFindings(
    String diveId,
    ProfileAnalysis analysis,
    DateTime now,
    String Function() nextId,
  ) {
    // Re-derive violations from the (threshold-independent) smoothed rates
    // using the fixed design thresholds, rather than reusing
    // analysis.ascentRateViolations which was categorized with the diver's
    // configurable settings.
    final recategorized = [
      for (final point in analysis.ascentRates)
        AscentRatePoint(
          timestamp: point.timestamp,
          depth: point.depth,
          rateMetersPerMin: point.rateMetersPerMin,
          category: _rapidAscentCalculator.categorize(point.rateMetersPerMin),
        ),
    ];
    final violations = _rapidAscentCalculator.findViolations(recategorized);
    return [
      for (final violation in violations)
        if (_riseOver(analysis.ascentRates, violation) >= _minAscentRiseMeters)
          SafetyFinding(
            id: nextId(),
            diveId: diveId,
            ruleId: SafetyRuleId.rapidAscent,
            severity: violation.isCritical
                ? SafetySeverity.significant
                : SafetySeverity.caution,
            startTimestamp: violation.startTimestamp,
            endTimestamp: violation.endTimestamp,
            value: violation.maxRate,
            engineVersion: engineVersion,
            createdAt: now,
          ),
    ];
  }

  /// Depth the diver gained across [violation], measured over the span the
  /// smoothed rates were drawn from: deepest sample in the smoothing window
  /// leading into the violation, to shallowest sample in the window trailing
  /// it. Measuring over the threshold crossing alone understates the ascent,
  /// because smoothing narrows the crossing to the middle of the excursion.
  double _riseOver(
    List<AscentRatePoint> samples,
    AscentRateViolation violation,
  ) {
    if (samples.isEmpty) return 0;
    var deepestBefore = double.negativeInfinity;
    var shallowestAfter = double.infinity;
    for (final sample in samples) {
      final ts = sample.timestamp;
      if (ts >= violation.startTimestamp - _rateSmoothingSeconds &&
          ts <= violation.startTimestamp) {
        if (sample.depth > deepestBefore) deepestBefore = sample.depth;
      }
      if (ts >= violation.endTimestamp &&
          ts <= violation.endTimestamp + _rateSmoothingSeconds) {
        if (sample.depth < shallowestAfter) shallowestAfter = sample.depth;
      }
    }
    if (!deepestBefore.isFinite || !shallowestAfter.isFinite) return 0;
    return deepestBefore - shallowestAfter;
  }

  /// Depth above (shallower than) the computed ceiling while in deco.
  List<SafetyFinding> _missedDecoStopFindings(
    String diveId,
    ProfileAnalysis analysis,
    DateTime now,
    String Function() nextId,
  ) {
    final samples = analysis.ascentRates;
    final n = samples.length;
    if (n == 0 ||
        analysis.ndlCurve.length != n ||
        analysis.ceilingCurve.length != n) {
      return const [];
    }

    final findings = <SafetyFinding>[];
    int? violationStart;
    var maxExcess = 0.0;

    void close(int endTimestamp) {
      if (violationStart == null) return;
      if (endTimestamp - violationStart! >= _minViolationSeconds) {
        findings.add(
          SafetyFinding(
            id: nextId(),
            diveId: diveId,
            ruleId: SafetyRuleId.missedDecoStop,
            severity: SafetySeverity.significant,
            startTimestamp: violationStart,
            endTimestamp: endTimestamp,
            value: maxExcess,
            engineVersion: engineVersion,
            createdAt: now,
          ),
        );
      }
      violationStart = null;
      maxExcess = 0.0;
    }

    for (var i = 0; i < n; i++) {
      final inDeco = analysis.ndlCurve[i] < 0;
      final ceiling = analysis.ceilingCurve[i];
      final depth = samples[i].depth;
      final excess = ceiling - depth; // positive = shallower than ceiling
      final violating =
          inDeco && ceiling > 0 && excess > _ceilingToleranceMeters;
      if (violating) {
        violationStart ??= samples[i].timestamp;
        if (excess > maxExcess) maxExcess = excess;
      } else {
        close(i > 0 ? samples[i - 1].timestamp : samples[i].timestamp);
      }
    }
    close(samples.last.timestamp);
    return findings;
  }

  static const double _safetyStopRelevantDepthMeters = 10.0;
  static const double _safetyStopCautionDepthMeters = 25.0;
  static const int _safetyStopRemainingThresholdSeconds = 30;
  static const double _surfacedDepthMeters = 1.0;

  /// The recommended safety stop was skipped or cut short. Reads the engine's
  /// own per-sample safety-stop credit (DecoStatus.safetyStopSeconds counts
  /// down as the diver accumulates time in the stop zone) instead of
  /// re-detecting stop holds.
  List<SafetyFinding> _omittedSafetyStopFindings(
    String diveId,
    ProfileAnalysis analysis,
    DateTime now,
    String Function() nextId,
  ) {
    if (analysis.decoStatuses.isEmpty || analysis.ascentRates.isEmpty) {
      return const [];
    }
    if (analysis.maxDepth <= _safetyStopRelevantDepthMeters) return const [];
    // Deco dives are handled by the missed-stop rule; the engine zeroes
    // safetyStopSeconds under a deco obligation anyway.
    if (analysis.hadDecoObligation) return const [];
    // Only meaningful when the profile actually ends at the surface.
    if (analysis.ascentRates.last.depth > _surfacedDepthMeters) {
      return const [];
    }
    final remaining = analysis.decoStatuses.last.safetyStopSeconds;
    if (remaining <= _safetyStopRemainingThresholdSeconds) return const [];
    return [
      SafetyFinding(
        id: nextId(),
        diveId: diveId,
        ruleId: SafetyRuleId.omittedSafetyStop,
        severity: analysis.maxDepth > _safetyStopCautionDepthMeters
            ? SafetySeverity.caution
            : SafetySeverity.info,
        startTimestamp: analysis.ascentRates.last.timestamp,
        endTimestamp: analysis.ascentRates.last.timestamp,
        value: remaining.toDouble(),
        engineVersion: engineVersion,
        createdAt: now,
      ),
    ];
  }

  /// A tooth has to be a real yo-yo, not a swim over a reef. At 3 m / 3 teeth
  /// the rule fired on a third of an ordinary logbook, which taught divers to
  /// ignore it; following bottom structure for an hour routinely produces that
  /// many 3 m excursions.
  static const double _toothAmplitudeMeters = 6.0;
  static const int _minToothCount = 4;

  /// Repeated up-and-down depth changes. A "tooth" is an ascent of at least
  /// [_toothAmplitudeMeters] followed by a re-descent of at least the same
  /// amplitude; the final surface ascent never re-descends, so it cannot
  /// count.
  List<SafetyFinding> _sawtoothFindings(
    String diveId,
    ProfileAnalysis analysis,
    DateTime now,
    String Function() nextId,
  ) {
    final samples = analysis.ascentRates;
    if (samples.length < 3) return const [];

    final points = _zigzag(samples, _toothAmplitudeMeters);

    // Count teeth: an interior turning point shallower than both neighbors
    // means the diver ascended >= amplitude and then re-descended >=
    // amplitude.
    var toothCount = 0;
    int? firstToothTs;
    int? lastToothTs;
    for (var i = 1; i < points.length - 1; i++) {
      final isShallowPoint =
          points[i].depth < points[i - 1].depth &&
          points[i].depth < points[i + 1].depth;
      if (isShallowPoint) {
        toothCount++;
        firstToothTs ??= points[i].ts;
        lastToothTs = points[i].ts;
      }
    }

    if (toothCount < _minToothCount) return const [];
    return [
      SafetyFinding(
        id: nextId(),
        diveId: diveId,
        ruleId: SafetyRuleId.sawtoothProfile,
        severity: SafetySeverity.caution,
        startTimestamp: firstToothTs,
        endTimestamp: lastToothTs,
        value: toothCount.toDouble(),
        engineVersion: engineVersion,
        createdAt: now,
      ),
    ];
  }

  /// Reduces the depth series to alternating turning points, ignoring
  /// reversals smaller than [amplitude]. Standard zigzag filter.
  List<({int ts, double depth})> _zigzag(
    List<AscentRatePoint> samples,
    double amplitude,
  ) {
    final points = <({int ts, double depth})>[
      (ts: samples.first.timestamp, depth: samples.first.depth),
    ];
    var extreme = points.first; // furthest point of the current leg
    var direction = 0; // +1 = getting deeper, -1 = getting shallower
    for (final sample in samples.skip(1)) {
      final p = (ts: sample.timestamp, depth: sample.depth);
      if (direction == 0) {
        if ((p.depth - points.first.depth).abs() >= amplitude) {
          direction = p.depth > points.first.depth ? 1 : -1;
          extreme = p;
        }
      } else if ((direction == 1 && p.depth >= extreme.depth) ||
          (direction == -1 && p.depth <= extreme.depth)) {
        extreme = p; // same direction: extend the current leg
      } else if ((extreme.depth - p.depth).abs() >= amplitude) {
        points.add(extreme); // confirmed turning point
        direction = -direction;
        extreme = p;
      }
    }
    points.add(extreme);
    return points;
  }

  /// Surfacing GF above the configured GF-high. Informational only: the
  /// diver ended the dive with less conservatism margin than they configured.
  List<SafetyFinding> _highSurfaceGfFindings(
    String diveId,
    ProfileAnalysis analysis,
    DateTime now,
    String Function() nextId,
  ) {
    if (analysis.decoStatuses.isEmpty) return const [];
    final last = analysis.decoStatuses.last;
    final surfGf = last.surfGf;
    final threshold = last.gfHigh * 100.0;
    if (surfGf <= threshold) return const [];
    return [
      SafetyFinding(
        id: nextId(),
        diveId: diveId,
        ruleId: SafetyRuleId.highSurfaceGf,
        severity: SafetySeverity.info,
        startTimestamp: analysis.ascentRates.isEmpty
            ? null
            : analysis.ascentRates.last.timestamp,
        endTimestamp: analysis.ascentRates.isEmpty
            ? null
            : analysis.ascentRates.last.timestamp,
        value: surfGf,
        engineVersion: engineVersion,
        createdAt: now,
      ),
    ];
  }
}
