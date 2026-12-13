import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

import '../../../../helpers/test_database.dart';

/// A resync takes the values the file carries that the first import wrote:
/// a cylinder it adds gets the file's size and the import's tank defaults, a
/// stored cylinder the file's size, the dive the file's diluent, and an empty
/// rebreather or surface column the file's value. A value the dive already
/// holds and no mark protects stays: it may be the diver's.
void main() {
  late AppDatabase db;
  const diveId = 'dive-1';
  final now = DateTime(2026, 12, 12);

  final al80 = TankPresetEntity(
    id: 'preset-al80',
    name: 'al80',
    displayName: 'AL80',
    volumeLiters: 11.1,
    workingPressureBar: 207,
    material: TankMaterial.aluminum,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<Dive> dive() => db.select(db.dives).getSingle();
  Future<List<DiveTank>> tanks() => db.select(db.diveTanks).get();

  Future<void> resync(
    Map<String, dynamic> diveData, {
    ResyncTankDefaults? defaults,
  }) => DiveReimportService(
    db: db,
    tankDefaultsLoader: () async => defaults,
  ).applyReimport(diveId: diveId, diveData: diveData, now: now);

  group('a cylinder the resync adds', () {
    test(
      'takes the file\'s name, size, working pressure and material',
      () async {
        await resync({
          'tanks': [
            {
              'order': 0,
              'gasMix': const GasMix(o2: 32),
              'startPressure': 200.0,
              'name': 'Twin 12s',
              'volume': 24.0,
              'workingPressure': 232.0,
              'material': TankMaterial.steel,
              'presetName': 'd12',
            },
          ],
        });

        final added = (await tanks()).single;
        expect(added.tankName, 'Twin 12s');
        expect(added.volume, 24.0);
        expect(added.workingPressure, 232.0);
        expect(added.tankMaterial, 'steel');
        expect(added.presetName, 'd12');
      },
    );

    test(
      'takes the import\'s default tank where the file gives no size',
      () async {
        await resync(
          {
            'tanks': [
              {'order': 0, 'gasMix': const GasMix(o2: 32)},
            ],
          },
          defaults: (preset: al80, startPressure: 210.0),
        );

        final added = (await tanks()).single;
        expect(added.volume, 11.1);
        expect(added.workingPressure, 207);
        expect(added.tankMaterial, 'aluminum');
        expect(added.presetName, 'al80');
        expect(added.startPressure, 210.0);
      },
    );

    test('is still added when the import\'s defaults cannot be read', () async {
      await DiveReimportService(
        db: db,
        tankDefaultsLoader: () async => throw StateError('settings gone'),
      ).applyReimport(
        diveId: diveId,
        diveData: {
          'tanks': [
            {'order': 0, 'gasMix': const GasMix(o2: 32)},
          ],
        },
        now: now,
      );

      final added = (await tanks()).single;
      expect(added.o2Percent, 32);
      expect(added.volume, isNull);
    });

    test('reads the import\'s defaults once for every cylinder it adds, and '
        'not at all when it adds none', () async {
      var reads = 0;
      Future<void> resyncCounting(List<Map<String, dynamic>> fileTanks) =>
          DiveReimportService(
            db: db,
            tankDefaultsLoader: () async {
              reads++;
              return null;
            },
          ).applyReimport(
            diveId: diveId,
            diveData: {'tanks': fileTanks},
            now: now,
          );

      await resyncCounting([
        for (var i = 0; i < 3; i++)
          {'order': i, 'gasMix': GasMix(o2: 21.0 + 10 * i)},
      ]);
      expect(await tanks(), hasLength(3));
      expect(reads, 1);

      reads = 0;
      await resyncCounting([
        for (var i = 0; i < 3; i++)
          {'order': i, 'gasMix': GasMix(o2: 21.0 + 10 * i)},
      ]);
      expect(await tanks(), hasLength(3));
      expect(reads, 0);
    });
  });

  group('a stored cylinder', () {
    Future<void> seed({String? handSetFields}) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank-0',
            diveId: diveId,
            tankOrder: const Value(0),
            o2Percent: const Value(32),
            startPressure: const Value(200),
            volume: const Value(10),
            handSetFields: Value(handSetFields),
          ),
        );

    final file = {
      'tanks': [
        {
          'order': 0,
          'gasMix': const GasMix(o2: 32),
          'startPressure': 200.0,
          'volume': 12.0,
        },
      ],
    };

    test('takes the size the file reports', () async {
      await seed();

      await resync(file);

      expect((await tanks()).single.volume, 12.0);
    });

    test('keeps a size the diver set by hand', () async {
      await seed(handSetFields: '["volume"]');

      await resync(file);

      expect((await tanks()).single.volume, 10.0);
    });
  });

  group('the dive', () {
    test('takes the diluent the file reports', () async {
      await resync({'diluentO2': 18.0, 'diluentHe': 45.0});

      final d = await dive();
      expect(d.diluentO2, 18.0);
      expect(d.diluentHe, 45.0);
    });

    test('fills an empty rebreather or surface value from the file', () async {
      await resync({
        'airTemp': 24.0,
        'surfacePressure': 1.01,
        'setpointLow': 0.7,
        'setpointHigh': 1.3,
        'setpointDeco': 1.4,
        'loopO2Min': 60.0,
        'loopO2Max': 95.0,
        'loopO2Avg': 80.0,
      });

      final d = await dive();
      expect(d.airTemp, 24.0);
      expect(d.surfacePressure, 1.01);
      expect(d.setpointLow, 0.7);
      expect(d.setpointHigh, 1.3);
      expect(d.setpointDeco, 1.4);
      expect(d.loopO2Min, 60.0);
      expect(d.loopO2Max, 95.0);
      expect(d.loopO2Avg, 80.0);
    });

    test('keeps a value it already holds, which may be the diver\'s', () async {
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(airTemp: Value(28), setpointHigh: Value(1.2)),
      );

      await resync({'airTemp': 24.0, 'setpointHigh': 1.3});

      final d = await dive();
      expect(d.airTemp, 28);
      expect(d.setpointHigh, 1.2);
    });
  });
}
