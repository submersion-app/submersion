import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// The numbers agencies give a dive center survive a UDDF export and import
/// (issue #5661).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Future<String> export(Map<String, String> numbers) async {
    final diverId = await createTestDiver();
    await DiveCenterRepository().createDiveCenter(
      DiveCenter(
        id: '',
        diverId: diverId,
        name: 'Reef Divers',
        affiliations: const ['SSI', 'SNSI', 'PADI'],
        affiliationNumbers: numbers,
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

  test('each number comes back with its affiliation', () async {
    final center = await restore(
      await export({'SSI': '810100', 'SNSI': '2141 & <b>'}),
    );
    expect(center.affiliations, ['SSI', 'SNSI', 'PADI']);
    expect(center.affiliationNumbers, {'SSI': '810100', 'SNSI': '2141 & <b>'});
  });

  test('a center with no numbers writes none and imports none', () async {
    final xml = await export(const {});
    expect(xml, isNot(contains('affiliationnumbers')));
    expect((await restore(xml)).affiliationNumbers, isEmpty);
  });

  test('a number that names no agency is left out', () {
    final center = XmlDocument.parse(
      '<center><name>Reef</name><affiliationnumbers>'
      '<number>1</number><number agency="SSI"> 810100 </number>'
      '</affiliationnumbers></center>',
    ).rootElement;
    expect(UddfImportParsers.parseDiveCenter(center)['affiliationNumbers'], {
      'SSI': '810100',
    });
  });
}
