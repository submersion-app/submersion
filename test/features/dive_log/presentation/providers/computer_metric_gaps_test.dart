import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/deco_type.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

/// On DC the profile shows what the computer recorded and nothing else:
/// gaps stay empty, while the curves the figures read keep them filled
/// (#5299).
void main() {
  late List<DiveProfilePoint> profile;
  late ProfileAnalysis base;

  setUp(() {
    profile = List.generate(
      120,
      (i) => DiveProfilePoint(timestamp: i * 10, depth: i < 110 ? 30.0 : 3.0),
    );
    base = ProfileAnalysisService(gfLow: 0.30, gfHigh: 0.70).analyze(
      diveId: 'gaps',
      depths: [for (final p in profile) p.depth],
      timestamps: [for (final p in profile) p.timestamp],
    );
  });

  ProfileAnalysis overlay(
    List<DiveProfilePoint> points, {
    MetricDataSource source = MetricDataSource.computer,
  }) => overlayComputerDecoData(
    base,
    points,
    ndlSource: source,
    ttsSource: source,
    cnsSource: source,
    gtrSource: source,
  ).$1;

  group('recordedComputerMetrics', () {
    test('is empty when the computer recorded none of them', () {
      final result = overlay(profile);

      expect(result.recordedComputerMetrics, isEmpty);
    });

    test('names each metric the computer recorded', () {
      final points = [
        for (final p in profile)
          p.copyWith(ndl: 600, tts: 60, cns: 4.0, rbt: 1200),
      ];

      expect(overlay(points).recordedComputerMetrics, {
        ComputerMetric.ndl,
        ComputerMetric.tts,
        ComputerMetric.cns,
        ComputerMetric.gtr,
      });
    });

    test('does not count a deco flag alone as an NDL reading', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i == 50 ? p.copyWith(decoType: kDecoTypeDecoStop) : p,
      ];

      expect(overlay(points).recordedComputerMetrics, isEmpty);
    });

    test('is the same whichever source is chosen', () {
      final points = [for (final p in profile) p.copyWith(tts: 60)];

      expect(
        overlay(
          points,
          source: MetricDataSource.calculated,
        ).recordedComputerMetrics,
        {ComputerMetric.tts},
      );
    });

    test('is null before any computer data was looked at', () {
      expect(base.recordedComputerMetrics, isNull);
    });
  });

  group('NDL on DC', () {
    test('holds a reading across the samples the computer skips', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i.isEven ? p.copyWith(ndl: 600) : p,
      ];

      final result = overlay(points);

      expect(result.displayNdlCurve[10], 600);
      expect(result.displayNdlCurve[11], 600);
      expect(result.ndlCurve[11], base.ndlCurve[11]);
    });

    test('leaves a gap of more than a minute empty', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i < 30 || i > 50 ? p.copyWith(ndl: 600) : p,
      ];

      final result = overlay(points);

      expect(result.displayNdlCurve[29], 600);
      expect(result.displayNdlCurve[40], isNull);
      expect(result.displayNdlCurve[51], 600);
      expect(result.ndlCurve[40], base.ndlCurve[40]);
    });

    test('still reads in deco where the computer reported a stop', () {
      final points = [
        for (final (i, p) in profile.indexed)
          if (i < 50)
            p.copyWith(ndl: 600)
          else if (i < 60)
            p.copyWith(decoType: kDecoTypeDecoStop)
          else
            p,
      ];

      final result = overlay(points);

      expect(result.displayNdlCurve[55], -1);
      expect(result.displayNdlCurve[70], isNull);
    });

    test('a deco flag alone keeps the calculated NDL around it', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i == 50 ? p.copyWith(ndl: 0, decoType: kDecoTypeDecoStop) : p,
      ];

      final result = overlay(points);

      expect(result.displayNdlCurve[50], -1);
      expect(result.displayNdlCurve[10], base.ndlCurve[10]);
      expect(result.ndlCurve[10], base.ndlCurve[10]);
    });

    test('a deco flag alone reads in deco on Calc too, as the options show '
        'Calc either way', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i == 50 ? p.copyWith(ndl: 0, decoType: kDecoTypeDecoStop) : p,
      ];

      final result = overlay(points, source: MetricDataSource.calculated);

      expect(result.displayNdlCurve[50], -1);
      expect(result.displayNdlCurve[10], base.ndlCurve[10]);
      // The figures keep following the diver's Calc.
      expect(result.ndlCurve, same(base.ndlCurve));
    });

    test('shows the calculated curve on Calc', () {
      final points = [for (final p in profile) p.copyWith(ndl: 600)];

      final result = overlay(points, source: MetricDataSource.calculated);

      expect(result.displayNdlCurve, same(base.ndlCurve));
    });

    test('shows the calculated curve when the computer recorded none', () {
      final result = overlay(profile);

      expect(result.displayNdlCurve, same(base.ndlCurve));
    });
  });

  group('TTS on DC', () {
    test('holds a reading across the samples the computer skips', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i.isEven ? p.copyWith(tts: 120) : p,
      ];

      final result = overlay(points);

      expect(result.displayTtsCurve![10], 120);
      expect(result.displayTtsCurve![11], 120);
      expect(result.ttsCurve![11], base.ttsCurve![11]);
    });

    test('leaves a gap of more than a minute empty', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i < 30 || i > 50 ? p.copyWith(tts: 120) : p,
      ];

      final result = overlay(points);

      expect(result.displayTtsCurve![40], isNull);
      expect(result.ttsCurve![40], base.ttsCurve![40]);
    });

    test('shows the calculated curve when the computer recorded none', () {
      final result = overlay(profile);

      expect(result.displayTtsCurve, same(base.ttsCurve));
    });
  });

  group('CNS on DC', () {
    test('stays empty before the first reading and holds it after', () {
      final points = [
        for (final (i, p) in profile.indexed)
          i == 20 || i == 40 || i == 60 ? p.copyWith(cns: 5.0 + i) : p,
      ];

      final result = overlay(points);

      expect(result.displayCnsCurve![10], isNull);
      expect(result.displayCnsCurve![20], 25.0);
      expect(result.displayCnsCurve![30], 25.0);
      expect(result.displayCnsCurve![70], 65.0);
      expect(result.cnsCurve![10], base.cnsCurve![10]);
      expect(result.cnsCurve![30], 25.0);
    });

    test('shows the calculated curve when the computer recorded none', () {
      final result = overlay(profile);

      expect(result.displayCnsCurve, same(base.cnsCurve));
    });
  });

  test('re-overlaying on Calc drops the DC lines of an earlier overlay', () {
    final points = [
      for (final p in profile) p.copyWith(ndl: 600, tts: 120, cns: 4.0),
    ];

    final onDc = overlay(points);
    final onCalc = overlayComputerDecoData(onDc, points).$1;

    expect(onDc.recordedTtsCurve, isNotNull);
    expect(onCalc.recordedNdlCurve, isNull);
    expect(onCalc.recordedTtsCurve, isNull);
    expect(onCalc.recordedCnsCurve, isNull);
  });

  test('GTR keeps its gaps on DC, as before', () {
    final points = [
      for (final (i, p) in profile.indexed) i.isEven ? p.copyWith(rbt: 900) : p,
    ];

    final result = overlay(points);

    expect(result.gtrCurve![10], 900);
    expect(result.gtrCurve![11], isNull);
  });
}
