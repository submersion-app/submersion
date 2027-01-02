import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';

void main() {
  group('ProfileAnalysisService cumulative support', () {
    late ProfileAnalysisService service;

    setUp(() {
      service = ProfileAnalysisService(gfLow: 1.0, gfHigh: 1.0);
    });

    test('non-scuba modes return no decompression profile', () {
      for (final mode in [
        DiveMode.gauge,
        DiveMode.freedive,
        DiveMode.snorkeling,
        DiveMode.unspecified,
      ]) {
        final result = service.analyze(
          diveId: mode.name,
          depths: const [0, 10, 0],
          timestamps: const [0, 60, 120],
          diveMode: mode,
        );
        expect(result.decoStatuses, isEmpty, reason: mode.name);
        expect(result.ppO2Curve, isEmpty, reason: mode.name);
      }
    });

    test('replayDecoStatuses skips non-scuba modes before replaying', () {
      for (final mode in [
        DiveMode.gauge,
        DiveMode.freedive,
        DiveMode.snorkeling,
        DiveMode.unspecified,
      ]) {
        expect(
          service
              .replayDecoStatuses(
                depths: const [0, 10, 0],
                timestamps: const [0, 60, 120],
                diveMode: mode,
              )
              .toList(),
          isEmpty,
          reason: mode.name,
        );
      }
    });

    test(
      'analyze with startCompartments should produce shorter NDL than fresh',
      () {
        // Create pre-loaded compartments from a simulated first dive
        final preAlgorithm = BuhlmannAlgorithm(gfLow: 1.0, gfHigh: 1.0);
        preAlgorithm.calculateSegment(
          depthMeters: 30.0,
          durationSeconds: 20 * 60,
          fN2: airN2Fraction,
        );
        // 60 min surface interval
        preAlgorithm.calculateSegment(
          depthMeters: 0.0,
          durationSeconds: 60 * 60,
          fN2: airN2Fraction,
        );
        final residualCompartments = preAlgorithm.compartments;

        // Build a 30-min dive at 18m
        final depths = <double>[];
        final timestamps = <int>[];
        for (int t = 0; t <= 30 * 60; t += 60) {
          timestamps.add(t);
          depths.add(18.0);
        }

        // Analyze with residual loading
        final cumulative = service.analyze(
          diveId: 'test-cumulative',
          depths: depths,
          timestamps: timestamps,
          startCompartments: residualCompartments,
        );

        // Analyze fresh (no residual)
        final fresh = service.analyze(
          diveId: 'test-fresh',
          depths: depths,
          timestamps: timestamps,
        );

        // Last NDL value should be shorter for cumulative
        expect(
          cumulative.ndlCurve.last,
          lessThan(fresh.ndlCurve.last),
          reason: 'Cumulative tissue loading should reduce NDL',
        );
      },
    );

    test('analyze with startOtu should set otuStart on O2Exposure', () {
      final depths = <double>[];
      final timestamps = <int>[];
      for (int t = 0; t <= 30 * 60; t += 60) {
        timestamps.add(t);
        depths.add(18.0);
      }

      final result = service.analyze(
        diveId: 'test-otu',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.32, // EAN32 for meaningful OTU
        startOtu: 120.0,
      );

      expect(result.o2Exposure.otuStart, equals(120.0));
      expect(result.o2Exposure.otuDaily, equals(120.0 + result.o2Exposure.otu));
    });

    test(
      'analyze without startCompartments should use surface-saturated state',
      () {
        final depths = <double>[];
        final timestamps = <int>[];
        for (int t = 0; t <= 30 * 60; t += 60) {
          timestamps.add(t);
          depths.add(18.0);
        }

        // Two calls without startCompartments should produce identical results
        final result1 = service.analyze(
          diveId: 'test-1',
          depths: depths,
          timestamps: timestamps,
        );
        final result2 = service.analyze(
          diveId: 'test-2',
          depths: depths,
          timestamps: timestamps,
        );

        expect(result1.ndlCurve, equals(result2.ndlCurve));
      },
    );

    test(
      'analyze with wrong-length startCompartments throws ArgumentError',
      () {
        final depths = <double>[18.0, 18.0, 18.0];
        final timestamps = <int>[0, 60, 120];

        // Create a list with wrong number of compartments (5 instead of 16)
        final algorithm = BuhlmannAlgorithm(gfLow: 1.0, gfHigh: 1.0);
        final wrongCompartments = algorithm.compartments.sublist(0, 5);

        expect(
          () => service.analyze(
            diveId: 'test-wrong-length',
            depths: depths,
            timestamps: timestamps,
            startCompartments: wrongCompartments,
          ),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('$zhl16CompartmentCount'),
            ),
          ),
        );
      },
    );

    test('analyze with negative startOtu throws ArgumentError', () {
      final depths = <double>[18.0, 18.0, 18.0];
      final timestamps = <int>[0, 60, 120];

      expect(
        () => service.analyze(
          diveId: 'test-negative-otu',
          depths: depths,
          timestamps: timestamps,
          startOtu: -10.0,
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('non-negative'),
          ),
        ),
      );
    });

    test('CCR: measured loop ppO2 drives CNS', () {
      // Deep CCR dive on a 50% diluent. The measured loop ppO2 (~1.2 bar from
      // the O2 cells) must drive CNS, never the OC depth x FO2 of the diluent
      // (which would inflate ppO2 to ~2.5 bar at 40m).
      final depths = <double>[];
      final timestamps = <int>[];
      for (int t = 0; t <= 40 * 60; t += 60) {
        timestamps.add(t);
        depths.add(40.0);
      }
      final measuredPpO2 = List<double>.filled(depths.length, 1.2);

      final withCells = service.analyze(
        diveId: 'ccr-with-cells',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.5,
        diveMode: DiveMode.ccr,
        rebreatherPpO2Curve: measuredPpO2,
      );

      // ppO2 comes from the measured curve, not depth x FO2 (which is 2.5).
      expect(withCells.ppO2Curve.last, closeTo(1.2, 1e-9));
      // 40 min at ppO2 1.2 bar -> ~210-min NOAA limit -> ~19% CNS.
      expect(withCells.o2Exposure.cnsEnd, closeTo(40 / 210 * 100, 1.0));
      expect(
        withCells.cnsCurve!.last,
        closeTo(withCells.o2Exposure.cnsEnd, 1e-6),
      );
    });

    test('CCR: no loop ppO2 data never falls back to OC depth x FO2', () {
      // No cells, no measured ppO2, no setpoint. The CCR ppO2 must not be
      // computed as depth x diluent-FO2 (that would read 2.5 bar at 40m and
      // fabricate a large CNS); it stays unknown (zero) instead.
      final depths = <double>[];
      final timestamps = <int>[];
      for (int t = 0; t <= 40 * 60; t += 60) {
        timestamps.add(t);
        depths.add(40.0);
      }

      final result = service.analyze(
        diveId: 'ccr-no-ppo2',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.5,
        diveMode: DiveMode.ccr,
      );

      expect(result.ppO2Curve.every((v) => v == 0.0), isTrue);
      expect(result.o2Exposure.cnsEnd, 0.0);
    });

    test('CCR: only-low setpoint is used as a constant ppO2', () {
      final depths = <double>[];
      final timestamps = <int>[];
      for (int t = 0; t <= 40 * 60; t += 60) {
        timestamps.add(t);
        depths.add(40.0);
      }

      final result = service.analyze(
        diveId: 'ccr-low-sp-only',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.5,
        diveMode: DiveMode.ccr,
        setpointLow: 0.7,
      );

      // Constant 0.7 bar everywhere (no depth-phased switch without a high sp),
      // never the OC 2.5 bar.
      expect(result.ppO2Curve.every((v) => v == 0.7), isTrue);
    });

    test('single gas segment matches single-gas analysis', () {
      final depths = <double>[];
      final timestamps = <int>[];
      for (int t = 0; t <= 20 * 60; t += 60) {
        timestamps.add(t);
        depths.add(24.0);
      }

      final legacy = service.analyze(
        diveId: 'legacy-single-gas',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.21,
      );

      final segmented = service.analyze(
        diveId: 'segmented-single-gas',
        depths: depths,
        timestamps: timestamps,
        gasSegments: const [
          ProfileGasSegment(startTimestamp: 0, fN2: airN2Fraction, fHe: 0.0),
        ],
      );

      expect(segmented.ndlCurve.length, equals(legacy.ndlCurve.length));
      for (int i = 0; i < legacy.ndlCurve.length; i++) {
        expect(
          segmented.ndlCurve[i],
          closeTo(legacy.ndlCurve[i], 1),
          reason: 'Single-gas segmented analysis should match legacy path',
        );
        expect(
          segmented.ceilingCurve[i],
          closeTo(legacy.ceilingCurve[i], 0.001),
        );
        expect(segmented.ttsCurve![i], closeTo(legacy.ttsCurve![i], 1));
      }
    });

    test('switching to EAN32 reduces decompression burden versus all air', () {
      final depths = <double>[];
      final timestamps = <int>[];

      for (int t = 0; t <= 15 * 60; t += 60) {
        timestamps.add(t);
        depths.add(30.0);
      }
      for (int t = 16 * 60; t <= 25 * 60; t += 60) {
        timestamps.add(t);
        depths.add(6.0);
      }

      final allAir = service.analyze(
        diveId: 'all-air',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.21,
      );

      final switched = service.analyze(
        diveId: 'air-to-ean32',
        depths: depths,
        timestamps: timestamps,
        gasSegments: const [
          ProfileGasSegment(startTimestamp: 0, fN2: airN2Fraction, fHe: 0.0),
          ProfileGasSegment(startTimestamp: 16 * 60, fN2: 0.68, fHe: 0.0),
        ],
      );

      expect(
        switched.decoStatuses.last.compartments.first.currentPN2,
        lessThan(allAir.decoStatuses.last.compartments.first.currentPN2),
      );
      expect(
        switched.ceilingCurve.last,
        lessThanOrEqualTo(allAir.ceilingCurve.last),
      );
      expect(switched.ttsCurve!.last, lessThanOrEqualTo(allAir.ttsCurve!.last));
      expect(
        switched.ndlCurve.last,
        greaterThanOrEqualTo(allAir.ndlCurve.last),
      );
    });

    test('gas switches also affect ppO2 and CNS for OC dives', () {
      final depths = <double>[];
      final timestamps = <int>[];

      for (int t = 0; t <= 15 * 60; t += 60) {
        timestamps.add(t);
        depths.add(30.0);
      }
      for (int t = 16 * 60; t <= 25 * 60; t += 60) {
        timestamps.add(t);
        depths.add(6.0);
      }

      final allAir = service.analyze(
        diveId: 'all-air-o2',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.21,
      );

      final switched = service.analyze(
        diveId: 'air-to-ean32-o2',
        depths: depths,
        timestamps: timestamps,
        gasSegments: const [
          ProfileGasSegment(startTimestamp: 0, fN2: airN2Fraction, fHe: 0.0),
          ProfileGasSegment(startTimestamp: 16 * 60, fN2: 0.68, fHe: 0.0),
        ],
      );

      expect(
        switched.ppO2Curve[10],
        closeTo(allAir.ppO2Curve[10], 0.001),
        reason: 'Pre-switch ppO2 should match',
      );
      expect(
        switched.ppO2Curve.last,
        greaterThan(allAir.ppO2Curve.last),
        reason: 'EAN32 stop gas should raise ppO2 at 6m',
      );
      expect(
        switched.cnsCurve!.last,
        greaterThan(allAir.cnsCurve!.last),
        reason: 'Higher-O2 stop gas should accumulate more CNS',
      );
    });

    test(
      'switch inside a sparse interval changes ppO2 and CNS at the correct timestamp',
      () {
        final sparse = service.analyze(
          diveId: 'sparse-gas-switch',
          depths: const [0.0, 30.0, 30.0],
          timestamps: const [0, 120, 1320],
          gasSegments: const [
            ProfileGasSegment(startTimestamp: 0, fN2: airN2Fraction, fHe: 0.0),
            ProfileGasSegment(startTimestamp: 720, fN2: 0.68, fHe: 0.0),
          ],
        );

        final explicitBoundary = service.analyze(
          diveId: 'explicit-gas-switch',
          depths: const [0.0, 30.0, 30.0, 30.0],
          timestamps: const [0, 120, 720, 1320],
          gasSegments: const [
            ProfileGasSegment(startTimestamp: 0, fN2: airN2Fraction, fHe: 0.0),
            ProfileGasSegment(startTimestamp: 720, fN2: 0.68, fHe: 0.0),
          ],
        );

        expect(
          sparse.o2Exposure.cnsEnd,
          closeTo(explicitBoundary.o2Exposure.cnsEnd, 0.001),
        );
        expect(
          sparse.otuCurve!.last,
          closeTo(explicitBoundary.otuCurve!.last, 0.001),
        );
      },
    );
  });

  group('Safety stop detection', () {
    late ProfileAnalysisService service;

    setUp(() {
      service = ProfileAnalysisService(gfLow: 1.0, gfHigh: 1.0);
    });

    /// Build a dive profile: descend to [maxDepth] over 2 min, hold for
    /// [bottomMinutes], ascend and pause at [stopDepth] for
    /// [stopMinutes], then surface over 1 min. 1-second sample interval.
    ({List<double> depths, List<int> timestamps}) buildDiveProfile({
      required double maxDepth,
      int bottomMinutes = 10,
      double stopDepth = 5.0,
      int stopMinutes = 3,
    }) {
      final depths = <double>[];
      final timestamps = <int>[];
      var t = 0;

      // Descent: 2 minutes to maxDepth
      for (var s = 0; s <= 120; s++) {
        timestamps.add(t);
        depths.add(maxDepth * s / 120.0);
        t++;
      }

      // Bottom time
      for (var s = 0; s < bottomMinutes * 60; s++) {
        timestamps.add(t);
        depths.add(maxDepth);
        t++;
      }

      // Ascent to stop depth: 1 minute
      for (var s = 0; s <= 60; s++) {
        timestamps.add(t);
        depths.add(maxDepth - (maxDepth - stopDepth) * s / 60.0);
        t++;
      }

      // Hold at stop depth
      for (var s = 0; s < stopMinutes * 60; s++) {
        timestamps.add(t);
        depths.add(stopDepth);
        t++;
      }

      // Surface: 1 minute
      for (var s = 0; s <= 60; s++) {
        timestamps.add(t);
        depths.add(stopDepth * (1 - s / 60.0));
        t++;
      }

      return (depths: depths, timestamps: timestamps);
    }

    List<ProfileEvent> safetyStopEvents(ProfileAnalysis result) {
      return result.events
          .where(
            (e) =>
                e.eventType == ProfileEventType.safetyStopStart ||
                e.eventType == ProfileEventType.safetyStopEnd,
          )
          .toList();
    }

    group('max depth gate', () {
      test('shallow dive at 5m produces no safety stop events', () {
        final profile = buildDiveProfile(maxDepth: 5.0, stopDepth: 4.0);
        final result = service.analyze(
          diveId: 'shallow',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        expect(safetyStopEvents(result), isEmpty);
      });

      test('dive at exactly 10m with stop produces safety stop events', () {
        final profile = buildDiveProfile(maxDepth: 10.0);
        final result = service.analyze(
          diveId: 'threshold',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        expect(safetyStopEvents(result), isNotEmpty);
      });

      test('dive at 9.9m produces no safety stop events', () {
        final profile = buildDiveProfile(maxDepth: 9.9);
        final result = service.analyze(
          diveId: 'below-threshold',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        expect(safetyStopEvents(result), isEmpty);
      });
    });

    group('ascent-phase restriction', () {
      test('stop during descent is not detected', () {
        // Dive that descends through 3-6m slowly (>2min), then goes to 20m
        final depths = <double>[];
        final timestamps = <int>[];
        var t = 0;

        // Slow descent through safety stop zone: 3 minutes at 4-5m
        for (var s = 0; s <= 180; s++) {
          timestamps.add(t);
          depths.add(3.0 + 2.0 * s / 180.0); // 3m -> 5m over 3 min
          t++;
        }

        // Continue descent to 20m over 1 minute
        for (var s = 1; s <= 60; s++) {
          timestamps.add(t);
          depths.add(5.0 + 15.0 * s / 60.0);
          t++;
        }

        // Bottom at 20m for 10 minutes
        for (var s = 0; s < 600; s++) {
          timestamps.add(t);
          depths.add(20.0);
          t++;
        }

        // Fast ascent to surface (no safety stop), 2 minutes
        for (var s = 0; s <= 120; s++) {
          timestamps.add(t);
          depths.add(20.0 * (1 - s / 120.0));
          t++;
        }

        final result = service.analyze(
          diveId: 'descent-stop',
          depths: depths,
          timestamps: timestamps,
        );
        expect(safetyStopEvents(result), isEmpty);
      });

      test('stop during bottom phase is not detected', () {
        final depths = <double>[];
        final timestamps = <int>[];
        var t = 0;

        // Quick descent to 20m
        for (var s = 0; s <= 60; s++) {
          timestamps.add(t);
          depths.add(20.0 * s / 60.0);
          t++;
        }

        // Bottom at 20m for 5 minutes
        for (var s = 0; s < 300; s++) {
          timestamps.add(t);
          depths.add(20.0);
          t++;
        }

        // Rise to 5m for 3 minutes (simulating bottom excursion, before max depth)
        for (var s = 0; s <= 30; s++) {
          timestamps.add(t);
          depths.add(20.0 - 15.0 * s / 30.0);
          t++;
        }
        for (var s = 0; s < 180; s++) {
          timestamps.add(t);
          depths.add(5.0);
          t++;
        }

        // Go back to 20m (this makes 20m the max depth point later)
        for (var s = 0; s <= 30; s++) {
          timestamps.add(t);
          depths.add(5.0 + 15.0 * s / 30.0);
          t++;
        }
        // Stay at 20m for 5 more minutes (max depth point is here)
        for (var s = 0; s < 300; s++) {
          timestamps.add(t);
          depths.add(20.0);
          t++;
        }

        // Ascent to surface without stop, 2 minutes
        for (var s = 0; s <= 120; s++) {
          timestamps.add(t);
          depths.add(20.0 * (1 - s / 120.0));
          t++;
        }

        final result = service.analyze(
          diveId: 'bottom-stop',
          depths: depths,
          timestamps: timestamps,
        );
        expect(safetyStopEvents(result), isEmpty);
      });

      test('stop during ascent is detected', () {
        final profile = buildDiveProfile(maxDepth: 20.0, stopDepth: 5.0);
        final result = service.analyze(
          diveId: 'ascent-stop',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        final stops = safetyStopEvents(result);
        expect(stops.length, equals(2)); // start + end
        expect(stops[0].eventType, ProfileEventType.safetyStopStart);
        expect(stops[1].eventType, ProfileEventType.safetyStopEnd);
      });
    });

    group('consolidation', () {
      /// Build a dive that descends to 20m, then ascends through the safety
      /// stop zone with [gaps] — brief excursions outside the 3-6m band.
      /// Each gap is (gapDurationSeconds, depthDuringGap).
      /// Between gaps, the diver holds at 5m for [segmentMinutes] each.
      ({List<double> depths, List<int> timestamps}) buildDiveWithGaps({
        required List<({int durationSeconds, double depth})> gaps,
        int segmentMinutes = 3,
      }) {
        final depths = <double>[];
        final timestamps = <int>[];
        var t = 0;

        // Descent to 20m: 2 minutes
        for (var s = 0; s <= 120; s++) {
          timestamps.add(t);
          depths.add(20.0 * s / 120.0);
          t++;
        }

        // Bottom at 20m: 10 minutes
        for (var s = 0; s < 600; s++) {
          timestamps.add(t);
          depths.add(20.0);
          t++;
        }

        // Ascent to 5m: 1 minute
        for (var s = 0; s <= 60; s++) {
          timestamps.add(t);
          depths.add(20.0 - 15.0 * s / 60.0);
          t++;
        }

        // First safety stop segment
        for (var s = 0; s < segmentMinutes * 60; s++) {
          timestamps.add(t);
          depths.add(5.0);
          t++;
        }

        // Gaps with stop segments between them
        for (final gap in gaps) {
          // Brief excursion outside the band
          for (var s = 0; s < gap.durationSeconds; s++) {
            timestamps.add(t);
            depths.add(gap.depth);
            t++;
          }

          // Return to safety stop depth
          for (var s = 0; s < segmentMinutes * 60; s++) {
            timestamps.add(t);
            depths.add(5.0);
            t++;
          }
        }

        // Surface: 1 minute
        for (var s = 0; s <= 60; s++) {
          timestamps.add(t);
          depths.add(5.0 * (1 - s / 60.0));
          t++;
        }

        return (depths: depths, timestamps: timestamps);
      }

      test('in-band drift (7m / 2m) keeps a single stop', () {
        // Small drifts just outside the 3-6m band are buoyancy wobble, not a
        // new stop: hysteresis keeps the segment open through them, so the
        // stop never splits. (Under the previous 30s consolidation window,
        // these 31s/45s excursions each broke the stop in two.)
        final profile = buildDiveWithGaps(
          gaps: [
            (durationSeconds: 31, depth: 7.0),
            (durationSeconds: 45, depth: 2.0),
          ],
        );
        final result = service.analyze(
          diveId: 'in-band-drift',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        final stops = safetyStopEvents(result);
        expect(stops.length, equals(2)); // one start + one end
        expect(stops[0].eventType, ProfileEventType.safetyStopStart);
        expect(stops[1].eventType, ProfileEventType.safetyStopEnd);
      });

      test('brief clear departure below the band is bridged into one', () {
        // A short re-descent past the hysteresis band (>8m) still consolidates
        // when the gap is within maxConsolidationGap.
        final profile = buildDiveWithGaps(
          gaps: [(durationSeconds: 60, depth: 10.0)],
        );
        final result = service.analyze(
          diveId: 'merge-brief-departure',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        final stops = safetyStopEvents(result);
        expect(stops.length, equals(2)); // merged into one
      });

      test('long clear departure splits into separate stops', () {
        // A sustained re-descent past the hysteresis band, beyond the
        // consolidation window, is genuinely two separate stops.
        final profile = buildDiveWithGaps(
          gaps: [(durationSeconds: 150, depth: 10.0)],
        );
        final result = service.analyze(
          diveId: 'split-long-departure',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        final stops = safetyStopEvents(result);
        expect(stops.length, equals(4)); // two starts + two ends
      });

      test('single stop with no neighbors is unchanged', () {
        final profile = buildDiveProfile(maxDepth: 20.0, stopDepth: 5.0);
        final result = service.analyze(
          diveId: 'single-stop',
          depths: profile.depths,
          timestamps: profile.timestamps,
        );
        final stops = safetyStopEvents(result);
        expect(stops.length, equals(2)); // one start + one end
      });
    });

    group('integration', () {
      test('shallow dive hovering at safety stop depths produces no stops', () {
        // Simulate the reported issue: a Perdix AI dive that stays
        // entirely at 3-6m depth with brief oscillations above and below.
        final depths = <double>[];
        final timestamps = <int>[];
        var t = 0;

        // Descent to 5m: 30 seconds
        for (var s = 0; s <= 30; s++) {
          timestamps.add(t);
          depths.add(5.0 * s / 30.0);
          t++;
        }

        // Hover at 4-5m for 30 minutes with oscillation
        for (var s = 0; s < 30 * 60; s++) {
          timestamps.add(t);
          // Oscillate between 4.0m and 5.0m
          const base = 4.5;
          final oscillation =
              1.0 * (s % 120 < 60 ? (s % 60) / 60.0 : 1.0 - (s % 60) / 60.0);
          depths.add(base + oscillation - 0.5);
          t++;
        }

        // Surface: 30 seconds
        for (var s = 0; s <= 30; s++) {
          timestamps.add(t);
          depths.add(5.0 * (1 - s / 30.0));
          t++;
        }

        final result = service.analyze(
          diveId: 'shallow-oscillating',
          depths: depths,
          timestamps: timestamps,
        );
        expect(
          safetyStopEvents(result),
          isEmpty,
          reason:
              'Shallow dive at safety stop depths should not trigger '
              'safety stop detection (max depth gate: < 10m)',
        );
      });

      test('long wavy shallow phase after a deep dive is one stop', () {
        // Reproduces the reported issue: after a proper deep phase the diver
        // spends a long shallow stretch gently oscillating across the 3m and
        // 6m band edges. This must read as a single safety stop, not a string
        // of spurious start/end pairs.
        final depths = <double>[];
        final timestamps = <int>[];
        var t = 0;

        // Descent to 20m: 1 minute
        for (var s = 0; s <= 60; s++) {
          timestamps.add(t);
          depths.add(20.0 * s / 60.0);
          t++;
        }
        // Bottom at 20m: 5 minutes
        for (var s = 0; s < 300; s++) {
          timestamps.add(t);
          depths.add(20.0);
          t++;
        }
        // Ascent to ~4.5m: 1 minute
        for (var s = 0; s <= 60; s++) {
          timestamps.add(t);
          depths.add(20.0 - 15.5 * s / 60.0);
          t++;
        }
        // 15 minutes oscillating 2.5m..6.5m (crossing both band edges)
        for (var s = 0; s < 15 * 60; s++) {
          timestamps.add(t);
          final phase = (s % 120) / 120.0; // 2-minute period
          final tri = phase < 0.5 ? phase * 2 : 2 - phase * 2; // 0..1..0
          depths.add(2.5 + 4.0 * tri); // 2.5m .. 6.5m
          t++;
        }
        // Surface: 30 seconds
        for (var s = 0; s <= 30; s++) {
          timestamps.add(t);
          depths.add(2.5 * (1 - s / 30.0));
          t++;
        }

        final result = service.analyze(
          diveId: 'wavy-shallow',
          depths: depths,
          timestamps: timestamps,
        );
        final stops = safetyStopEvents(result);
        expect(
          stops.length,
          equals(2),
          reason: 'an oscillating shallow phase should be a single safety stop',
        );
      });
    });
  });

  group('gauge dive mode', () {
    test(
      'gauge returns profile-only analysis: no deco/ppO2/tox, keeps ascent',
      () {
        final service = ProfileAnalysisService();
        // 40 m for 30 min then a fast ascent -- on air this would show deco.
        final depths = <double>[0, 20, 40, 40, 40, 40, 40, 20, 0];
        final timestamps = <int>[0, 60, 120, 600, 1200, 1800, 1810, 1850, 1900];

        final gauge = service.analyze(
          diveId: 'g1',
          depths: depths,
          timestamps: timestamps,
          diveMode: DiveMode.gauge,
        );

        // No decompression / O2 toxicity / gas curves.
        expect(gauge.ceilingCurve, isEmpty);
        expect(gauge.ndlCurve, isEmpty);
        expect(gauge.decoStatuses, isEmpty);
        expect(gauge.ppO2Curve, isEmpty);
        expect(gauge.hasCnsData, isFalse);
        expect(gauge.hasModData, isFalse);
        expect(gauge.hasDensityData, isFalse);
        expect(gauge.o2Exposure.cnsEnd, 0.0);
        // Still surfaces depth/time-derived data for the profile chart.
        expect(gauge.maxDepth, 40);
        expect(gauge.ascentRates, isNotEmpty);
      },
    );
  });

  group('CCR gas segments drive deco (issue #455)', () {
    // 44 m for ~40 min on an air-diluent loop at setpoint 1.3, first tank EAN40.
    // Effective loop fN2 at 44 m is ~0.76 vs EAN40's 0.60, so the loop loads
    // MORE nitrogen than the legacy open-circuit first-tank model.
    const depths = [0.0, 44.0, 44.0, 44.0, 44.0, 0.0];
    const timestamps = [0, 180, 900, 1800, 2400, 2700];

    test('setpoint segments change deco output vs legacy first-tank model', () {
      final service = ProfileAnalysisService(gfLow: 0.45, gfHigh: 0.75);

      // The bug's model, spelled out: open circuit on the first tank, EAN40.
      // A CCR dive with no loop schedule no longer falls back to it; its
      // tissue loading is withheld instead (issue #2593).
      final legacy = service.analyze(
        diveId: 'ccr-legacy',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.40,
      );
      final loop = service.analyze(
        diveId: 'ccr-loop',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: 0.40,
        diveMode: DiveMode.ccr,
        setpointHigh: 1.3,
        gasSegments: const [
          ProfileGasSegment(startTimestamp: 0, fN2: 0.79, setpoint: 1.3),
        ],
      );

      // In deco at the last bottom sample under both models.
      expect(loop.ndlCurve[4], -1);
      // The loop loads more inert gas at 44 m than OC EAN40, so the obligation
      // is LARGER than the legacy understated value.
      expect(loop.ttsCurve![4], greaterThan(legacy.ttsCurve![4]));
      // And the curves genuinely came from the segment path.
      expect(loop.ttsCurve, isNot(equals(legacy.ttsCurve)));
    });

    test(
      'CCR CNS/OTU still come from the resolved ppO2 curve, not OC metrics',
      () {
        final service = ProfileAnalysisService(gfLow: 0.45, gfHigh: 0.75);
        final ppO2Curve = List<double>.filled(depths.length, 1.3);
        final analysis = service.analyze(
          diveId: 'ccr-cns',
          depths: depths,
          timestamps: timestamps,
          o2Fraction: 0.40,
          diveMode: DiveMode.ccr,
          setpointHigh: 1.3,
          gasSegments: const [
            ProfileGasSegment(startTimestamp: 0, fN2: 0.79, setpoint: 1.3),
          ],
          rebreatherPpO2Curve: ppO2Curve,
        );
        expect(analysis.ppO2Curve, ppO2Curve);
        expect(analysis.o2Exposure.maxPpO2, closeTo(1.3, 0.001));
      },
    );
  });

  group('CCR display curves come from the loop (issue #579)', () {
    // Same dive as #455: 44 m on an air-diluent loop at setpoint 1.3 with an
    // EAN40 first tank. At 44 m (5.4 bar) the loop's inspired inert gas is
    // 5.4 - 1.3 = 4.1 bar, all nitrogen for an air diluent.
    const depths = [0.0, 44.0, 44.0, 44.0, 44.0, 0.0];
    const timestamps = [0, 180, 900, 1800, 2400, 2700];
    const airDiluent = [
      ProfileGasSegment(startTimestamp: 0, fN2: 0.79, setpoint: 1.3),
    ];

    ProfileAnalysis analyzeLoop({
      List<ProfileGasSegment>? gasSegments = airDiluent,
      List<double>? ppO2Curve,
      double o2Fraction = 0.40,
      double heFraction = 0.0,
    }) {
      return ProfileAnalysisService(gfLow: 0.45, gfHigh: 0.75).analyze(
        diveId: 'ccr-display',
        depths: depths,
        timestamps: timestamps,
        o2Fraction: o2Fraction,
        heFraction: heFraction,
        diveMode: DiveMode.ccr,
        setpointHigh: 1.3,
        gasSegments: gasSegments,
        rebreatherPpO2Curve: ppO2Curve,
      );
    }

    test('ppN2 is ambient minus loop ppO2, not first-tank fN2 x ambient', () {
      final analysis = analyzeLoop(
        ppO2Curve: List<double>.filled(depths.length, 1.3),
      );
      // Loop: 5.4 - 1.3 = 4.1 bar. First-tank EAN40 would give 5.4 x 0.60.
      expect(analysis.ppN2Curve![2], closeTo(4.1, 0.001));
    });

    test('ppN2 follows the measured loop ppO2, not the segment setpoint', () {
      final analysis = analyzeLoop(
        ppO2Curve: List<double>.filled(depths.length, 1.1),
      );
      expect(analysis.ppN2Curve![2], closeTo(4.3, 0.001));
    });

    test('ppN2 uses the setpoint when no loop ppO2 was measured', () {
      final analysis = analyzeLoop();
      expect(analysis.ppN2Curve![2], closeTo(4.1, 0.001));
    });

    test('ppN2 is zero at the surface when the setpoint exceeds ambient', () {
      final analysis = analyzeLoop(
        ppO2Curve: List<double>.filled(depths.length, 1.3),
      );
      // The loop cannot hold 1.3 bar at 1.0 bar ambient: ppO2 clamps to
      // ambient and no inert gas is inspired.
      expect(analysis.ppN2Curve![0], closeTo(0.0, 0.001));
    });

    test('gas density weighs the loop partial pressures', () {
      final analysis = analyzeLoop(
        ppO2Curve: List<double>.filled(depths.length, 1.3),
      );
      // (1.3 x 32 + 4.1 x 28) / 24.04 g/L at 44 m.
      expect(analysis.densityCurve![2], closeTo(6.506, 0.001));
      // Pure O2 loop at the surface: 32 / 24.04.
      expect(analysis.densityCurve![0], closeTo(1.331, 0.001));
    });

    test('MOD is the diluent MOD, not the first tank MOD', () {
      final analysis = analyzeLoop(
        ppO2Curve: List<double>.filled(depths.length, 1.3),
      );
      // Air diluent at ppO2 1.4: (1.4 / 0.21 - 1) x 10. EAN40 would be 25 m.
      expect(analysis.modCurve![2], closeTo(56.667, 0.01));
      expect(analysis.modCurve![0], closeTo(56.667, 0.01));
    });

    test('trimix diluent splits the inert gas by its He:N2 ratio', () {
      final analysis = analyzeLoop(
        gasSegments: const [
          ProfileGasSegment(
            startTimestamp: 0,
            fN2: 0.37,
            fHe: 0.45,
            setpoint: 1.3,
          ),
        ],
        ppO2Curve: List<double>.filled(depths.length, 1.3),
        o2Fraction: 0.18,
        heFraction: 0.45,
      );
      // 4.1 bar inert split 0.37:0.45.
      expect(analysis.ppN2Curve![2], closeTo(1.85, 0.001));
      expect(analysis.ppHeCurve![2], closeTo(2.25, 0.001));
      // (1.3 x 32 + 1.85 x 28 + 2.25 x 4) / 24.04 g/L.
      expect(analysis.densityCurve![2], closeTo(4.260, 0.001));
      // Diluent 18/45 MOD at ppO2 1.4.
      expect(analysis.modCurve![2], closeTo(67.778, 0.01));
    });

    test('a diluent switch moves the MOD and inert split at the switch', () {
      final analysis = analyzeLoop(
        gasSegments: const [
          ProfileGasSegment(startTimestamp: 0, fN2: 0.79, setpoint: 1.3),
          ProfileGasSegment(
            startTimestamp: 1800,
            fN2: 0.37,
            fHe: 0.45,
            setpoint: 1.3,
          ),
        ],
        ppO2Curve: List<double>.filled(depths.length, 1.3),
      );
      expect(analysis.ppN2Curve![2], closeTo(4.1, 0.001));
      expect(analysis.ppHeCurve![2], closeTo(0.0, 0.001));
      expect(analysis.modCurve![2], closeTo(56.667, 0.01));
      expect(analysis.ppN2Curve![3], closeTo(1.85, 0.001));
      expect(analysis.ppHeCurve![3], closeTo(2.25, 0.001));
      expect(analysis.modCurve![3], closeTo(67.778, 0.01));
    });

    test('an over-full diluent is renormalized, keeping its He:N2 ratio', () {
      // Import noise can hand us inert fractions summing past 1. The split
      // must still follow the recorded He:N2 ratio (0.8:0.4) rather than the
      // clipped one, and the diluent has no O2 left for a MOD.
      final analysis = analyzeLoop(
        gasSegments: const [
          ProfileGasSegment(
            startTimestamp: 0,
            fN2: 0.8,
            fHe: 0.4,
            setpoint: 1.3,
          ),
        ],
        ppO2Curve: List<double>.filled(depths.length, 1.3),
      );
      // 4.1 bar inert split 2:1.
      expect(analysis.ppN2Curve![2], closeTo(4.1 * 2 / 3, 0.001));
      expect(analysis.ppHeCurve![2], closeTo(4.1 / 3, 0.001));
      expect(analysis.modCurve![2], 0.0);
    });

    test('a sample with no loop ppO2 breathes the diluent open-circuit', () {
      // A zero in the resolved curve means the loop ppO2 is unknown at that
      // sample. Treating it as a real 0 bar would report a hypoxic loop with
      // all of ambient as inert gas; instead the sample falls back to the
      // diluent's open-circuit fractions.
      final ppO2Curve = List<double>.filled(depths.length, 1.3)..[2] = 0.0;
      final analysis = analyzeLoop(ppO2Curve: ppO2Curve);
      // Air diluent at 44 m: 5.4 x 0.79.
      expect(analysis.ppN2Curve![2], closeTo(5.4 * 0.79, 0.001));
      // The neighbouring samples still follow the loop.
      expect(analysis.ppN2Curve![3], closeTo(4.1, 0.001));
    });

    test('no loop information withholds the inert-gas curves', () {
      final analysis = analyzeLoop(gasSegments: null);
      // No setpoint segments and no measured ppO2: the loop cannot be
      // modeled. The first tank's open-circuit fractions are not the loop's,
      // so ppN2 and density are withheld rather than drawn from them (issue
      // #2593). MOD is a property of the recorded gas and stays.
      expect(analysis.tissueLoadingWithheld, isTrue);
      expect(analysis.hasPpN2Data, isFalse);
      expect(analysis.hasDensityData, isFalse);
      expect(analysis.modCurve![2], closeTo(25.0, 0.01));
    });
  });
}
