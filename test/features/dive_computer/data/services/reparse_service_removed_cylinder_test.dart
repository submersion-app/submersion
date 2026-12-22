import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

/// A cylinder the diver removed stays removed through a re-parse of the
/// computer that still reads it (issue #5520), as it does through a resync.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 12, 8, 9).millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(nowMs),
            diveMode: const Value('oc'),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('Perdix 2'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  });

  tearDown(() => db.close());

  /// 40 minutes on air, then EAN50 from minute 34: two cylinders, both
  /// breathed.
  pigeon.ParsedDive parse() => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 12,
    dateTimeDay: 8,
    dateTimeHour: 9,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 30.0,
    avgDepthMeters: 20.0,
    durationSeconds: 2460,
    diveMode: 'oc',
    samples: [
      for (var m = 0; m <= 40; m++)
        pigeon.ProfileSample(
          timeSeconds: m * 60,
          depthMeters: m < 34 ? 30.0 : 21.0,
          gasMixIndex: m < 34 ? 0 : 1,
        ),
    ],
    tanks: [
      pigeon.TankInfo(
        index: 0,
        gasMixIndex: 0,
        volumeLiters: 12.0,
        startPressureBar: 210.0,
        endPressureBar: 90.0,
      ),
      pigeon.TankInfo(index: 1, gasMixIndex: 1, volumeLiters: 7.0),
    ],
    gasMixes: [
      pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0),
      pigeon.GasMix(index: 1, o2Percent: 50.0, hePercent: 0.0),
    ],
    events: const [],
  );

  Future<void> storeBackGas({int index = 0}) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: const Value('tank-back'),
          diveId: const Value('dive-1'),
          computerId: const Value('comp-1'),
          volume: const Value(12.0),
          startPressure: const Value(210.0),
          endPressure: const Value(90.0),
          tankOrder: Value(index),
          sourceTankIndex: Value(index),
        ),
      );

  Future<void> record(RemovedCylinders value) async {
    await (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(
      DivesCompanion(removedCylinders: Value(value.encode())),
    );
  }

  const accounted = RemovedCylinders(reconciled: {'src-1'});

  Future<void> reparse() => ReparseService(db: db).applyParsedUpdate(
    diveId: 'dive-1',
    sourceRowId: 'src-1',
    parsed: parse(),
    descriptorVendor: 'Shearwater',
    descriptorProduct: 'Perdix 2',
    descriptorModel: 0,
    libdivecomputerVersion: null,
  );

  Future<List<DiveTank>> rows() =>
      (db.select(db.diveTanks)..where((t) => t.diveId.equals('dive-1'))).get();

  test('a cylinder the diver removed is not added back', () async {
    await storeBackGas();
    await record(
      accounted.withRemoved([
        const RemovedCylinder(
          tankOrder: 1,
          sourceTankIndex: 1,
          computerId: 'comp-1',
          o2Percent: 50,
        ),
      ]),
    );

    await reparse();
    await reparse();

    expect((await rows()).map((t) => t.id), ['tank-back']);
  });

  test('a cylinder the diver added where they removed one is not taken '
      'over by the removed one', () async {
    // The diver removed the EAN50 cylinder and added a stage of their own,
    // which the editor numbers 2, at the removed one's order. Only its order
    // would pair it with the computer's cylinder 2, the removed one.
    await storeBackGas();
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-stage'),
            diveId: Value('dive-1'),
            o2Percent: Value(32.0),
            volume: Value(11.1),
            startPressure: Value(200.0),
            tankOrder: Value(1),
          ),
        );
    await record(
      accounted.withRemoved([
        const RemovedCylinder(
          tankOrder: 1,
          sourceTankIndex: 1,
          computerId: 'comp-1',
          o2Percent: 50,
        ),
      ]),
    );

    await reparse();

    final all = await rows();
    expect(all.map((t) => t.id), unorderedEquals(['tank-back', 'tank-stage']));
    final stage = all.singleWhere((t) => t.id == 'tank-stage');
    expect(stage.o2Percent, 32.0);
    expect(stage.volume, 11.1);
    expect(stage.startPressure, 200.0);
    expect(stage.computerId, isNull);
    expect(stage.sourceTankIndex, isNull);
  });

  test('the review offers no change to a cylinder the diver added where '
      'they removed one', () async {
    await storeBackGas();
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-stage'),
            diveId: Value('dive-1'),
            o2Percent: Value(32.0),
            tankOrder: Value(1),
            handSetFields: Value('["gasMix"]'),
          ),
        );
    await record(
      accounted.withRemoved([
        const RemovedCylinder(
          tankOrder: 1,
          sourceTankIndex: 1,
          computerId: 'comp-1',
          o2Percent: 50,
        ),
      ]),
    );

    final changes = await ReparseService(db: db).previewHandSetChanges(
      diveId: 'dive-1',
      sourceRowId: 'src-1',
      parsed: parse(),
      descriptorVendor: 'Shearwater',
    );

    expect(changes, isEmpty);
  });

  test('a cylinder the parse gained is added once the dive is accounted '
      'for', () async {
    await storeBackGas();
    await record(accounted);

    await reparse();

    expect(await rows(), hasLength(2));
  });

  test('a dive not yet accounted for adds none of the computer\'s cylinders '
      'and records them as removed', () async {
    await storeBackGas();

    await reparse();
    final stored = await RemovedCylinders.read(db, 'dive-1');
    await reparse();

    expect((await rows()).map((t) => t.id), ['tank-back']);
    expect(stored.isReconciled('src-1'), isTrue);
    expect(stored.removed.map((c) => c.sourceTankIndex), [1]);
    expect(stored.removed.single.o2Percent, 50.0);
  });

  test('a dive with no cylinders takes every one the computer reads', () async {
    await reparse();

    expect(await rows(), hasLength(2));
  });

  test('a stored cylinder the parse did not match leaves the parse\'s own '
      'added, as before', () async {
    // Stored at an index this parse no longer reads: the parse's cylinders
    // may be it, read at new indexes, so nothing is taken for removed.
    await storeBackGas(index: 3);

    await reparse();

    expect(await rows(), hasLength(2));
    final record = await RemovedCylinders.read(db, 'dive-1');
    expect(record.removed, isEmpty);
    // Nor does the dive count as accounted for yet.
    expect(record.isReconciled('src-1'), isFalse);
  });

  test('a cylinder the parse gained never shares the order of a stored one '
      'the diver moved there', () async {
    await storeBackGas();
    // The diver moved the back gas down the list, to the order the
    // computer's cylinder 1 would take; it is still paired by its index.
    await (db.update(db.diveTanks)..where((t) => t.id.equals('tank-back')))
        .write(const DiveTanksCompanion(tankOrder: Value(1)));
    await record(accounted);

    await reparse();

    final all = await rows();
    expect(all, hasLength(2));
    expect(all.singleWhere((t) => t.id == 'tank-back').tankOrder, 1);
    final gained = all.singleWhere((t) => t.sourceTankIndex == 1);
    expect(gained.o2Percent, 50.0);
    // Listed after it, as a Replace Source appends one, so no two
    // cylinders share a number.
    expect(gained.tankOrder, 2);
  });

  group('a cylinder the diver added at an order the computer reads', () {
    // The download wrote the back gas only (its EAN50 was left out as an
    // unused gas); the diver then added a stage, which the editor numbers 1,
    // the order of the computer's cylinder 1.
    Future<void> storeStage({String? handSet}) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: const Value('tank-stage'),
            diveId: const Value('dive-1'),
            o2Percent: const Value(32.0),
            volume: const Value(11.1),
            startPressure: const Value(200.0),
            tankOrder: const Value(1),
            handSetFields: Value(handSet),
          ),
        );

    Future<void> expectStageUntouched() async {
      final all = await rows();
      final stage = all.singleWhere((t) => t.id == 'tank-stage');
      expect(stage.o2Percent, 32.0);
      expect(stage.volume, 11.1);
      expect(stage.startPressure, 200.0);
      expect(stage.sourceTankIndex, isNull);
      expect(stage.computerId, isNull);
      // The computer's EAN50 is a cylinder of its own, after the stage.
      final gained = all.singleWhere((t) => t.sourceTankIndex == 1);
      expect(gained.o2Percent, 50.0);
      expect(gained.tankOrder, 2);
      expect(all, hasLength(3));
    }

    test('is not taken over on a dive accounted for', () async {
      await storeBackGas();
      await storeStage();
      await record(accounted);

      await reparse();

      await expectStageUntouched();
    });

    test('is not taken over on a dive downloaded before the record, whose '
        'cylinders carry their source index', () async {
      await storeBackGas();
      await storeStage();

      await reparse();

      await expectStageUntouched();
    });

    test('is not taken over once the source\'s computer was deleted', () async {
      // The delete leaves the download's rows their source index and no
      // computer, the shape the diver's own row has but for the index.
      await storeBackGas();
      await storeStage();
      await record(accounted);
      await db.customStatement(
        "UPDATE dive_data_sources SET computer_id = NULL WHERE id = 'src-1'",
      );
      await db.customStatement('UPDATE dive_tanks SET computer_id = NULL');

      await reparse();

      await expectStageUntouched();
    });

    test('is offered no change in the review', () async {
      await storeBackGas();
      await storeStage(handSet: '["gasMix"]');
      await record(accounted);

      final changes = await ReparseService(db: db).previewHandSetChanges(
        diveId: 'dive-1',
        sourceRowId: 'src-1',
        parsed: parse(),
        descriptorVendor: 'Shearwater',
      );

      expect(changes, isEmpty);
    });

    test('a legacy row listed before an indexed one an older Replace Source '
        'appended is still paired by its order', () async {
      // A legacy download's back gas, then the gas it omitted, which an
      // older Replace Source appended with its index without indexing the
      // row it paired by order.
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('legacy-0'),
              diveId: Value('dive-1'),
              o2Percent: Value(21.0),
              tankOrder: Value(0),
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('appended-1'),
              diveId: Value('dive-1'),
              computerId: Value('comp-1'),
              o2Percent: Value(50.0),
              tankOrder: Value(1),
              sourceTankIndex: Value(1),
            ),
          );

      await reparse();

      final all = await rows();
      expect(
        all.map((t) => t.id),
        unorderedEquals(['legacy-0', 'appended-1']),
        reason: 'no second back gas',
      );
      expect(all.singleWhere((t) => t.id == 'legacy-0').sourceTankIndex, 0);
    });

    test('a legacy row with no source index on a dive not accounted for is '
        'still paired by its order', () async {
      // A download from before source indexes (pre-v200) and computer ids
      // on cylinders: only the order pairs its rows with the computer's.
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('legacy-0'),
              diveId: Value('dive-1'),
              o2Percent: Value(21.0),
              tankOrder: Value(0),
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('legacy-1'),
              diveId: Value('dive-1'),
              o2Percent: Value(50.0),
              tankOrder: Value(1),
            ),
          );

      await reparse();

      final all = await rows();
      expect(all.map((t) => t.id), unorderedEquals(['legacy-0', 'legacy-1']));
      expect(all.singleWhere((t) => t.id == 'legacy-1').sourceTankIndex, 1);
    });
  });
}
