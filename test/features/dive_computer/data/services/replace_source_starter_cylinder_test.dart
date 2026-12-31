import 'dart:typed_data';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart' hide Dive, DiveTank;
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';

import '../../../../helpers/test_database.dart';

/// Replace Source onto a hand-logged dive drops the new-dive form's untouched
/// default cylinder when the download recorded none of its gas (issue
/// #5798), and keeps one the diver recorded a gas switch onto, though the
/// re-import clears the dive's switches.
void main() {
  late AppDatabase db;
  final computer = domain.DiveComputer.create(id: 'perdix', name: 'Perdix');
  final entry = DateTime(2026, 10, 1, 9);

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('me', 'Me', 1, 1)",
    );
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'perdix',
            name: 'Perdix',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await DiverSettingsRepository().getOrCreateSettingsForDiver('me');
  });
  tearDown(() => tearDownTestDatabase());

  Future<void> logByHand() async {
    final starter = (await readStarterCylinder('me'))!;
    await DiveRepository().createDive(
      Dive(
        id: 'hand',
        diverId: 'me',
        dateTime: entry,
        entryTime: entry,
        runtime: const Duration(minutes: 30),
        maxDepth: 18,
        tanks: [
          DiveTank(
            id: 'placeholder',
            volume: starter.volume,
            workingPressure: starter.workingPressure,
            material: starter.material,
            presetName: starter.presetName,
            startPressure: starter.startPressure,
            endPressure: 50,
          ),
        ],
      ),
    );
  }

  Future<void> replaceSource() =>
      DiveImportService(
        repository: DiveComputerRepository(),
        diveRepository: DiveRepository(),
      ).importDives(
        dives: [
          DownloadedDive(
            fingerprint: 'fp1',
            rawFingerprint: Uint8List.fromList(const [1, 2, 3, 4]),
            startTime: entry,
            durationSeconds: 1800,
            maxDepth: 18.0,
            profile: const [
              ProfileSample(timeSeconds: 0, depth: 0),
              ProfileSample(timeSeconds: 600, depth: 18),
              ProfileSample(timeSeconds: 1200, depth: 5),
            ],
            tanks: const [DownloadedTank(index: 0, o2Percent: 32)],
          ),
        ],
        computer: computer,
        diverId: 'me',
        mode: ImportMode.replaceSource,
      );

  Future<List<double>> gases() async => [
    for (final t
        in await (db.select(db.diveTanks)
              ..where((t) => t.diveId.equals('hand'))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get())
      t.o2Percent,
  ];

  test('drops the default cylinder the download recorded no gas for', () async {
    await logByHand();

    await replaceSource();

    expect(await gases(), [32]);
  });

  test('drops the default cylinder an earlier download paired by place '
      'and gave its pressures', () async {
    await logByHand();
    // What Replace Source left before #5798: this computer's cylinder 0
    // paired with the placeholder by its place, pressures and switch on it.
    await TankPressureSeriesRepository().insertSeries(
      diveId: 'hand',
      tankId: 'placeholder',
      computerId: 'perdix',
      samples: const [
        TankPressureSample(timestamp: 0, pressure: 200),
        TankPressureSample(timestamp: 1200, pressure: 90),
      ],
    );
    await db
        .into(db.gasSwitches)
        .insert(
          GasSwitchesCompanion.insert(
            id: 'gs0',
            diveId: 'hand',
            timestamp: 0,
            tankId: 'placeholder',
            computerId: const Value('perdix'),
            createdAt: 1,
          ),
        );

    await replaceSource();

    expect(await gases(), [32]);
  });

  test('keeps the default cylinder the diver switched onto', () async {
    await logByHand();
    await db
        .into(db.gasSwitches)
        .insert(
          GasSwitchesCompanion.insert(
            id: 'gs1',
            diveId: 'hand',
            timestamp: 600,
            tankId: 'placeholder',
            createdAt: 1,
          ),
        );

    await replaceSource();

    // Kept, so the download pairs its cylinder with it by place, as it does
    // with any cylinder the diver entered.
    final kept = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals('placeholder'))).getSingleOrNull();
    expect(kept, isNotNull);
  });
}
