import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A dive center's opening hours survive a UDDF export and import
/// (issue #4667).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final hours = OpeningHours(
    schedules: [
      OpeningSchedule(
        days: {
          DateTime.monday: DayHours.ranges(const [TimeRange(1020, 1200)]),
          DateTime.saturday: DayHours.ranges(const [
            TimeRange(600, 840),
            TimeRange(900, 1020),
          ]),
        },
      ),
    ],
    note: 'Trimix on Wednesdays',
  );

  Future<String> export(OpeningHours? hours) async {
    final diverId = await createTestDiver();
    await DiveCenterRepository().createDiveCenter(
      DiveCenter(
        id: '',
        diverId: diverId,
        name: 'Reef Divers',
        openingHours: hours,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      diveCenters: await DiveCenterRepository().getAllDiveCenters(),
    );
  }

  Future<DiveCenter> restore(String xml) async {
    await tearDownTestDatabase();
    await setUpTestDatabase();
    final diverId = await createTestDiver();
    final parsed = await ExportService().importAllDataFromUddf(xml);
    await UddfEntityImporter().import(
      data: parsed,
      selections: UddfImportSelections.selectAll(parsed),
      repositories: buildRepositories(),
      diverId: diverId,
    );
    return (await DiveCenterRepository().getAllDiveCenters()).single;
  }

  test('opening hours round-trip', () async {
    expect((await restore(await export(hours))).openingHours, hours);
  });

  test('a center with no hours writes none and imports none', () async {
    final xml = await export(null);
    expect(xml, isNot(contains('openinghours')));
    expect((await restore(xml)).openingHours, isNull);
  });

  test('hours that cannot be read import as none', () async {
    final xml = (await export(hours)).replaceFirst(
      RegExp('<openinghours>.*?</openinghours>', dotAll: true),
      '<openinghours>Mon to Fri</openinghours>',
    );
    expect(xml, contains('Mon to Fri'));
    expect((await restore(xml)).openingHours, isNull);
  });
}
