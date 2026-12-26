import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A dive center's WhatsApp number survives a UDDF export and import, apart
/// from its phone number (issue #5660).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Future<String> export({String? whatsapp}) async {
    final diverId = await createTestDiver();
    await DiveCenterRepository().createDiveCenter(
      DiveCenter(
        id: '',
        diverId: diverId,
        name: 'Reef Divers',
        phone: '+62 361 555 0188',
        whatsapp: whatsapp,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      diveCenters: await DiveCenterRepository().getAllDiveCenters(),
    );
  }

  test('the number round-trips', () async {
    final xml = await export(whatsapp: '+62 812 3456 7890');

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

    final center = (await DiveCenterRepository().getAllDiveCenters()).single;
    expect(center.whatsapp, '+62 812 3456 7890');
    expect(center.phone, '+62 361 555 0188');
  });

  test('a center without one exports no element', () async {
    final xml = XmlDocument.parse(await export());
    expect(xml.findAllElements('whatsapp'), isEmpty);
  });
}
