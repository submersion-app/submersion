import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/deco_type.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

/// A spent NDL over an empty stop band reads as the ascent plan clearing the
/// ceiling only where both come from the calculation (#5296).
void main() {
  late List<DiveProfilePoint> profile;
  late ProfileAnalysis base;

  setUp(() {
    profile = List.generate(
      120,
      (i) => DiveProfilePoint(timestamp: i * 10, depth: i < 110 ? 30.0 : 3.0),
    );
    base = ProfileAnalysisService(gfLow: 0.30, gfHigh: 0.70).analyze(
      diveId: 'planned',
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
    decoStopSource: source,
  ).$1;

  test('the calculation alone is planned', () {
    expect(base.decoIsPlanned, isTrue);
    expect(base.decoStopsFromComputer, isFalse);
  });

  test('the computer\'s stops are not the plan', () {
    final points = [
      for (final (i, p) in profile.indexed)
        i >= 50 && i < 60
            ? p.copyWith(decoType: kDecoTypeDecoStop, ceiling: 6.0)
            : p,
    ];

    final result = overlay(points);

    expect(result.decoStopsFromComputer, isTrue);
    expect(result.decoIsPlanned, isFalse);
  });

  test('the computer\'s NDL is not the plan', () {
    final points = [for (final p in profile) p.copyWith(ndl: 600)];

    expect(overlay(points).decoIsPlanned, isFalse);
  });

  test('deco flags without NDL numbers are not the plan', () {
    final points = [
      for (final (i, p) in profile.indexed)
        i == 50 ? p.copyWith(decoType: kDecoTypeDecoStop) : p,
    ];

    expect(overlay(points).decoIsPlanned, isFalse);
  });

  test('on Calc the computer\'s readings leave the plan as it is', () {
    final points = [
      for (final p in profile) p.copyWith(ndl: 600, ceiling: 3.0),
    ];

    final result = overlay(points, source: MetricDataSource.calculated);

    expect(result.decoStopsFromComputer, isFalse);
    expect(result.decoIsPlanned, isTrue);
  });
}
