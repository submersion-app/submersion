import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/data_quality/data/services/quality_context_builder.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../helpers/test_database.dart';

/// A downloaded cylinder the diver made a surface supply hose keeps its
/// recorded series, but no cylinder check reads it: a hose has no pressure
/// (issue #5753).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  test('a hose row raises no finding: its series reach no detector', () async {
    final entry = DateTime.utc(2026, 12, 19, 9);
    await DiveRepository().createDive(
      domain.Dive(
        id: 'd1',
        dateTime: entry,
        entryTime: entry,
        maxDepth: 2,
        tanks: const [
          domain.DiveTank(
            id: 'hose',
            gasMix: domain.GasMix(o2: 21),
            role: TankRole.surfaceSupply,
          ),
          domain.DiveTank(
            id: 'bail',
            volume: 5.7,
            gasMix: domain.GasMix(o2: 21),
            role: TankRole.bailout,
          ),
        ],
        profile: const [
          domain.DiveProfilePoint(timestamp: 0, depth: 0),
          domain.DiveProfilePoint(timestamp: 1800, depth: 1.5),
        ],
      ),
    );
    final series = TankPressureSeriesRepository();
    for (final id in ['hose', 'bail']) {
      await series.insertSeries(
        diveId: 'd1',
        tankId: id,
        samples: const [
          TankPressureSample(timestamp: 0, pressure: 200),
          TankPressureSample(timestamp: 1800, pressure: 190),
        ],
      );
    }

    final ctx = (await QualityContextBuilder().buildAll(['d1'])).single;

    expect(ctx.pressuresByTankId.containsKey('hose'), isFalse);
    expect(ctx.ownComputerPressuresByTankId.containsKey('hose'), isFalse);
    expect(ctx.pressuresByTankId.containsKey('bail'), isTrue);
  });
}
