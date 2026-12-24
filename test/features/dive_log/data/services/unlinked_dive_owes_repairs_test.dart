import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_source_removal_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_split_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_uncombine_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';

import '../../../../helpers/test_database.dart';

/// Issue #6053. The computer filter reads `dives.computer_id`. Some changes
/// leave a dive without it although its sources or its computer's name say
/// which computer it is, and only the data repairs link it again. A healthy
/// launch skips those, so the change has to leave them owed.
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  final start = DateTime.utc(2026, 5, 1, 10);

  Future<bool> owed() async => (await OpenCheckStore.read(db)).repairsOwed;
  Future<void> repair() async => (await RepairDebt.begin(db)).settle();
  Future<void> healthy() async {
    await repair();
    expect(await owed(), isFalse);
  }

  Future<String?> computerOf(String diveId) async => (await (db.select(
    db.dives,
  )..where((t) => t.id.equals(diveId))).getSingle()).computerId;

  Future<void> insertDiver(String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion.insert(id: id, name: id, createdAt: 1, updatedAt: 1),
      );

  Future<void> insertComputer(String id, {String diverId = 'me'}) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: id,
          name: id,
          diverId: Value(diverId),
          model: Value(id),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> insertDive(
    String id, {
    String? model,
    DateTime? at,
    List<domain.DiveProfilePoint> profile = const [],
  }) async {
    await dives.createDive(
      domain.Dive(
        id: id,
        diverId: 'me',
        dateTime: at ?? start,
        entryTime: at ?? start,
        runtime: const Duration(minutes: 30),
        maxDepth: 18,
        diveComputerModel: model,
        profile: profile,
      ),
    );
  }

  /// A source a download wrote when [computerId] is given, and one a file
  /// import wrote, which names its computer only by [model], when not.
  Future<void> insertSource(
    String id,
    String diveId, {
    String? computerId,
    String? model,
    bool isPrimary = true,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion.insert(
          id: id,
          diveId: diveId,
          importedAt: start,
          createdAt: start,
          isPrimary: Value(isPrimary),
          computerId: Value(computerId),
          computerModel: Value(model ?? computerId),
          sourceFormat: Value(computerId == null ? 'uddf' : 'dive_computer'),
        ),
      );

  const profile = [
    domain.DiveProfilePoint(timestamp: 0, depth: 0),
    domain.DiveProfilePoint(timestamp: 900, depth: 18),
    domain.DiveProfilePoint(timestamp: 1800, depth: 0),
  ];

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    await insertDiver('me');
    await insertComputer('Teric');
    await insertComputer('Perdix');
  });
  tearDown(tearDownTestDatabase);

  /// Dive `d`, downloaded from the Teric, with a second source.
  Future<void> insertTwoSourceDive({String? secondComputerId}) async {
    await insertDive('d');
    await insertSource('first', 'd', computerId: 'Teric');
    await insertSource(
      'second',
      'd',
      computerId: secondComputerId,
      model: 'Perdix',
      isPrimary: false,
    );
    await healthy();
    expect(await computerOf('d'), 'Teric');
  }

  test('a file-imported source split off a dive', () async {
    await insertTwoSourceDive();

    final splitId = await DiveSplitService(
      dives,
    ).split(diveId: 'd', sourceId: 'second');
    expect(await computerOf(splitId), isNull);
    expect(await owed(), isTrue);

    await repair();
    expect(await computerOf(splitId), 'Perdix');
  });

  test('a downloaded source split off a dive owes nothing', () async {
    await insertTwoSourceDive(secondComputerId: 'Perdix');

    final splitId = await DiveSplitService(
      dives,
    ).split(diveId: 'd', sourceId: 'second');
    expect(await computerOf(splitId), 'Perdix');
    expect(await owed(), isFalse);
  });

  test('a removed source that leaves a file import in its place', () async {
    await insertTwoSourceDive();

    await DiveSourceRemovalService().remove(diveId: 'd', sourceId: 'first');
    expect(await computerOf('d'), isNull);
    expect(await owed(), isTrue);

    await repair();
    expect(await computerOf('d'), 'Perdix');
  });

  test('a combined pair of file imports taken apart', () async {
    for (final (id, at) in [
      ('a', start),
      ('b', start.add(const Duration(hours: 1))),
    ]) {
      await insertDive(id, model: 'Perdix', at: at, profile: profile);
      await insertSource('source-$id', id, model: 'Perdix');
    }
    await healthy();
    final merged = (await DiveMergeService(
      dives,
    ).apply(['a', 'b'])).mergedDive.id;
    await healthy();
    expect(await computerOf(merged), 'Perdix');

    final restored = await DiveUncombineService(dives).separate(diveId: merged);
    expect(await owed(), isTrue);

    await repair();
    for (final id in [merged, ...restored]) {
      expect(await computerOf(id), 'Perdix');
    }
  });

  test('a download folded into a dive logged by hand', () async {
    await insertDive('logged', profile: profile);
    await insertDive('downloaded', profile: profile);
    await insertSource('source', 'downloaded', computerId: 'Teric');
    await healthy();
    expect(await computerOf('logged'), isNull);

    await DiveConsolidationService(
      dives,
    ).apply(targetDiveId: 'logged', secondaryDiveIds: ['downloaded']);
    expect(await owed(), isTrue);

    await repair();
    expect(await computerOf('logged'), 'Teric');
  });

  test('a deleted computer whose dive names another one', () async {
    await insertTwoSourceDive(secondComputerId: 'Perdix');

    await DiveComputerRepository().deleteComputer('Teric');
    expect(await computerOf('d'), isNull);
    expect(await owed(), isTrue);

    await repair();
    expect(await computerOf('d'), 'Perdix');
  });

  test('a deleted computer that was the only one owes nothing', () async {
    await insertDive('d');
    await insertSource('first', 'd', computerId: 'Teric');
    await healthy();

    await DiveComputerRepository().deleteComputer('Teric');
    expect(await computerOf('d'), isNull);
    expect(await owed(), isFalse);
  });

  /// Dive `d` of `me`, on a computer of `them` that is not in its gear, so
  /// deleting `them` does not hand the computer over with the gear.
  Future<void> insertDiveOnTheirComputer({String? model}) async {
    await insertDiver('them');
    await insertComputer('Borrowed', diverId: 'them');
    await insertDive('d', model: model);
    await DiveComputerRepository().attributeDiveToComputer(
      diveId: 'd',
      computerId: 'Borrowed',
    );
    await healthy();
    await (db.delete(
      db.diveEquipment,
    )..where((t) => t.diveId.equals('d'))).go();
    expect(await computerOf('d'), 'Borrowed');
  }

  test('a deleted diver whose computer a file import was on', () async {
    await insertDiveOnTheirComputer(model: 'Perdix');

    await DiverRepository().deleteDiverWithReassignment('them');
    expect(await computerOf('d'), isNull);
    expect(await owed(), isTrue);

    await repair();
    expect(await computerOf('d'), 'Perdix');
  });

  test('a deleted diver whose computer a nameless dive was on', () async {
    await insertDiveOnTheirComputer();

    await DiverRepository().deleteDiverWithReassignment('them');
    expect(await computerOf('d'), isNull);
    expect(await owed(), isFalse);
  });

  test('a dive put back with the name of its computer', () async {
    await healthy();
    await insertDive('d', model: 'Perdix');
    expect(await owed(), isTrue);

    await repair();
    expect(await computerOf('d'), 'Perdix');
  });
}
