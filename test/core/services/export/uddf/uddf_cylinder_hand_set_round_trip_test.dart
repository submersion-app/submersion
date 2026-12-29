import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide DiveTank, Dive;
import 'package:submersion/core/services/export/uddf/uddf_export_builders.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:xml/xml.dart';

import '../../../../helpers/test_database.dart';

/// The cylinder values the diver set by hand (issue #5057) ride the backup
/// in each `<tankdata>`, as the dive's own ride `<handsetfields>` (issue
/// #4909): a restored backup that lost them would let the next re-parse or
/// resync overwrite those values.
void main() {
  Dive makeDive(List<DiveTank> tanks) => Dive(
    id: 'dive-1',
    diveNumber: 1,
    dateTime: DateTime(2026, 12, 6, 10),
    bottomTime: const Duration(minutes: 45),
    maxDepth: 25.0,
    tanks: tanks,
  );

  List<XmlElement> tankElements(Dive dive, {bool backup = true}) {
    final builder = XmlBuilder();
    builder.element(
      'root',
      nest: () => UddfExportBuilders.writeTankData(
        builder,
        dive,
        includeHandSetFields: backup,
      ),
    );
    return builder
        .buildDocument()
        .findAllElements('tankdata')
        .toList(growable: false);
  }

  test('a cylinder with nothing set by hand writes no handsetfields', () {
    final tanks = tankElements(makeDive([const DiveTank(id: 't1')]));

    expect(tanks.single.findElements('handsetfields'), isEmpty);
  });

  test('a cylinder\'s marks write into its own tankdata', () {
    final tanks = tankElements(
      makeDive([
        const DiveTank(id: 't1', handSetFields: '["endPressure","gasMix"]'),
        const DiveTank(id: 't2', order: 1),
      ]),
    );

    expect(
      tanks.first.findElements('handsetfields').single.innerText,
      '["endPressure","gasMix"]',
    );
    expect(tanks.last.findElements('handsetfields'), isEmpty);
  });

  // A shared file goes to other people: the marks say who set the values,
  // and the dive's own marks stay out of it too.
  test('a dives-only share writes no cylinder marks', () {
    final tanks = tankElements(
      makeDive([const DiveTank(id: 't1', handSetFields: '["gasMix"]')]),
      backup: false,
    );

    expect(tanks.single.findElements('handsetfields'), isEmpty);
  });

  test('a backup carrying a cylinder\'s handsetfields reads it back', () async {
    const backup = '''
<uddf version="3.2.0">
  <generator><name>Submersion</name></generator>
  <gasdefinitions>
    <mix id="mix1"><o2>0.18</o2><he>0.45</he></mix>
  </gasdefinitions>
  <profiledata><repetitiongroup><dive id="d1">
    <informationbeforedive>
      <datetime>2026-12-06T10:00:00</datetime>
      <divenumber>1</divenumber>
    </informationbeforedive>
    <informationafterdive>
      <greatestdepth>25</greatestdepth>
      <diveduration>2700</diveduration>
    </informationafterdive>
    <tankdata id="tank_t1">
      <link ref="mix1"/>
      <tankpressurebegin>20000000</tankpressurebegin>
      <tankpressureend>6000000</tankpressureend>
      <tankorder>0</tankorder>
      <handsetfields>["endPressure","gasMix"]</handsetfields>
    </tankdata>
  </dive></repetitiongroup></profiledata>
</uddf>''';

    final result = await UddfFullImportService().importAllDataFromUddf(backup);

    final tanks = (result.dives.single['tanks'] as List)
        .cast<Map<String, dynamic>>();
    expect(tanks.single['handSetFields'], '["endPressure","gasMix"]');
  });

  group('the dive repository', () {
    late AppDatabase db;

    setUp(() async {
      db = await setUpTestDatabase();
    });

    tearDown(tearDownTestDatabase);

    test('loads a cylinder\'s marks, so the export can write them', () async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'dive-1',
              diveDateTime: 1000,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: 't1',
              diveId: 'dive-1',
              handSetFields: const Value('["gasMix"]'),
            ),
          );

      final repo = DiveRepository();
      final dive = await repo.getDiveById('dive-1');
      // The backup reads its dives through the list mapper.
      final listed = await repo.getAllDives();

      expect(dive!.tanks.single.handSetFields, '["gasMix"]');
      expect(listed.single.tanks.single.handSetFields, '["gasMix"]');
    });

    test('a restored dive keeps its cylinder marks', () async {
      await DiveRepository().createDive(
        makeDive([const DiveTank(id: 't1', handSetFields: '["volume"]')]),
      );

      final row = await (db.select(
        db.diveTanks,
      )..where((t) => t.id.equals('t1'))).getSingle();
      expect(row.handSetFields, '["volume"]');
    });

    test('an edit never writes the marks: the Save marks itself', () async {
      final repo = DiveRepository();
      await repo.createDive(
        makeDive([const DiveTank(id: 't1', handSetFields: '["volume"]')]),
      );

      // An edit flow rebuilds the tank field by field, without the marks.
      await repo.updateDive(makeDive([const DiveTank(id: 't1', volume: 12)]));

      final row = await (db.select(
        db.diveTanks,
      )..where((t) => t.id.equals('t1'))).getSingle();
      expect(row.handSetFields, '["volume"]');
    });
  });
}
