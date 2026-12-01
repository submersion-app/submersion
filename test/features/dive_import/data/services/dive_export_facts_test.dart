import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db.customSelect('SELECT 1').get();
  });

  tearDown(() => db.close());

  Future<void> addDive(String id, {String? computerId}) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: 0,
          computerId: Value(computerId),
          createdAt: 1,
          updatedAt: 4242,
        ),
      );

  Future<void> addComputer(String id, String manufacturer, String model) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: id,
          name: model,
          manufacturer: Value(manufacturer),
          model: Value(model),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> addSource(String diveId, String computerId) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion.insert(
          id: 'src-$diveId-$computerId',
          diveId: diveId,
          computerId: Value(computerId),
          importedAt: DateTime.utc(2024),
          createdAt: DateTime.utc(2024),
        ),
      );

  test('reads the version of a dive from a dive computer', () async {
    await addComputer('perdix', 'Shearwater', 'Perdix');
    await addDive('d1', computerId: 'perdix');

    final facts = await readDiveExportFacts(db, 'd1');

    expect(facts!.syncVersion, 4242);
    expect(facts.recordedByAppleWatch, isFalse);
  });

  test('sees an Apple Watch that recorded the dive', () async {
    await addComputer('watch', 'Apple', 'Apple Watch');
    await addDive('d1', computerId: 'watch');

    expect((await readDiveExportFacts(db, 'd1'))!.recordedByAppleWatch, isTrue);
  });

  test('sees an Apple Watch merged in as another source', () async {
    await addComputer('perdix', 'Shearwater', 'Perdix');
    await addComputer('watch', 'Apple', 'Apple Watch');
    await addDive('d1', computerId: 'perdix');
    await addSource('d1', 'perdix');
    await addSource('d1', 'watch');

    expect((await readDiveExportFacts(db, 'd1'))!.recordedByAppleWatch, isTrue);
  });

  test('is null for a dive that is gone', () async {
    expect(await readDiveExportFacts(db, 'gone'), isNull);
  });
}
