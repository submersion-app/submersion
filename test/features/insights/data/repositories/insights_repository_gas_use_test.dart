import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/services/derived_metrics_service.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/services/gas_use_window.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';

/// Issue #2930: the statistics divide a dive's consumption by its gas-use
/// window, the time underwater with surface runs at the ends left out, so
/// they agree with what `Dive.sac` shows.
void main() {
  late InsightsRepository repository;
  late AppDatabase db;

  // 100 bar of a 12 L cylinder over a 50 min recording at an average of
  // 15 m, 40 min of it underwater at an average of 18 m.
  const dropBar = 100.0;
  const runtimeMinutes = 50;
  const recordedAvgDepth = 15.0;
  const windowMinutes = 40;
  const windowAvgDepth = 18.0;
  const volume = 12.0;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository(gasModel: GasModel.ideal);
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDive({
    int? cachedWindowMinutes,
    int? surfaceBreathingSeconds,
    int engineVersion = DerivedMetricsService.version,
    double avgDepth = recordedAvgDepth,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(now),
            runtime: const Value(runtimeMinutes * 60),
            avgDepth: Value(avgDepth),
            maxDepth: const Value(25),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: const Value('t1'),
            diveId: const Value('d1'),
            startPressure: const Value(200),
            endPressure: const Value(200 - dropBar),
            volume: const Value(volume),
            tankRole: const Value('backGas'),
            o2Percent: const Value(21.0),
            hePercent: const Value(0.0),
            tankOrder: const Value(0),
            surfaceBreathingDuration: Value(surfaceBreathingSeconds),
          ),
        );
    if (cachedWindowMinutes != null) {
      await db
          .into(db.diveDerivedMetricsRows)
          .insert(
            DiveDerivedMetricsRowsCompanion(
              diveId: const Value('d1'),
              engineVersion: Value(engineVersion),
              sourceUpdatedAt: const Value(0),
              computedAt: const Value(0),
              gasUseS: Value(cachedWindowMinutes * 60),
              gasUseAvgDepthM: const Value(windowAvgDepth),
            ),
          );
    }
  }

  domain.Dive entity({GasUse? storedGasUse, Duration? surfaceBreathing}) =>
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026),
        runtime: const Duration(minutes: runtimeMinutes),
        avgDepth: recordedAvgDepth,
        tanks: [
          domain.DiveTank(
            id: 't1',
            volume: volume,
            startPressure: 200,
            endPressure: 200 - dropBar,
            surfaceBreathingDuration: surfaceBreathing,
          ),
        ],
        storedGasUse: storedGasUse,
      );

  group('a dive with a stored window', () {
    final expectedSac =
        dropBar / windowMinutes / entity().environment.pressureAtDepth(18);
    final expectedRmv =
        dropBar *
        volume /
        windowMinutes /
        entity().environment.pressureAtDepth(18);

    setUp(() => insertDive(cachedWindowMinutes: windowMinutes));

    test('the pressure trend and records divide by the window', () async {
      final points = await repository.getSacPressurePerDive();
      expect(points.single.value, closeTo(expectedSac, 1e-9));
      final records = await repository.getSacPressureRecords();
      expect(records.best!.value, closeTo(expectedSac, 1e-9));
    });

    test('the volume trend and records divide by the window', () async {
      final points = await repository.getSacVolumePerDive();
      expect(points.single.value, closeTo(expectedRmv, 1e-9));
      final records = await repository.getSacVolumeRecords();
      expect(records.best!.value, closeTo(expectedRmv, 1e-9));
    });

    test('the chart agrees with Dive.sac given the same window', () async {
      final points = await repository.getSacPressurePerDive();
      final sac = entity(
        storedGasUse: const GasUse(
          seconds: windowMinutes * 60,
          avgDepth: windowAvgDepth,
        ),
      ).sac!;
      expect(points.single.value, closeTo(sac, 1e-9));
    });
  });

  test('a window an older engine stored is read until rebuilt (#5308)', () {
    // Its ends are trimmed even if its mid-dive gaps are not: closer to
    // the dive page than the untrimmed runtime.
    return insertDive(
      cachedWindowMinutes: windowMinutes,
      engineVersion: DerivedMetricsService.version - 1,
    ).then((_) async {
      final points = await repository.getSacPressurePerDive();
      expect(
        points.single.value,
        closeTo(
          dropBar / windowMinutes / entity().environment.pressureAtDepth(18),
          1e-9,
        ),
      );
    });
  });

  test(
    'a stored window gives a depth where none was recorded (#5308)',
    () async {
      // The dive page rates it from its window, so the chart must too.
      await insertDive(cachedWindowMinutes: windowMinutes, avgDepth: 0);
      final sac = entity(
        storedGasUse: const GasUse(
          seconds: windowMinutes * 60,
          avgDepth: windowAvgDepth,
        ),
      ).copyWith(avgDepth: 0).sac;
      final points = await repository.getSacPressurePerDive();
      expect(sac, isNotNull);
      expect(points.single.value, closeTo(sac!, 1e-9));
    },
  );

  test('no recorded depth and no window gives no rate', () async {
    await insertDive(avgDepth: 0);
    expect(await repository.getSacPressurePerDive(), isEmpty);
    expect(entity().copyWith(avgDepth: 0).sac, isNull);
  });

  group('minutes entered for breathing at the surface', () {
    test('the charts and records agree with Dive.sac and rmvFor', () async {
      await insertDive(
        cachedWindowMinutes: windowMinutes,
        surfaceBreathingSeconds: 600,
      );
      final dive = entity(
        storedGasUse: const GasUse(
          seconds: windowMinutes * 60,
          avgDepth: windowAvgDepth,
        ),
        surfaceBreathing: const Duration(minutes: 10),
      );

      final sac = await repository.getSacPressurePerDive();
      expect(sac.single.value, closeTo(dive.sac!, 1e-9));
      final rmv = await repository.getSacVolumePerDive();
      expect(rmv.single.value, closeTo(dive.rmvFor(GasModel.ideal)!, 1e-9));
      final records = await repository.getSacPressureRecords();
      expect(records.best!.value, closeTo(dive.sac!, 1e-9));
    });

    test('a cylinder with no logged drop adds none', () async {
      await insertDive();
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('o2'),
              diveId: Value('d1'),
              tankRole: Value('deco'),
              o2Percent: Value(100.0),
              hePercent: Value(0.0),
              tankOrder: Value(1),
              surfaceBreathingDuration: Value(600),
            ),
          );
      final sac = await repository.getSacPressurePerDive();
      expect(sac.single.value, closeTo(entity().sac!, 1e-9));
    });

    Future<void> insertTanks(List<domain.DiveTank> tanks) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: const Value('d1'),
              diveDateTime: Value(now),
              runtime: const Value(runtimeMinutes * 60),
              avgDepth: const Value(recordedAvgDepth),
              maxDepth: const Value(25),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      for (final t in tanks) {
        await db
            .into(db.diveTanks)
            .insert(
              DiveTanksCompanion(
                id: Value(t.id),
                diveId: const Value('d1'),
                startPressure: Value(t.startPressure),
                endPressure: Value(t.endPressure),
                volume: Value(t.volume),
                tankRole: Value(t.role.name),
                o2Percent: Value(t.gasMix.o2),
                hePercent: Value(t.gasMix.he),
                tankOrder: Value(t.order),
                surfaceBreathingDuration: Value(
                  t.surfaceBreathingDuration?.inSeconds,
                ),
              ),
            );
        if (t.hasPressureSeries) {
          await TankPressureRepository().insertTankPressures('d1', {
            t.id: [
              (timestamp: 0, pressure: t.startPressure!),
              (timestamp: 2400, pressure: t.endPressure!),
            ],
          });
        }
      }
    }

    Future<void> expectAgrees(List<domain.DiveTank> tanks) async {
      await insertTanks(tanks);
      final dive = domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026),
        runtime: const Duration(minutes: runtimeMinutes),
        avgDepth: recordedAvgDepth,
        tanks: tanks,
      );
      final sac = await repository.getSacPressurePerDive();
      expect(sac.single.value, closeTo(dive.sac!, 1e-9));
      final rmv = await repository.getSacVolumePerDive();
      expect(rmv.single.value, closeTo(dive.rmvFor(GasModel.ideal)!, 1e-9));
    }

    test('a matched pair counts its shared minutes once', () async {
      domain.DiveTank side(String id, TankRole role, int order) =>
          domain.DiveTank(
            id: id,
            volume: 11,
            startPressure: 200,
            endPressure: 100,
            role: role,
            order: order,
            surfaceBreathingDuration: const Duration(minutes: 10),
          );
      await expectAgrees([
        side('l', TankRole.sidemountLeft, 0),
        side('r', TankRole.sidemountRight, 1),
      ]);
    });

    test('a cylinder left out of the rate adds none', () async {
      await expectAgrees(const [
        domain.DiveTank(
          id: 'back',
          volume: 12,
          startPressure: 200,
          endPressure: 100,
          role: TankRole.backGas,
        ),
        domain.DiveTank(
          id: 'stage',
          startPressure: 200,
          endPressure: 150,
          gasMix: domain.GasMix(o2: 50),
          role: TankRole.stage,
          order: 1,
          surfaceBreathingDuration: Duration(minutes: 10),
        ),
      ]);
    });

    test('a cylinder with a transmitter log adds none', () async {
      // Its end is the transmitter's last reading, which holds none of the
      // gas breathed after the computer stopped.
      await expectAgrees(const [
        domain.DiveTank(
          id: 'back',
          volume: 12,
          startPressure: 200,
          endPressure: 100,
          role: TankRole.backGas,
          surfaceBreathingDuration: Duration(minutes: 10),
          hasPressureSeries: true,
        ),
      ]);
      final sac = await repository.getSacPressurePerDive();
      expect(
        sac.single.value,
        closeTo(
          dropBar /
              runtimeMinutes /
              entity().environment.pressureAtDepth(recordedAvgDepth),
          1e-9,
        ),
      );
    });

    test('a logged partner neither counts nor outdoes the other', () async {
      // The left cylinder has a transmitter, so only the right one's
      // minutes count, at their own length.
      domain.DiveTank side(String id, TankRole role, int order, int minutes) =>
          domain.DiveTank(
            id: id,
            volume: 11,
            startPressure: 200,
            endPressure: 100,
            role: role,
            order: order,
            surfaceBreathingDuration: Duration(minutes: minutes),
            hasPressureSeries: id == 'l',
          );
      await expectAgrees([
        side('l', TankRole.sidemountLeft, 0, 15),
        side('r', TankRole.sidemountRight, 1, 10),
      ]);
    });

    test('count without a stored window too', () async {
      await insertDive(surfaceBreathingSeconds: 600);
      final dive = entity(surfaceBreathing: const Duration(minutes: 10));
      final sac = await repository.getSacPressurePerDive();
      expect(sac.single.value, closeTo(dive.sac!, 1e-9));
      expect(dive.sac, lessThan(entity().sac!));
    });
  });

  test('a dive with no stored window keeps the runtime and depth', () async {
    await insertDive();
    final points = await repository.getSacPressurePerDive();
    expect(
      points.single.value,
      closeTo(
        dropBar /
            runtimeMinutes /
            entity().environment.pressureAtDepth(recordedAvgDepth),
        1e-9,
      ),
    );
    expect(points.single.value, closeTo(entity().sac!, 1e-9));
  });

  test('a stored window longer than the runtime uses the runtime', () async {
    await insertDive(cachedWindowMinutes: runtimeMinutes + 10);
    final points = await repository.getSacPressurePerDive();
    expect(
      points.single.value,
      closeTo(
        dropBar /
            runtimeMinutes /
            entity().environment.pressureAtDepth(windowAvgDepth),
        1e-9,
      ),
    );
  });
}
