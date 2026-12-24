import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

/// A cylinder value the diver set by hand stays through a re-parse, unless
/// the diver chooses the parse in the single-dive review (issue #5057). The
/// dive is the #5057 one: an old import stored the back-gas transmitter as
/// EAN50 and the parse corrects it to trimix 18/45. Every dive is re-parsed
/// from its archived bytes, so the source stores them.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 11, 27, 9).millisecondsSinceEpoch;
  const unknownGasMixIndex = 4294967295;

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
            descriptorVendor: const Value('Shearwater'),
            descriptorProduct: const Value('Perdix 2'),
            descriptorModel: const Value(0),
            rawData: Value(Uint8List.fromList(List.filled(64, 0xAB))),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  });

  tearDown(() => db.close());

  pigeon.ParsedDive parse({
    bool summaryPressures = true,
    double backGasHe = 45.0,
  }) {
    pigeon.ProfileSample minute(int m, double bar, int gas) =>
        pigeon.ProfileSample(
          timeSeconds: m * 60,
          depthMeters: m < 22 ? 50.0 : 15.0,
          pressureBar: bar,
          tankIndex: 0,
          tankPressuresBar: [bar],
          gasMixIndex: gas,
        );
    return pigeon.ParsedDive(
      fingerprint: 'fp',
      dateTimeYear: 2026,
      dateTimeMonth: 11,
      dateTimeDay: 27,
      dateTimeHour: 9,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: 50.0,
      avgDepthMeters: 25.0,
      durationSeconds: 3540,
      diveMode: 'oc',
      samples: [
        for (var m = 0; m < 22; m++) minute(m, 220.0 - m * 5.0, 0),
        for (var m = 22; m < 59; m++) minute(m, 110.0, 1),
      ],
      tanks: [
        pigeon.TankInfo(
          index: 0,
          gasMixIndex: unknownGasMixIndex,
          startPressureBar: summaryPressures ? 220.0 : null,
          endPressureBar: summaryPressures ? 110.0 : null,
          transmitterSerial: 109623,
        ),
      ],
      gasMixes: [
        pigeon.GasMix(index: 0, o2Percent: 18.0, hePercent: backGasHe),
        pigeon.GasMix(index: 1, o2Percent: 50.0, hePercent: 0.0),
      ],
      events: const [],
    );
  }

  /// The old import's two cylinders, the transmitter's with [marks] and
  /// [start].
  Future<void> storeOldImport({String? marks, double? start}) async {
    Future<void> store(
      String id,
      int index,
      double o2,
      double he,
      String role, {
      double? start,
      String? marks,
    }) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value(id),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            o2Percent: Value(o2),
            hePercent: Value(he),
            startPressure: Value(start),
            tankOrder: Value(index),
            sourceTankIndex: Value(index),
            tankRole: Value(role),
            handSetFields: Value(marks),
          ),
        );
    await store('tank-0', 0, 50.0, 0.0, 'deco', start: start, marks: marks);
    await store('tank-1', 1, 18.0, 45.0, 'backGas');
  }

  RawDiveParseFn returning(pigeon.ParsedDive parsed) =>
      (_, _, _, _) async => parsed;

  ReparseService service() => ReparseService(db: db);

  Future<ReparseBatchResult> bulk([pigeon.ParsedDive? parsed]) =>
      ReparseBatchService(
        service(),
        scheduleRefresh: (_) {},
      ).run(['dive-1'], parseFn: returning(parsed ?? parse()));

  Future<DiveTank> row(String id) =>
      (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();

  test('the bulk re-parse keeps a marked value and counts the dive', () async {
    await storeOldImport(marks: '["startPressure"]', start: 205);

    final result = await bulk();

    expect(result.failures, isEmpty);
    expect(result.handSetKept, 1);
    final transmitter = await row('tank-0');
    expect(transmitter.startPressure, 205, reason: 'marked: kept');
    expect(transmitter.o2Percent, 18.0, reason: 'unmarked: the parse wins');
    expect(transmitter.endPressure, 110.0, reason: 'unmarked: the parse wins');
    expect(transmitter.handSetFields, '["startPressure"]');
  });

  test('the review lists a marked value the parse would change', () async {
    await storeOldImport(marks: '["gasMix"]');

    final changes = await service().previewReparse(
      'dive-1',
      parseFn: returning(parse()),
    );

    final change = changes.single as CylinderHandSetChange;
    expect(change.tankId, 'tank-0');
    // Its EAN50 lists after the 18/45 (issue #5806).
    expect(change.cylinderNumber, 2);
    expect(change.field, CylinderHandSetField.gasMix);
    expect(change.storedValue, (50.0, 0.0));
    expect(change.parsedValue, (18.0, 45.0));
    // The preview writes nothing.
    expect((await row('tank-0')).o2Percent, 50.0);
  });

  test('the review lists no cylinder change when another computer recorded '
      'the dive without a source row', () async {
    // A profile attached before #2002 left its computer only a series: the
    // apply counts it as a second source and leaves the cylinders alone,
    // so the review must not offer to replace one.
    await storeOldImport(marks: '["gasMix"]');
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-2'),
            name: const Value('Teric'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await ProfileSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    ).insertSeries(
      diveId: 'dive-1',
      computerId: 'comp-2',
      isPrimary: false,
      samples: const [
        ProfileSample(timestamp: 0, depth: 0.0),
        ProfileSample(timestamp: 60, depth: 25.0),
      ],
      now: 1000,
    );

    final changes = await service().previewReparse(
      'dive-1',
      parseFn: returning(parse()),
    );

    expect(changes.whereType<CylinderHandSetChange>(), isEmpty);
  });

  test('replacing it takes the parse and clears the mark', () async {
    await storeOldImport(marks: '["gasMix"]');
    final changes = await service().previewReparse(
      'dive-1',
      parseFn: returning(parse()),
    );

    final result = await service().reparseDive(
      'dive-1',
      parseFn: returning(parse()),
      replaceHandSet: changes,
    );

    expect(result.errors, isEmpty);
    final transmitter = await row('tank-0');
    expect(transmitter.o2Percent, 18.0);
    expect(transmitter.hePercent, 45.0);
    expect(transmitter.handSetFields, isNull);
  });

  test('a value changed since the review was shown is kept', () async {
    await storeOldImport(marks: '["gasMix"]');
    final changes = await service().previewReparse(
      'dive-1',
      parseFn: returning(parse()),
    );
    await (db.update(db.diveTanks)..where((t) => t.id.equals('tank-0'))).write(
      const DiveTanksCompanion(o2Percent: Value(32.0)),
    );

    await service().reparseDive(
      'dive-1',
      parseFn: returning(parse()),
      replaceHandSet: changes,
    );

    final transmitter = await row('tank-0');
    expect(transmitter.o2Percent, 32.0);
    expect(transmitter.handSetFields, '["gasMix"]');
  });

  test('a value the parse reads differently since the review was shown is '
      'kept', () async {
    await storeOldImport(marks: '["gasMix"]');
    final changes = await service().previewReparse(
      'dive-1',
      parseFn: returning(parse()),
    );

    // The diver chose 18/45; this parse reads 18/35, which they never saw.
    await service().reparseDive(
      'dive-1',
      parseFn: returning(parse(backGasHe: 35.0)),
      replaceHandSet: changes,
    );

    final transmitter = await row('tank-0');
    expect(transmitter.o2Percent, 50.0);
    expect(transmitter.hePercent, 0.0);
    expect(transmitter.handSetFields, '["gasMix"]');
  });

  test('replacing a start pressure read off the samples takes it and clears '
      'the mark', () async {
    await storeOldImport(marks: '["startPressure"]', start: 205);
    final parsed = parse(summaryPressures: false);
    final changes = await service().previewReparse(
      'dive-1',
      parseFn: returning(parsed),
    );

    final result = await service().reparseDive(
      'dive-1',
      parseFn: returning(parsed),
      replaceHandSet: changes,
    );

    expect(result.errors, isEmpty);
    final transmitter = await row('tank-0');
    expect(transmitter.startPressure, 220.0);
    expect(transmitter.handSetFields, isNull);
  });

  test('a start pressure read off the samples respects the mark', () async {
    // No pressure in the cylinder summary: the profile gives 220 bar.
    await storeOldImport(marks: '["startPressure"]', start: 205);
    final parsed = parse(summaryPressures: false);

    final changes = await service().previewReparse(
      'dive-1',
      parseFn: returning(parsed),
    );
    final result = await bulk(parsed);

    expect(
      [
        for (final c in changes.cast<CylinderHandSetChange>())
          (c.field, c.storedValue, c.parsedValue),
      ],
      [(CylinderHandSetField.startPressure, 205.0, 220.0)],
    );
    expect(result.handSetKept, 1);
    expect((await row('tank-0')).startPressure, 205);
  });

  test('a marked cylinder the parse no longer reads stays', () async {
    await storeOldImport();
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-2'),
            diveId: Value('dive-1'),
            computerId: Value('comp-1'),
            tankOrder: Value(2),
            sourceTankIndex: Value(2),
            volume: Value(11.0),
            handSetFields: Value('["volume"]'),
          ),
        );

    final result = await bulk();

    expect(result.failures, isEmpty);
    expect((await row('tank-2')).volume, 11.0);
  });

  group(
    'a cylinder sharing its order is numbered as the dive page shows it',
    () {
      // A cylinder the diver added shares order 0 with the computer's EAN50.
      // The page lists by gas: the 18/45, the diver's EAN32, then the EAN50.
      Future<void> storeWithTwin(String marks) async {
        await db
            .into(db.diveTanks)
            .insert(
              const DiveTanksCompanion(
                id: Value('mine'),
                diveId: Value('dive-1'),
                o2Percent: Value(32.0),
                tankOrder: Value(0),
                tankName: Value('My pony'),
              ),
            );
        await storeOldImport(marks: marks, start: 205);
      }

      Future<List<CylinderHandSetChange>> apply(
        pigeon.ParsedDive parsed,
      ) async => (await service().applyParsedUpdate(
        diveId: 'dive-1',
        sourceRowId: 'src-1',
        parsed: parsed,
        descriptorVendor: 'Shearwater',
        descriptorProduct: 'Perdix 2',
        descriptorModel: 0,
        libdivecomputerVersion: null,
      )).handSetKept.whereType<CylinderHandSetChange>().toList();

      test('in the review', () async {
        await storeWithTwin('["gasMix"]');
        final changes = await service().previewReparse(
          'dive-1',
          parseFn: returning(parse()),
        );
        expect(
          [
            for (final c in changes.cast<CylinderHandSetChange>())
              (c.tankId, c.cylinderNumber),
          ],
          [('tank-0', 3)],
        );
      });

      test('in what a re-parse kept', () async {
        await storeWithTwin('["gasMix"]');
        expect(
          [for (final c in await apply(parse())) (c.tankId, c.cylinderNumber)],
          [('tank-0', 3)],
        );
      });

      test('in a pressure the samples would fill', () async {
        await storeWithTwin('["startPressure"]');
        expect(
          [
            for (final c in await apply(parse(summaryPressures: false)))
              (c.tankId, c.field, c.cylinderNumber),
          ],
          [('tank-0', CylinderHandSetField.startPressure, 3)],
        );
      });
    },
  );
}
