import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';

void main() {
  const environment = DiveEnvironment.standard;

  group('BailoutRmvPhases.rateAt', () {
    const phases = BailoutRmvPhases(
      hypercapniaAmv: 60,
      hypercapniaSeconds: 240,
      stressedAmv: 30,
      decoAmv: 15,
      stressedUntilSeconds: 900,
    );

    test('hypercapnia RMV within the hypercapnia duration', () {
      expect(phases.rateAt(0), 60);
      expect(phases.rateAt(239), 60);
    });

    test('stressed RMV after it, until the end of the first deco stop', () {
      expect(phases.rateAt(240), 30);
      expect(phases.rateAt(899), 30);
    });

    test('deco RMV from the end of the first deco stop', () {
      expect(phases.rateAt(900), 15);
      expect(phases.rateAt(5000), 15);
    });

    test('stressed RMV to the surface when the ascent owes no stop', () {
      const noStop = BailoutRmvPhases(
        hypercapniaAmv: 60,
        hypercapniaSeconds: 240,
        stressedAmv: 30,
        decoAmv: 15,
      );
      expect(noStop.rateAt(5000), 30);
    });

    test('a hypercapnia phase past the first stop keeps its rate until it '
        'ends, then the deco RMV', () {
      const longHypercapnia = BailoutRmvPhases(
        hypercapniaAmv: 60,
        hypercapniaSeconds: 600,
        stressedAmv: 30,
        decoAmv: 15,
        stressedUntilSeconds: 300,
      );
      expect(longHypercapnia.rateAt(450), 60);
      expect(longHypercapnia.rateAt(600), 15);
    });

    test('no hypercapnia phase starts on the stressed RMV', () {
      const off = BailoutRmvPhases(
        hypercapniaAmv: 30,
        hypercapniaSeconds: 0,
        stressedAmv: 30,
        decoAmv: 15,
        stressedUntilSeconds: 300,
      );
      expect(off.rateAt(0), 30);
    });
  });

  group('BailoutRmvPhases.withFirstDecoStopEnd', () {
    const base = BailoutRmvPhases(
      hypercapniaAmv: 60,
      hypercapniaSeconds: 240,
      stressedAmv: 30,
      decoAmv: 15,
    );
    const policy = SchedulePolicy(ascentRate: 10);

    test('the end of the first deco stop, counted from loop failure with the '
        'problem-solving hold', () {
      // 40 m to the 21 m stop at 10 m/min: 114 s; stop 120 s.
      final phases = base.withFirstDecoStopEnd(
        const [
          DecoStop(depthMeters: 21, durationSeconds: 120),
          DecoStop(depthMeters: 18, durationSeconds: 60),
        ],
        fromDepth: 40,
        holdSeconds: 60,
        policy: policy,
      );
      expect(phases.stressedUntilSeconds, 60 + 114 + 120);
    });

    test('a stop held only to switch gas is not the first deco stop', () {
      final phases = base.withFirstDecoStopEnd(
        const [
          DecoStop(depthMeters: 21, durationSeconds: 60, isGasSwitchOnly: true),
          DecoStop(depthMeters: 12, durationSeconds: 120),
        ],
        fromDepth: 40,
        holdSeconds: 0,
        policy: policy,
      );
      // 40 -> 21: 114 s, switch stop 60 s, 21 -> 12: 54 s, stop 120 s.
      expect(phases.stressedUntilSeconds, 114 + 60 + 54 + 120);
    });

    test('no deco stop leaves the stressed RMV to the surface', () {
      final phases = base.withFirstDecoStopEnd(
        const [],
        fromDepth: 20,
        holdSeconds: 60,
        policy: policy,
      );
      expect(phases.stressedUntilSeconds, isNull);
    });
  });

  group('bailoutSpanLiters', () {
    test('each side of the hypercapnia boundary is charged at its own mean '
        'depth on a travel leg, not the whole leg midpoint', () {
      // 30 m to 0 m over 60 s, boundary at 30 s: the hypercapnia half runs
      // 30 m to 15 m (mean 22.5 m), the stressed half 15 m to 0 m (7.5 m).
      final liters = bailoutSpanLiters(
        startSecondsSinceBailout: 0,
        durationSeconds: 60,
        fromDepth: 30,
        toDepth: 0,
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 100,
          hypercapniaSeconds: 30,
          stressedAmv: 40,
          decoAmv: 15,
        ),
        environment: environment,
      );
      expect(
        liters,
        closeTo(
          100 * 0.5 * environment.pressureAtDepth(22.5) +
              40 * 0.5 * environment.pressureAtDepth(7.5),
          1e-9,
        ),
      );
    });

    test('a span entirely past the hypercapnia boundary is charged at its '
        'mean depth', () {
      final liters = bailoutSpanLiters(
        startSecondsSinceBailout: 600,
        durationSeconds: 120,
        fromDepth: 21,
        toDepth: 9,
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 100,
          hypercapniaSeconds: 300,
          stressedAmv: 40,
          decoAmv: 15,
        ),
        environment: environment,
      );
      expect(liters, closeTo(40 * 2 * environment.pressureAtDepth(15), 1e-9));
    });

    test('a span across both boundaries is split into three portions, each '
        'at its own mean depth', () {
      // 60 s at a 12 m stop, hypercapnia ends 20 s in, stressed 40 s in.
      final liters = bailoutSpanLiters(
        startSecondsSinceBailout: 100,
        durationSeconds: 60,
        fromDepth: 12,
        toDepth: 12,
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 60,
          hypercapniaSeconds: 120,
          stressedAmv: 30,
          decoAmv: 15,
          stressedUntilSeconds: 140,
        ),
        environment: environment,
      );
      final bar = environment.pressureAtDepth(12);
      expect(liters, closeTo((60 * 20 + 30 * 20 + 15 * 20) / 60.0 * bar, 1e-9));
    });

    test('a span past the first deco stop is charged at the deco RMV', () {
      final liters = bailoutSpanLiters(
        startSecondsSinceBailout: 1000,
        durationSeconds: 120,
        fromDepth: 6,
        toDepth: 6,
        phases: const BailoutRmvPhases(
          hypercapniaAmv: 60,
          hypercapniaSeconds: 240,
          stressedAmv: 30,
          decoAmv: 15,
          stressedUntilSeconds: 900,
        ),
        environment: environment,
      );
      expect(liters, closeTo(15 * 2 * environment.pressureAtDepth(6), 1e-9));
    });
  });
}
