import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/data/services/gas_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Issue #5308: the Cylinders card's gas used and RMV read one source, the
/// cylinder's start and end pressures, as the dive's own SAC and RMV do.
void main() {
  // 55 minutes at 6 m with a surface sample at each end.
  final profile = [
    const DiveProfilePoint(timestamp: 0, depth: 0),
    for (var t = 30; t <= 55 * 60; t += 30)
      DiveProfilePoint(timestamp: t, depth: 6),
    const DiveProfilePoint(timestamp: 55 * 60 + 30, depth: 0),
  ];

  Dive dive() => Dive(
    id: 'd',
    dateTime: DateTime(2024, 11, 3),
    runtime: const Duration(minutes: 56),
    avgDepth: 5.7,
    tanks: const [
      DiveTank(id: 't', volume: 11.1, startPressure: 204, endPressure: 81),
    ],
    profile: profile,
  );

  // A transmitter that stopped after six minutes, at 186 bar (example A).
  final partial = {
    't': [
      for (var t = 10; t <= 370; t += 5)
        TankPressurePoint(
          tankId: 't',
          timestamp: t,
          pressure: 204.5 - 18.6 * (t - 10) / 360,
        ),
    ],
  };

  for (final model in GasModel.values) {
    test('a series that stops early does not set the rate ($model)', () {
      final d = dive();
      final row = GasAnalysisService(gasModel: model)
          .calculateCylinderSac(
            dive: d,
            profile: profile,
            tankPressures: partial,
          )
          .single;
      // Gas used and the rate both read 204 to 81 bar.
      expect(row.startPressure, 204);
      expect(row.endPressure, 81);
      expect(row.rmv, closeTo(d.rmvFor(model)!, 1e-9));
      final minutes = row.usageDuration!.inSeconds / 60;
      expect(
        row.rmv! * minutes * row.rateAmbientBar!,
        closeTo(row.gasUsedLiters!, 1e-6),
      );
    });
  }

  test('a series covering a sliver of the dive is flagged as partial', () {
    final row = const GasAnalysisService()
        .calculateCylinderSac(
          dive: dive(),
          profile: profile,
          tankPressures: partial,
        )
        .single;
    expect(row.hasTimeSeriesData, isTrue);
    expect(row.seriesCoverage, lessThan(0.15));
    expect(row.partialSeries, isTrue);
  });

  test('a series that covers the dive is not partial', () {
    final row = const GasAnalysisService()
        .calculateCylinderSac(
          dive: dive(),
          profile: profile,
          tankPressures: {
            't': [
              for (var t = 0; t <= 55 * 60 + 30; t += 30)
                TankPressurePoint(
                  tankId: 't',
                  timestamp: t,
                  pressure: 204 - 123 * t / (55 * 60 + 30),
                ),
            ],
          },
        )
        .single;
    expect(row.seriesCoverage, closeTo(1, 1e-9));
    expect(row.partialSeries, isFalse);
  });

  test('without a series there is no coverage to flag', () {
    final row = const GasAnalysisService()
        .calculateCylinderSac(dive: dive(), profile: profile)
        .single;
    expect(row.seriesCoverage, isNull);
    expect(row.partialSeries, isFalse);
  });

  test('a series fills a start pressure that was not logged', () {
    final d = dive().copyWith(
      tanks: const [DiveTank(id: 't', volume: 11.1, endPressure: 81)],
    );
    final row = const GasAnalysisService()
        .calculateCylinderSac(dive: d, profile: profile, tankPressures: partial)
        .single;
    expect(row.startPressure, 204.5);
    expect(row.endPressure, 81);
    expect(row.sacRate, isNotNull);
  });

  test('a flat series covers nothing and is not partial', () {
    // A transmitter that read but never fell gives no drop to shape the
    // split: coverage 0, which is not a series that stopped early.
    const row = CylinderSac(
      tankId: 't',
      gasMix: GasMix(),
      role: TankRole.backGas,
      seriesCoverage: 0,
    );
    expect(row.partialSeries, isFalse);
  });
}
