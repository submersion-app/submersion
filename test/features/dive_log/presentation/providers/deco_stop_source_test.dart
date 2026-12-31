import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

ProfileAnalysis _analysis({
  required List<double> ceilingCurve,
  required List<double> decoStopCurve,
}) {
  return ProfileAnalysis(
    ascentRates: const [],
    ascentRateStats: const AscentRateStats(
      maxAscentRate: 0,
      maxDescentRate: 0,
      averageAscentRate: 0,
      averageDescentRate: 0,
      violationCount: 0,
      criticalViolationCount: 0,
      timeInViolation: 0,
    ),
    ascentRateViolations: const [],
    events: const [],
    ceilingCurve: ceilingCurve,
    ndlCurve: const [],
    decoStatuses: const [],
    o2Exposure: const O2Exposure(otu: 0),
    ppO2Curve: const [],
    decoStopCurve: decoStopCurve,
    maxDepth: 0,
    averageDepth: 0,
    maxDepthTimestamp: 0,
    durationSeconds: 0,
  );
}

DiveProfilePoint _point({required int timestamp, double? ceiling}) {
  return DiveProfilePoint(timestamp: timestamp, depth: 30, ceiling: ceiling);
}

void main() {
  group('deco stop source resolution', () {
    test('calculated source keeps the quantized curve', () {
      final profile = [
        _point(timestamp: 0, ceiling: 4.5),
        _point(timestamp: 10, ceiling: 4.5),
      ];
      final (result, sources) = overlayComputerDecoData(
        _analysis(ceilingCurve: [4.2, 4.2], decoStopCurve: [6.0, 6.0]),
        profile,
        decoStopSource: MetricDataSource.calculated,
      );

      expect(result.decoStopCurve, [6.0, 6.0]);
      expect(sources.decoStopActual, MetricDataSource.calculated);
    });

    test('calculated source is unaffected by a computer ceiling source', () {
      // Regression guard: selecting "computer" for the ceiling line must not
      // change the band when the band is set to calculated.
      final profile = [
        _point(timestamp: 0, ceiling: 4.5),
        _point(timestamp: 10, ceiling: 4.5),
      ];
      final (result, _) = overlayComputerDecoData(
        _analysis(ceilingCurve: [4.2, 4.2], decoStopCurve: [6.0, 6.0]),
        profile,
        ceilingSource: MetricDataSource.computer,
        decoStopSource: MetricDataSource.calculated,
      );

      expect(result.decoStopCurve, [6.0, 6.0]);
    });

    test('computer source uses raw DC stop depths without rounding', () {
      // 4.5 m is a legitimate non-3m stop on some computers and must survive.
      final profile = [
        _point(timestamp: 0, ceiling: 4.5),
        _point(timestamp: 10, ceiling: 3.0),
      ];
      final (result, sources) = overlayComputerDecoData(
        _analysis(ceilingCurve: [4.2, 2.1], decoStopCurve: [6.0, 3.0]),
        profile,
        decoStopSource: MetricDataSource.computer,
      );

      expect(result.decoStopCurve, [4.5, 3.0]);
      expect(sources.decoStopActual, MetricDataSource.computer);
    });

    test('computer source treats a missing DC ceiling as no obligation', () {
      final profile = [
        _point(timestamp: 0, ceiling: 6.0),
        _point(timestamp: 10, ceiling: null),
      ];
      final (result, _) = overlayComputerDecoData(
        _analysis(ceilingCurve: [4.2, 4.2], decoStopCurve: [6.0, 6.0]),
        profile,
        decoStopSource: MetricDataSource.computer,
      );

      expect(result.decoStopCurve, [6.0, 0.0]);
    });
  });

  group('a dive without recorded stops (#5288)', () {
    final calculated = _analysis(
      ceilingCurve: [0, 4.2, 4.2, 0],
      decoStopCurve: [0, 6.0, 6.0, 0],
    );

    final profiles = {
      // A Shearwater on a no-deco dive: an NDL throughout, zero until the
      // first one is computed.
      'an NDL and no stop': [
        for (final (i, ndl) in [0, 180, 120, 360].indexed)
          DiveProfilePoint(timestamp: i * 10, depth: 28, ndl: ndl, decoType: 0),
      ],
      'a safety stop': [
        for (final (i, ndl) in [180, 120, 360].indexed)
          DiveProfilePoint(timestamp: i * 10, depth: 28, ndl: ndl, decoType: 0),
        const DiveProfilePoint(timestamp: 30, depth: 5, ndl: 0, decoType: 1),
      ],
      'a no-deco flag alone': [
        for (var i = 0; i < 4; i++)
          DiveProfilePoint(timestamp: i * 10, depth: 28, ndl: 0, decoType: 0),
      ],
      'a TTS and no stop': [
        for (var i = 0; i < 4; i++)
          DiveProfilePoint(timestamp: i * 10, depth: 28, tts: 180),
      ],
    };

    final withoutStopInfo = {
      // The Cressi Leonardo flags deco but never says how deep the stop is.
      'a deco flag without a depth': [
        for (final (i, type) in [0, 2, 2, 0].indexed)
          DiveProfilePoint(
            timestamp: i * 10,
            depth: 28,
            ndl: 0,
            ceiling: type == 2 ? 0 : null,
            decoType: type,
          ),
      ],
      'a deep stop flag without a depth': [
        for (final (i, type) in [0, 3, 3, 0].indexed)
          DiveProfilePoint(
            timestamp: i * 10,
            depth: 28,
            ndl: 0,
            decoType: type,
          ),
      ],
      'a deco state the app does not know': [
        for (var i = 0; i < 4; i++)
          DiveProfilePoint(timestamp: i * 10, depth: 28, decoType: 7),
      ],
      'nothing but depth': [
        for (var i = 0; i < 4; i++) _point(timestamp: i * 10),
      ],
      'only zero placeholders': [
        for (var i = 0; i < 4; i++)
          DiveProfilePoint(
            timestamp: i * 10,
            depth: 28,
            ndl: 0,
            ceiling: 0,
            tts: 0,
          ),
      ],
    };

    for (final MapEntry(key: name, value: profile) in withoutStopInfo.entries) {
      test('$name: shows the calculated stops and says so', () {
        final (result, sources) = overlayComputerDecoData(
          calculated,
          profile,
          decoStopSource: MetricDataSource.computer,
        );

        expect(result.decoStopCurve, calculated.decoStopCurve);
        expect(sources.decoStopActual, MetricDataSource.calculated);
        expect(result.hasComputerStopInfo, isFalse);
        expect(result.computerStopsWithCalculatedCeiling, isFalse);
        expect(result.decoStopCurveWithFallback, calculated.decoStopCurve);
      });
    }

    for (final MapEntry(key: name, value: profile) in profiles.entries) {
      test('$name: draws no stops, figures keep the calculated ones', () {
        final (result, sources) = overlayComputerDecoData(
          calculated,
          profile,
          decoStopSource: MetricDataSource.computer,
        );

        expect(result.decoStopCurve, [0.0, 0.0, 0.0, 0.0]);
        expect(sources.decoStopActual, MetricDataSource.computer);
        expect(result.hasComputerStopInfo, isTrue);
        expect(result.ceilingCurve, calculated.ceilingCurve);
        expect(result.computerStopsWithCalculatedCeiling, isTrue);
        expect(result.decoStopCurveWithFallback, calculated.decoStopCurve);
        expect(
          result.copyWith(events: const []).decoStopCurveWithFallback,
          calculated.decoStopCurve,
        );
      });
    }

    test('the calculated source keeps the calculated stops', () {
      final (result, sources) = overlayComputerDecoData(
        calculated,
        profiles['an NDL and no stop']!,
        decoStopSource: MetricDataSource.calculated,
      );

      expect(result.decoStopCurve, calculated.decoStopCurve);
      expect(result.decoStopCurveWithFallback, calculated.decoStopCurve);
      expect(sources.decoStopActual, MetricDataSource.calculated);
    });

    test('recorded stops need no fallback', () {
      final (result, _) = overlayComputerDecoData(calculated, [
        for (final (i, stop) in [0.0, 3.0, 3.0, 0.0].indexed)
          _point(timestamp: i * 10, ceiling: stop),
      ], decoStopSource: MetricDataSource.computer);

      expect(result.decoStopCurve, [0.0, 3.0, 3.0, 0.0]);
      expect(result.decoStopCurveWithFallback, [0.0, 3.0, 3.0, 0.0]);
    });
  });

  group('computer stops under a calculated ceiling (#2552)', () {
    final recorded = [
      _point(timestamp: 0, ceiling: 6.0),
      _point(timestamp: 10, ceiling: 3.0),
    ];
    final calculated = _analysis(
      ceilingCurve: [4.2, 2.1],
      decoStopCurve: [6.0, 3.0],
    );

    test('flags the two models when the band comes from the computer', () {
      final (result, _) = overlayComputerDecoData(
        calculated,
        recorded,
        decoStopSource: MetricDataSource.computer,
      );

      expect(result.ceilingCurve, [4.2, 2.1]);
      expect(result.computerStopsWithCalculatedCeiling, isTrue);
    });

    test('does not flag a calculated band', () {
      final (result, _) = overlayComputerDecoData(
        calculated,
        recorded,
        decoStopSource: MetricDataSource.calculated,
      );

      expect(result.computerStopsWithCalculatedCeiling, isFalse);
    });

    test('does not flag a ceiling line that also reads the computer', () {
      final (result, _) = overlayComputerDecoData(
        calculated,
        recorded,
        ceilingSource: MetricDataSource.computer,
        decoStopSource: MetricDataSource.computer,
      );

      expect(result.ceilingCurve, [6.0, 3.0]);
      expect(result.computerStopsWithCalculatedCeiling, isFalse);
    });

    test('survives a later copy of the analysis', () {
      final (result, _) = overlayComputerDecoData(
        calculated,
        recorded,
        decoStopSource: MetricDataSource.computer,
      );

      expect(
        result.copyWith(events: const []).computerStopsWithCalculatedCeiling,
        isTrue,
      );
    });
  });
}
