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

/// A dive's weather conditions (issue #5578) survive a UDDF backup and
/// restore.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Future<String> seedAndExport(Set<WeatherCondition> conditions) async {
    final diverId = await createTestDiver();
    final dives = DiveRepository();
    await dives.createDive(
      domain.Dive(
        id: 'd1',
        diverId: diverId,
        dateTime: DateTime(2026, 11, 27, 9),
        weatherConditions: conditions,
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

  test('UDDF round trip keeps {haze, thunderstorm}', () async {
    final xml = await seedAndExport({
      WeatherCondition.thunderstorm,
      WeatherCondition.haze,
    });
    expect(xml, contains('<weathercondition>haze</weathercondition>'));
    expect(xml, contains('<weathercondition>thunderstorm</weathercondition>'));
    expect((await restore(xml)).weatherConditions, {
      WeatherCondition.haze,
      WeatherCondition.thunderstorm,
    });
  });

  test('a dive without conditions writes none and restores none', () async {
    final xml = await seedAndExport(const {});
    expect(xml, isNot(contains('weathercondition')));
    expect((await restore(xml)).weatherConditions, isEmpty);
  });
}
