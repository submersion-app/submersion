import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_computer_gear_identity.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/duplicate_cylinder_service.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/data/services/teric_serial_repair_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

/// A merge step that reports one failed dive, or throws outright.
class _Merges extends Fake implements DuplicateCylinderService {
  _Merges({this.throws = false});
  final bool throws;

  @override
  Future<List<CylinderMergePreview>> previewSerialGroups(
    List<String> diveIds, {
    required Set<String> tankIds,
  }) async {
    if (throws) throw StateError('database is locked');
    return const [];
  }

  @override
  Future<DuplicateRemovalResult> removeAll(
    List<CylinderMergePreview> previews, {
    void Function(int done, int total)? onProgress,
  }) async => const DuplicateRemovalResult(
    merged: 0,
    skippedMixes: 0,
    failed: 1,
    failedDives: 1,
    operationId: null,
  );
}

/// A registry whose reads fail after the first, as a database locked part
/// way through a run would.
class _FlakyRegistry extends TransmitterRepository {
  var reads = 0;

  @override
  Future<List<Transmitter>> getForDiver(String? diverId) async {
    if (++reads > 1) throw StateError('database is locked');
    return super.getForDiver(diverId);
  }
}

/// The open findings, plus one for a dive deleted after the findings were
/// read, as a sync applying a remote delete mid-run leaves it.
class _WithGoneDive extends QualityFindingsRepository {
  _WithGoneDive(this.gone);
  final QualityFinding gone;

  @override
  Future<List<QualityFinding>> getFindings({
    QualityStatus? status,
    String? diveId,
  }) async => [
    ...await super.getFindings(status: status, diveId: diveId),
    gone,
  ];
}

