import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';

void main() {
  test(
    'ProfileAnalysis stores and returns the decoStopCurve constructor argument',
    () {
      const analysis = ProfileAnalysis(
        ascentRates: [],
        ascentRateStats: AscentRateStats(
          maxAscentRate: 0,
          maxDescentRate: 0,
          averageAscentRate: 0,
          averageDescentRate: 0,
          violationCount: 0,
          criticalViolationCount: 0,
          timeInViolation: 0,
        ),
        ascentRateViolations: [],
        events: [],
        ceilingCurve: [0.0, 4.2, 6.0, 0.0],
        ndlCurve: [],
        decoStatuses: [],
        o2Exposure: O2Exposure(otu: 0),
        ppO2Curve: [],
        decoStopCurve: [0.0, 6.0, 6.0, 0.0],
        maxDepth: 0,
        averageDepth: 0,
        maxDepthTimestamp: 0,
        durationSeconds: 0,
      );

      expect(analysis.decoStopCurve, [0.0, 6.0, 6.0, 0.0]);
    },
  );

  test('copyWith replaces decoStopCurve', () {
    const analysis = ProfileAnalysis(
      ascentRates: [],
      ascentRateStats: AscentRateStats(
        maxAscentRate: 0,
        maxDescentRate: 0,
        averageAscentRate: 0,
        averageDescentRate: 0,
        violationCount: 0,
        criticalViolationCount: 0,
        timeInViolation: 0,
      ),
      ascentRateViolations: [],
      events: [],
      ceilingCurve: [],
      ndlCurve: [],
      decoStatuses: [],
      o2Exposure: O2Exposure(otu: 0),
      ppO2Curve: [],
      decoStopCurve: [3.0],
      maxDepth: 0,
      averageDepth: 0,
      maxDepthTimestamp: 0,
      durationSeconds: 0,
    );

    expect(analysis.copyWith(decoStopCurve: [9.0]).decoStopCurve, [9.0]);
    expect(analysis.copyWith().decoStopCurve, [3.0]);
  });

  group('analyze draws the stops of the ascent plan (#5296)', () {
    // 28 m on air at GF 50/85, descent at 18 m/min, ascent at 9 m/min.
    ProfileAnalysis analyzeSquare(int bottomMinutes) {
      final depths = <double>[];
      final timestamps = <int>[];
      var t = 0;
      for (var d = 0.0; d < 28; d += 3) {
        depths.add(d);
        timestamps.add(t);
        t += 10;
      }
      final bottomEnd = t + bottomMinutes * 60;
      while (t < bottomEnd) {
        depths.add(28);
        timestamps.add(t);
        t += 10;
      }
      for (var d = 28.0; d > 0; d -= 1.5) {
        depths.add(d);
        timestamps.add(t);
        t += 10;
      }
      depths.add(0);
      timestamps.add(t);
      return ProfileAnalysisService(gfLow: 0.5, gfHigh: 0.85).analyze(
        diveId: 'square-$bottomMinutes',
        depths: depths,
        timestamps: timestamps,
      );
    }

    test('no band where a ceiling exists but the ascent clears it', () {
      final analysis = analyzeSquare(15);

      expect(
        analysis.ceilingCurve.any((c) => c > 0),
        isTrue,
        reason: 'the dive must be just past the no-deco limit',
      );
      expect(
        analysis.decoStatuses.every((s) => s.decoStops.isEmpty),
        isTrue,
        reason: 'the ascent plan must hold no stop',
      );
      expect(analysis.decoStopCurve, everyElement(0.0));
    });

    test('the band is the deepest stop of the ascent plan', () {
      final analysis = analyzeSquare(20);

      expect(analysis.decoStopCurve.any((s) => s > 0), isTrue);
      for (var i = 0; i < analysis.decoStatuses.length; i++) {
        final stops = analysis.decoStatuses[i].decoStops;
        final deepest = stops.isEmpty
            ? 0.0
            : stops.map((s) => s.depthMeters).reduce((a, b) => a > b ? a : b);
        expect(analysis.decoStopCurve[i], deepest, reason: 'sample $i');
      }
    });
  });
}
