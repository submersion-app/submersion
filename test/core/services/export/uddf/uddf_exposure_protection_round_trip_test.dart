import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// The exposure protection recorded on a dive (issue #5144) survives a UDDF
/// backup and restore.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Future<String> seedAndExport(ExposureProtection? protection) async {
    final diverId = await createTestDiver();
    final dives = DiveRepository();
    await dives.createDive(
      domain.Dive(
        id: 'd1',
        diverId: diverId,
        dateTime: DateTime(2026, 11, 27, 9),
        exposureProtection: protection,
      ),
    );
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: await dives.getAllDives(),
    );
  }

  Future<domain.Dive> restore(String xml) async {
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
    return (await DiveRepository().getAllDives()).single;
  }

  test('the export writes the protection', () async {
    final xml = await seedAndExport(ExposureProtection.semiDry);
    expect(xml, contains('<exposureprotection>semiDry</exposureprotection>'));
  });

  test('every value survives a backup and restore', () async {
    for (final protection in ExposureProtection.values) {
      final xml = await seedAndExport(protection);
      expect(
        (await restore(xml)).exposureProtection,
        protection,
        reason: protection.name,
      );
      await tearDownTestDatabase();
      await setUpTestDatabase();
    }
  });

  test('a dive without one writes nothing and restores without one', () async {
    final xml = await seedAndExport(null);
    expect(xml, isNot(contains('exposureprotection')));
    expect((await restore(xml)).exposureProtection, isNull);
  });
}
