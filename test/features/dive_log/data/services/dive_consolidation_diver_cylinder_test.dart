import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_source_removal_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A combine claims the target's own computer cylinders for its computer,
/// never one the diver added by hand: Remove source deletes the cylinders
/// its computer owns, so a stamped stage would go with the computer.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;
  late TankPressureSeriesRepository tankSeries;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    tankSeries = TankPressureSeriesRepository();
    for (final id in ['comp-a', 'comp-b']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: id,
              name: id,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> seedDownload(
    String id, {
    required DateTime entry,
    required String computerId,
    required List<domain.DiveTank> tanks,
  }) async {
    await diveRepo.createDive(
      domain.Dive(
        id: id,
        dateTime: entry,
        entryTime: entry,
        runtime: const Duration(minutes: 30),
        maxDepth: 18,
        tanks: tanks,
      ),
    );
    await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
      DivesCompanion(computerId: Value(computerId)),
    );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-$id',
            diveId: id,
            importedAt: DateTime.utc(2026, 7, 1),
            createdAt: DateTime.utc(2026, 7, 1),
          ).copyWith(
            isPrimary: const Value(true),
            computerId: Value(computerId),
          ),
        );
  }

  Future<DiveTank?> tankRow(String id) => (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  test("the diver's hand-added stage keeps no computer through a combine, "
      'and survives removing the computer it was combined under', () async {
    await seedDownload(
      't',
      entry: DateTime.utc(2026, 7, 1, 9),
      computerId: 'comp-a',
      tanks: const [
        // The computer's cylinder: a download writes the parsed index.
        domain.DiveTank(
          id: 'back-gas',
          gasMix: domain.GasMix(o2: 21),
          sourceTankIndex: 0,
        ),
        // The stage the diver added by hand afterwards.
        domain.DiveTank(
          id: 'stage',
          name: 'Deco 50',
          gasMix: domain.GasMix(o2: 50),
          role: TankRole.stage,
          order: 1,
        ),
      ],
    );
    await tankSeries.insertSeries(
      diveId: 't',
      tankId: 'back-gas',
      samples: const [TankPressureSample(timestamp: 0, pressure: 200.0)],
      now: 1000,
    );
    await seedDownload(
      's',
      entry: DateTime.utc(2026, 7, 1, 9, 1),
      computerId: 'comp-b',
      tanks: const [
        domain.DiveTank(
          id: 'tank-s',
          gasMix: domain.GasMix(o2: 32),
          sourceTankIndex: 0,
        ),
      ],
    );

    await DiveConsolidationService(
      diveRepo,
    ).apply(targetDiveId: 't', secondaryDiveIds: ['s']);

    expect((await tankRow('back-gas'))!.computerId, 'comp-a');
    expect((await tankRow('stage'))!.computerId, isNull);

    await DiveSourceRemovalService().remove(diveId: 't', sourceId: 'src-t');

    expect(await tankRow('back-gas'), isNull);
    final stage = await tankRow('stage');
    expect(stage, isNotNull);
    expect(stage!.tankName, 'Deco 50');
  });

  test('a cylinder a download wrote before the parsed index was stored is '
      "still the computer's when it carries a pressure series", () async {
    await seedDownload(
      't',
      entry: DateTime.utc(2026, 7, 1, 9),
      computerId: 'comp-a',
      tanks: const [
        domain.DiveTank(id: 'legacy', gasMix: domain.GasMix(o2: 21)),
      ],
    );
    await tankSeries.insertSeries(
      diveId: 't',
      tankId: 'legacy',
      samples: const [TankPressureSample(timestamp: 0, pressure: 200.0)],
      now: 1000,
    );
    await seedDownload(
      's',
      entry: DateTime.utc(2026, 7, 1, 9, 1),
      computerId: 'comp-b',
      tanks: const [],
    );

    await DiveConsolidationService(
      diveRepo,
    ).apply(targetDiveId: 't', secondaryDiveIds: ['s']);

    expect((await tankRow('legacy'))!.computerId, 'comp-a');
  });
}
