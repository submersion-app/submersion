import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_owner_settings.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

/// A re-parse applies the settings of the diver who owns the dive, as the
/// download does, gives a cylinder it adds that diver's default tank, and
/// never deletes a cylinder carrying something only the diver adds.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 1, 15, 10, 0).millisecondsSinceEpoch;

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
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    for (final id in ['diver-a', 'diver-b']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: Value(nowMs),
              updatedAt: Value(nowMs),
            ),
          );
    }
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('Shared computer'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    // Diver B's dive, re-parsed while diver A is the active diver.
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diverId: const Value('diver-b'),
            diveDateTime: Value(nowMs),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            importedAt: Value(DateTime.fromMillisecondsSinceEpoch(nowMs)),
            createdAt: Value(DateTime.fromMillisecondsSinceEpoch(nowMs)),
          ),
        );
  });

  tearDown(() => db.close());

  Future<void> insertTank(
    String id, {
    required int index,
    String? tankName,
    String? transmitterSerial,
    String? extraRegulatorIds,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: const Value('dive-1'),
          computerId: const Value('comp-1'),
          o2Percent: const Value(21.0),
          hePercent: const Value(0.0),
          tankOrder: Value(index),
          sourceTankIndex: Value(index),
          tankName: Value(tankName),
          transmitterSerial: Value(transmitterSerial),
          extraRegulatorIds: Value(extraRegulatorIds),
        ),
      );

  pigeon.ParsedDive parsedWith(List<int> tankIndexes) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 0,
    dateTimeMonth: 0,
    dateTimeDay: 0,
    dateTimeHour: 0,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 20,
    avgDepthMeters: 12,
    durationSeconds: 1800,
    samples: [
      pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
      pigeon.ProfileSample(timeSeconds: 900, depthMeters: 20),
      pigeon.ProfileSample(timeSeconds: 1800, depthMeters: 0),
    ],
    tanks: [
      for (final index in tankIndexes)
        pigeon.TankInfo(index: index, gasMixIndex: 0),
    ],
    gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0)],
    events: const [],
  );

  Future<void> reparse(ReparseService service, pigeon.ParsedDive parsed) =>
      service.applyParsedUpdate(
        diveId: 'dive-1',
        sourceRowId: 'src-1',
        parsed: parsed,
        descriptorVendor: null,
        descriptorProduct: null,
        descriptorModel: null,
        libdivecomputerVersion: null,
        registerTransmitters: false,
      );

  Future<List<DiveTank>> tanks() => (db.select(
    db.diveTanks,
  )..orderBy([(t) => OrderingTerm(expression: t.tankOrder)])).get();

  group('owner settings', () {
    test('are loaded for the diver who owns the dive', () async {
      final asked = <String?>[];
      final service = ReparseService(
        db: db,
        ownerSettingsLoader: (diverId) async {
          asked.add(diverId);
          return const ReparseOwnerSettings();
        },
      );

      await reparse(service, parsedWith([0]));

      expect(asked, ['diver-b']);
    });

    test('a cylinder the re-parse adds takes the owner\'s default tank, as a '
        'download gives one', () async {
      final service = ReparseService(
        db: db,
        ownerSettingsLoader: (diverId) async => ReparseOwnerSettings(
          defaultTankPresetLoader: () async =>
              diverId == 'diver-b' ? al80 : null,
        ),
      );

      await reparse(service, parsedWith([0]));

      final added = (await tanks()).single;
      expect(added.volume, 11.1);
      expect(added.workingPressure, 207);
      expect(added.tankMaterial, 'aluminum');
      expect(added.presetName, 'al80');
    });

    test(
      'without a default tank a cylinder the re-parse adds has no size',
      () async {
        final service = ReparseService(db: db);

        await reparse(service, parsedWith([0]));

        expect((await tanks()).single.volume, isNull);
      },
    );

    test('that cannot be read leave the re-parse to the defaults', () async {
      final service = ReparseService(
        db: db,
        ownerSettingsLoader: (_) async => throw StateError('settings gone'),
      );

      await reparse(service, parsedWith([0]));

      expect(await tanks(), hasLength(1));
    });

    test('a default tank that cannot be read adds the cylinder without '
        'one', () async {
      final service = ReparseService(
        db: db,
        ownerSettingsLoader: (_) async => ReparseOwnerSettings(
          defaultTankPresetLoader: () async => throw StateError('preset gone'),
        ),
      );

      await reparse(service, parsedWith([0]));

      expect((await tanks()).single.volume, isNull);
    });
  });

  group('a cylinder the parse no longer reads', () {
    test('is kept when the diver named it', () async {
      await insertTank('tank-0', index: 0);
      await insertTank('tank-1', index: 1, tankName: 'Left stage');

      await reparse(ReparseService(db: db), parsedWith([0]));

      expect((await tanks()).map((t) => t.id), ['tank-0', 'tank-1']);
    });

    test('is removed when it carries only the computer\'s values', () async {
      await insertTank('tank-0', index: 0);
      await insertTank('tank-1', index: 1);

      await reparse(ReparseService(db: db), parsedWith([0]));

      expect((await tanks()).map((t) => t.id), ['tank-0']);
    });

    test('is removed when its name came with its transmitter', () async {
      // The registry names a cylinder through its transmitter serial, so a
      // named row with a serial may be the registry's, not the diver's.
      await insertTank('tank-0', index: 0);
      await insertTank(
        'tank-1',
        index: 1,
        tankName: 'Stage',
        transmitterSerial: '12345',
      );

      await reparse(ReparseService(db: db), parsedWith([0]));

      expect((await tanks()).map((t) => t.id), ['tank-0']);
    });

    test('is kept when the diver linked an extra regulator to it', () async {
      await insertTank('tank-0', index: 0);
      await insertTank('tank-1', index: 1, extraRegulatorIds: '["reg-2"]');

      await reparse(ReparseService(db: db), parsedWith([0]));

      expect((await tanks()).map((t) => t.id), ['tank-0', 'tank-1']);
    });

    test('is kept when the diver named its fill card (#6093)', () async {
      await insertTank('tank-0', index: 0);
      await insertTank('tank-1', index: 1);
      await db.customStatement(
        'INSERT INTO equipment (id, name, type, created_at, updated_at) '
        "VALUES ('card', 'Card', 'fillCard', 1, 1)",
      );
      await db.customStatement(
        "UPDATE dive_tanks SET fill_card_id = 'card', fill_card_fills = 1 "
        "WHERE id = 'tank-1'",
      );

      await reparse(ReparseService(db: db), parsedWith([0]));

      expect((await tanks()).map((t) => t.id), ['tank-0', 'tank-1']);
    });

    test('is removed when its extra regulator list is empty', () async {
      await insertTank('tank-0', index: 0);
      await insertTank('tank-1', index: 1, extraRegulatorIds: '[]');

      await reparse(ReparseService(db: db), parsedWith([0]));

      expect((await tanks()).map((t) => t.id), ['tank-0']);
    });
  });
}