/// Correcting the transmitter serials a Shearwater Teric stored reversed,
/// across the library (issue #5782): the cylinders, the registry entries
/// and their items, then the cylinders that turn out to be one.
void main() {
  late AppDatabase db;
  late QualityFindingsRepository findings;
  late TericSerialRepairService service;

  const wrong = '770718';
  const right = '180777';

  Future<void> insertComputer(String id) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: id,
          name: id,
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> insertTank(
    String id,
    String diveId, {
    required String serial,
    required String? computerId,
    double o2 = 32,
    int order = 0,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: id,
          diveId: diveId,
          o2Percent: Value(o2),
          tankOrder: Value(order),
          transmitterSerial: Value(serial),
          computerId: Value(computerId),
        ),
      );

  Future<void> insertPrimarySource(String diveId, String computerId) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion.insert(
          id: 'src-$diveId',
          diveId: diveId,
          computerId: Value(computerId),
          isPrimary: const Value(true),
          importedAt: DateTime.utc(2026, 6, 1),
          createdAt: DateTime.utc(2026, 6, 1),
        ),
      );

  Future<void> insertItem(
    String id, {
    required String serial,
    String? name,
    String? diverId = 'me',
  }) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          diverId: Value(diverId),
          name: name ?? 'Transmitter $serial',
          type: 'transmitter',
          serialNumber: Value(serial),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> insertEntry(
    String id, {
    required String serial,
    required String label,
    required bool configured,
    String? itemId,
    String? diverId = 'me',
  }) => db
      .into(db.transmitters)
      .insert(
        TransmittersCompanion.insert(
          id: id,
          diverId: Value(diverId),
          transmitterSerial: Value(serial),
          label: label,
          tankRole: 'backGas',
          transmitterEquipmentId: Value(itemId),
          isConfigured: Value(configured),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  QualityFinding finding(
    String diveId,
    Map<String, String> tanks, {
    Map<String, String> serials = const {wrong: right},
  }) => QualityFinding(
    id: qualityFindingId(
      diveId: diveId,
      detectorId: 'teric_serial_order',
      discriminator: '',
    ),
    diveId: diveId,
    computerId: 'teric',
    detectorId: 'teric_serial_order',
    detectorVersion: 1,
    category: QualityCategory.tank,
    severity: QualitySeverity.warning,
    status: QualityStatus.open,
    params: {'tanks': tanks, 'serials': serials},
    createdAt: DateTime.utc(2026, 12, 15),
    updatedAt: DateTime.utc(2026, 12, 15),
  );

  Future<void> seed(List<QualityFinding> produced) => findings.applyScanResults(
    scopeDiveIds: {for (final f in produced) f.diveId},
    ranDetectorIds: {'teric_serial_order'},
    produced: produced,
  );

  Future<Map<String, String?>> serialsOf(String diveId) async => {
    for (final t in await (db.select(
      db.diveTanks,
    )..where((t) => t.diveId.equals(diveId))).get())
      t.id: t.transmitterSerial,
  };

  Future<List<TransmitterRow>> entries() => (db.select(
    db.transmitters,
  )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();

  setUp(() async {
    db = await setUpTestDatabase();
    QualityScanScheduler.enabled = false;
    findings = QualityFindingsRepository();
    service = TericSerialRepairService(
      findings: findings,
      nameFor: (serial) => 'Transmitter $serial',
    );
    await insertDiver(db, 'me');
    await insertComputer('teric');
    await insertComputer('perdix');
    // d1: a Perdix 2 and a Teric consolidated, both on the transmitter
    // labelled 180777; the Teric's row says 770718.
    await insertDive(db, 'd1', diverId: 'me');
    await insertPrimarySource('d1', 'perdix');
    await insertTank('p1', 'd1', serial: right, computerId: 'perdix');
    await insertTank('t1', 'd1', serial: wrong, computerId: 'teric', order: 1);
    // d2: the Teric alone.
    await insertDive(db, 'd2', diverId: 'me');
    await insertPrimarySource('d2', 'teric');
    await insertTank('t2', 'd2', serial: wrong, computerId: 'teric');
    await seed([
      finding('d1', {'t1': right}),
      finding('d2', {'t2': right}),
    ]);
  });

  tearDown(() async {
    applyGlobalTestDefaults();
    await tearDownTestDatabase();
  });

  test('corrects every dive, re-keys the entry and its item, and merges the '
      'cylinder the two computers shared', () async {
    await insertItem('item-old', serial: wrong, name: 'Swift GPS - Eric');
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
      itemId: 'item-old',
    );

    final result = await service.repairAll();

    expect(await serialsOf('d2'), {'t2': right});
    // The Perdix's row is the primary source's, so it stays.
    expect(await serialsOf('d1'), {'p1': right});
    expect(result.correctedDives, 2);
    expect(result.rekeyedEntries, 1);
    expect(result.conflicts, 0);
    expect(result.mergedDives, 1);
    expect(result.skippedMixes, 0);

    final entry = (await entries()).single;
    expect(entry.id, 'entry-old');
    expect(entry.transmitterSerial, right);
    expect(entry.label, 'Swift GPS - Eric');
    final item = await (db.select(
      db.equipment,
    )..where((e) => e.id.equals('item-old'))).getSingle();
    expect(item.serialNumber, right);
    expect(item.name, 'Swift GPS - Eric');

    for (final f in await findings.getFindings()) {
      expect(f.status, QualityStatus.resolved, reason: f.diveId);
    }
  });

  test('a placeholder name follows the corrected serial', () async {
    await insertItem('item-old', serial: wrong);
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Transmitter $wrong',
      configured: true,
      itemId: 'item-old',
    );

    await service.repairAll();

    expect((await entries()).single.label, 'Transmitter $right');
    final item = await (db.select(
      db.equipment,
    )..where((e) => e.id.equals('item-old'))).getSingle();
    expect(item.name, 'Transmitter $right');
  });

  test('cylinders on different gases get the serial but are left for the '
      'diver to merge', () async {
    await (db.update(db.diveTanks)..where((t) => t.id.equals('t1'))).write(
      const DiveTanksCompanion(o2Percent: Value(31)),
    );

    final result = await service.repairAll();

    expect(await serialsOf('d1'), {'p1': right, 't1': right});
    expect(result.mergedDives, 0);
    expect(result.skippedMixes, 1);
  });

  test('an entry the diver set up for the corrected serial already is a '
      'conflict: the reversed one stays for them to sort out', () async {
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
    );
    await insertEntry(
      'entry-right',
      serial: right,
      label: 'From the Perdix',
      configured: true,
    );

    final result = await service.repairAll();

    expect(result.conflicts, 1);
    expect(result.rekeyedEntries, 0);
    expect(
      {for (final e in await entries()) e.id: e.transmitterSerial},
      {'entry-old': wrong, 'entry-right': right},
    );
    // Nothing of the pair moves, so its findings stay open in the inbox
    // until the diver settles which entry is right.
    expect(await serialsOf('d2'), {'t2': wrong});
    expect(result.correctedDives, 0);
    for (final f in await findings.getFindings()) {
      expect(f.status, QualityStatus.open, reason: f.diveId);
    }
  });

  test('a downloaded placeholder for the corrected serial is taken over by '
      'the entry the diver set up', () async {
    await insertItem('item-old', serial: wrong, name: 'Swift GPS - Eric');
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
      itemId: 'item-old',
    );
    final placeholderItem = transmitterGearSeedId('me', right);
    final placeholderRow = autoTransmitterRowId('me', right);
    await insertItem(placeholderItem, serial: right);
    await insertEntry(
      placeholderRow,
      serial: right,
      label: 'Transmitter $right',
      configured: false,
      itemId: placeholderItem,
    );

    final result = await service.repairAll();

    expect(result.rekeyedEntries, 1);
    expect(result.conflicts, 0);
    final entry = (await entries()).single;
    // The derived id stays, so a peer downloading 180777 lands on it.
    expect(entry.id, placeholderRow);
    expect(entry.label, 'Swift GPS - Eric');
    expect(entry.transmitterSerial, right);
    expect(entry.transmitterEquipmentId, 'item-old');
  });

  test('a reversed placeholder the diver never set up goes when the '
      'corrected serial has an entry', () async {
    final placeholderItem = transmitterGearSeedId('me', wrong);
    await insertItem(placeholderItem, serial: wrong);
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Transmitter $wrong',
      configured: false,
      itemId: placeholderItem,
    );
    await insertItem('item-right', serial: right, name: 'Swift GPS - Eric');
    await insertEntry(
      'entry-right',
      serial: right,
      label: 'Swift GPS - Eric',
      configured: true,
      itemId: 'item-right',
    );

    final result = await service.repairAll();

    expect(result.rekeyedEntries, 1);
    expect(result.conflicts, 0);
    expect([for (final e in await entries()) e.id], ['entry-right']);
    // The download's placeholder item folds into the diver's item.
    final items = await (db.select(db.equipment)).get();
    expect([for (final i in items) i.id], ['item-right']);
  });

  test('another diver\'s transmitter that really is 770718 keeps its '
      'serial', () async {
    // Only "me" has a Teric. "kiyan" owns a Perdix on a transmitter whose
    // label genuinely reads 770718.
    await insertDiver(db, 'kiyan');
    await insertEntry(
      'entry-me',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
    );
    await insertEntry(
      'entry-kiyan',
      serial: wrong,
      label: 'Swift - Kiyan',
      configured: true,
      diverId: 'kiyan',
    );

    await service.repairAll();

    expect(
      {for (final e in await entries()) e.id: e.transmitterSerial},
      {'entry-kiyan': wrong, 'entry-me': right},
    );
  });

  test(
    'an entry whose serial another download also reads is a real '
    'transmitter: the tanks are corrected, the entry is left to review',
    () async {
      // A Perdix dive of "me" reads a transmitter labelled 770718: that entry
      // is not the Teric's reversed 180777.
      await insertDive(db, 'd3', diverId: 'me');
      await insertPrimarySource('d3', 'perdix');
      await insertTank('p3', 'd3', serial: wrong, computerId: 'perdix');
      await insertEntry(
        'entry-real',
        serial: wrong,
        label: 'Stage 770718',
        configured: true,
      );

      final result = await service.repairAll();

      expect(await serialsOf('d2'), {'t2': right});
      expect(await serialsOf('d3'), {'p3': wrong});
      expect((await entries()).single.transmitterSerial, wrong);
      expect(result.rekeyedEntries, 0);
      expect(result.conflicts, 1);
    },
  );

  test('a finding with no tank to change still re-keys the entry', () async {
    // The tanks were re-parsed to 180777 before the repair ran.
    await db
        .update(db.diveTanks)
        .write(const DiveTanksCompanion(transmitterSerial: Value(right)));
    await findings.resolveAll([
      for (final f in await findings.getFindings()) f.id,
    ]);
    await seed([finding('d2', {})]);
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
    );

    final result = await service.repairAll();

    expect(result.rekeyedEntries, 1);
    expect(result.correctedDives, 0);
    expect((await entries()).single.transmitterSerial, right);
  });

  test('a download\'s placeholder moves to the ids the corrected serial '
      'derives, so a peer downloading it converges on the same rows', () async {
    final oldItem = transmitterGearSeedId('me', wrong);
    final oldRow = autoTransmitterRowId('me', wrong);
    await insertItem(oldItem, serial: wrong);
    await insertEntry(
      oldRow,
      serial: wrong,
      label: 'Transmitter $wrong',
      configured: false,
      itemId: oldItem,
    );

    final result = await service.repairAll();

    expect(result.rekeyedEntries, 1);
    final entry = (await entries()).single;
    expect(entry.id, autoTransmitterRowId('me', right));
    expect(entry.transmitterSerial, right);
    expect(entry.transmitterEquipmentId, transmitterGearSeedId('me', right));
    final items = await (db.select(
      db.equipment,
    )..where((e) => e.type.equals('transmitter'))).get();
    expect([for (final i in items) i.serialNumber], [right]);
  });

  test('reversed pairs that undo each other leave both entries alone: the '
      'registry cannot say which transmitter each placeholder was', () async {
    // d1's Teric says its 770718 is 180777; a finding on d2 says another
    // Teric's 180777 is 770718. Two transmitters, two placeholders.
    await (db.update(db.diveTanks)..where((t) => t.id.equals('t2'))).write(
      const DiveTanksCompanion(transmitterSerial: Value('123456')),
    );
    await findings.resolveAll([
      for (final f in await findings.getFindings()) f.id,
    ]);
    await seed([
      finding('d1', {'t1': right}),
      finding('d2', {}, serials: {right: wrong}),
    ]);
    await insertItem('item-a', serial: wrong);
    await insertEntry(
      'entry-a',
      serial: wrong,
      label: 'Transmitter $wrong',
      configured: false,
      itemId: 'item-a',
    );
    // The other transmitter's placeholder, as its download made it.
    final entryB = autoTransmitterRowId('me', right);
    await insertItem('item-b', serial: right);
    await insertEntry(
      entryB,
      serial: right,
      label: 'Transmitter $right',
      configured: false,
      itemId: 'item-b',
    );

    final result = await service.repairAll();

    expect(await serialsOf('d1'), {'p1': right});
    expect(
      {for (final e in await entries()) e.id: e.transmitterSerial},
      {'entry-a': wrong, entryB: right},
    );
    expect(result.rekeyedEntries, 0);
  });

  test('a merge that fails is counted for the summary', () async {
    final result = await TericSerialRepairService(
      findings: findings,
      duplicates: _Merges(),
      nameFor: (serial) => 'Transmitter $serial',
    ).repairAll();

    expect(result.failedMerges, 1);
    expect(result.correctedDives, 2);
  });

  test(
    'a merge step that throws keeps the corrections and their Undo',
    () async {
      final result = await TericSerialRepairService(
        findings: findings,
        duplicates: _Merges(throws: true),
        nameFor: (serial) => 'Transmitter $serial',
      ).repairAll();

      expect(result.correctedDives, 2);
      expect(result.operationIds, isNotEmpty);
      expect(await serialsOf('d2'), {'t2': right});
      expect(await findings.getFindings(status: QualityStatus.open), isEmpty);
    },
  );

  test('a tank edited since the scan is left alone', () async {
    await (db.update(db.diveTanks)..where((t) => t.id.equals('t2'))).write(
      const DiveTanksCompanion(transmitterSerial: Value('123456')),
    );

    final result = await service.repairAll();

    expect(await serialsOf('d2'), {'t2': '123456'});
    expect(result.correctedDives, 1);
  });

  test('one Undo puts every cylinder, entry and item back', () async {
    await insertItem('item-old', serial: wrong, name: 'Swift GPS - Eric');
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
      itemId: 'item-old',
    );

    final result = await service.repairAll();
    expect(result.operationIds, isNotEmpty);

    final whole = await undoTericSerialRepair(
      result,
      revert: ChangeLogRevertService(afterDiveWrites: (_) {}),
    );

    expect(whole, isTrue);
    expect(await serialsOf('d1'), {'p1': right, 't1': wrong});
    expect(await serialsOf('d2'), {'t2': wrong});
    expect((await entries()).single.transmitterSerial, wrong);
    final item = await (db.select(
      db.equipment,
    )..where((e) => e.id.equals('item-old'))).getSingle();
    expect(item.serialNumber, wrong);
  });

  test('an item the diver made, which a download\'s placeholder linked by '
      'its serial, takes the corrected serial and stays linked', () async {
    await insertItem('item-mine', serial: wrong, name: 'Rear tank');
    await insertEntry(
      autoTransmitterRowId('me', wrong),
      serial: wrong,
      label: 'Transmitter $wrong',
      configured: false,
      itemId: 'item-mine',
    );

    final result = await service.repairAll();

    expect(result.rekeyedEntries, 1);
    final entry = (await entries()).single;
    expect(entry.id, autoTransmitterRowId('me', right));
    expect(entry.transmitterEquipmentId, 'item-mine');
    final items = await (db.select(
      db.equipment,
    )..where((e) => e.type.equals('transmitter'))).get();
    expect({for (final i in items) i.id: i.serialNumber}, {'item-mine': right});
    expect(items.single.name, 'Rear tank');
  });

  test('a diver-less placeholder never folds into another diver\'s item, '
      'and is not removed with nothing in its place', () async {
    // d9 has no diver; "me" set up the transmitter labelled 180777.
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd9',
            diveDateTime: 3000,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await insertPrimarySource('d9', 'teric');
    await insertTank('t9', 'd9', serial: wrong, computerId: 'teric');
    await seed([
      finding('d1', {'t1': right}),
      finding('d2', {'t2': right}),
      finding('d9', {'t9': right}),
    ]);
    await insertItem('item-me', serial: right, name: 'Swift GPS - Eric');
    await insertEntry(
      'entry-me',
      serial: right,
      label: 'Swift GPS - Eric',
      configured: true,
      itemId: 'item-me',
    );
    final looseItem = transmitterGearSeedId(null, wrong);
    await insertItem(looseItem, serial: wrong, diverId: null);
    await insertEntry(
      autoTransmitterRowId(null, wrong),
      serial: wrong,
      label: 'Transmitter $wrong',
      configured: false,
      itemId: looseItem,
      diverId: null,
    );

    await service.repairAll();

    expect(await serialsOf('d9'), {'t9': right});
    final mine = await (db.select(
      db.equipment,
    )..where((e) => e.id.equals('item-me'))).getSingle();
    expect(mine.serialNumber, right);
    expect(mine.name, 'Swift GPS - Eric');
    // The diver-less placeholder keeps an entry and its own item.
    final loose = [
      for (final e in await entries())
        if (e.diverId == null) e,
    ];
    expect(loose, hasLength(1));
    expect(loose.single.transmitterEquipmentId, isNotNull);
    expect(
      await (db.select(
        db.equipment,
      )..where((e) => e.id.equals(loose.single.transmitterEquipmentId!))).get(),
      hasLength(1),
    );
    expect({
      for (final e in await entries()) e.id: e.diverId,
    }, containsPair('entry-me', 'me'));
  });

  test('a diver-less entry never takes over another diver\'s placeholder for '
      'the corrected serial', () async {
    await insertDiver(db, 'bob');
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd9',
            diveDateTime: 3000,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await insertPrimarySource('d9', 'teric');
    await insertTank('t9', 'd9', serial: wrong, computerId: 'teric');
    await seed([
      finding('d1', {'t1': right}),
      finding('d2', {'t2': right}),
      finding('d9', {'t9': right}),
    ]);
    // A diver-less entry the diver set up, and bob's download placeholder
    // for the corrected serial.
    await insertItem('item-loose', serial: wrong, diverId: null);
    await insertEntry(
      'entry-loose',
      serial: wrong,
      label: 'Swift GPS',
      configured: true,
      itemId: 'item-loose',
      diverId: null,
    );
    final bobItem = transmitterGearSeedId('bob', right);
    await insertItem(bobItem, serial: right, diverId: 'bob');
    final bobRow = autoTransmitterRowId('bob', right);
    await insertEntry(
      bobRow,
      serial: right,
      label: 'Transmitter $right',
      configured: false,
      itemId: bobItem,
      diverId: 'bob',
    );

    final result = await service.repairAll();

    expect(await serialsOf('d9'), {'t9': right});
    final byId = {for (final e in await entries()) e.id: e};
    expect(byId[bobRow]?.diverId, 'bob');
    expect(byId['entry-loose']?.transmitterSerial, wrong);
    expect(result.conflicts, 1);
  });

  test('a planned dive on the reversed serial is no download reading it: the '
      'entry moves and the plan follows', () async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'plan',
            diverId: const Value('me'),
            diveDateTime: 4000,
            isPlanned: const Value(true),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await insertTank('pt', 'plan', serial: wrong, computerId: null);
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
    );

    final result = await service.repairAll();

    expect(result.conflicts, 0);
    expect(result.rekeyedEntries, 1);
    expect((await entries()).single.transmitterSerial, right);
    expect(await serialsOf('plan'), {'pt': right});
  });

  test('a plan and an entry that hold the reversed serial with a leading zero '
      'move together (#3367)', () async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'plan',
            diverId: const Value('me'),
            diveDateTime: 4000,
            isPlanned: const Value(true),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await insertTank('pt', 'plan', serial: '0$wrong', computerId: null);
    await insertEntry(
      'entry-old',
      serial: '0$wrong',
      label: 'Swift GPS',
      configured: true,
    );

    await service.repairAll();

    expect((await entries()).single.transmitterSerial, right);
    expect(await serialsOf('plan'), {'pt': right});
  });

  test('a reversed placeholder gives way to the entry the diver set up, not '
      'to a second placeholder (#3367)', () async {
    for (final (id, serial) in [('gone', wrong), ('dl', right)]) {
      await insertItem(id, serial: serial);
      await insertEntry(
        id,
        serial: serial,
        label: 'Transmitter $serial',
        configured: false,
        itemId: id,
      );
    }
    await insertItem('mine', serial: '0$right', name: 'Zeagle');
    await insertEntry(
      'mine',
      serial: '0$right',
      label: 'Zeagle',
      configured: true,
      itemId: 'mine',
    );

    final result = await service.repairAll();

    expect(result.conflicts, 0);
    expect([for (final e in await entries()) e.id], ['dl', 'mine']);
  });

  test('a draft adopted from a plan is no download reading the reversed '
      'serial either: the entry moves and the draft follows', () async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'draft',
            diverId: const Value('me'),
            diveDateTime: 5000,
            isDraft: const Value(true),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await insertTank('dt', 'draft', serial: wrong, computerId: null);
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
    );

    final result = await service.repairAll();

    expect(result.conflicts, 0);
    expect(result.rekeyedEntries, 1);
    expect((await entries()).single.transmitterSerial, right);
    expect(await serialsOf('draft'), {'dt': right});
  });

  test(
    'a diver\'s run leaves another diver\'s dives and findings alone',
    () async {
      await insertDiver(db, 'bob');
      await insertDive(db, 'd5', diverId: 'bob');
      await insertPrimarySource('d5', 'teric');
      await insertTank('t5', 'd5', serial: wrong, computerId: 'teric');
      await seed([
        finding('d1', {'t1': right}),
        finding('d2', {'t2': right}),
        finding('d5', {'t5': right}),
      ]);

      final result = await service.repairAll(diverId: 'me');

      expect(result.correctedDives, 2);
      expect(await serialsOf('d2'), {'t2': right});
      expect(await serialsOf('d5'), {'t5': wrong});
      final open = await findings.getFindings(status: QualityStatus.open);
      expect([for (final f in open) f.diveId], ['d5']);
    },
  );

  test('a registry that cannot be read once the cylinders are corrected '
      'leaves its entries to review and keeps the Undo', () async {
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Swift GPS - Eric',
      configured: true,
    );

    final result = await TericSerialRepairService(
      findings: findings,
      transmitters: _FlakyRegistry(),
      nameFor: (serial) => 'Transmitter $serial',
    ).repairAll();

    expect(result.correctedDives, 2);
    expect(result.conflicts, 1);
    expect(result.operationIds, isNotEmpty);
    expect(await serialsOf('d2'), {'t2': right});
    expect((await entries()).single.transmitterSerial, wrong);
  });

  test('a placeholder named in another language the app speaks is renamed '
      'too', () async {
    // A re-parse names placeholders in the platform language (German here),
    // while this run names them in the app's (English).
    await insertItem('item-old', serial: wrong, name: 'Sender $wrong');
    await insertEntry(
      'entry-old',
      serial: wrong,
      label: 'Sender $wrong',
      configured: true,
      itemId: 'item-old',
    );

    await service.repairAll();

    expect((await entries()).single.label, 'Transmitter $right');
    final item = await (db.select(
      db.equipment,
    )..where((e) => e.id.equals('item-old'))).getSingle();
    expect(item.name, 'Transmitter $right');
  });

  test('a finding whose dive went away mid-run moves no diver-less '
      'entry', () async {
    final looseItem = transmitterGearSeedId(null, wrong);
    await insertItem(looseItem, serial: wrong, diverId: null);
    await insertEntry(
      autoTransmitterRowId(null, wrong),
      serial: wrong,
      label: 'Transmitter $wrong',
      configured: false,
      itemId: looseItem,
      diverId: null,
    );

    final result = await TericSerialRepairService(
      findings: _WithGoneDive(finding('gone', {'tg': right})),
      nameFor: (serial) => 'Transmitter $serial',
    ).repairAll();

    expect(result.rekeyedEntries, 0);
    expect(
      {for (final e in await entries()) e.id: e.transmitterSerial},
      {autoTransmitterRowId(null, wrong): wrong},
    );
  });

  test('nothing open is nothing to do', () async {
    await findings.resolveAll([
      for (final f in await findings.getFindings()) f.id,
    ]);

    final result = await service.repairAll();

    expect(result.correctedDives, 0);
    expect(result.operationIds, isEmpty);
    expect(await serialsOf('d2'), {'t2': wrong});
  });
}
