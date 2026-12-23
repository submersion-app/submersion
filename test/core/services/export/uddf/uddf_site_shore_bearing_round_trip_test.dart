import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A site's bearing to shore (issue #5686) through a UDDF backup and
/// restore, in Submersion's own site element.
void main() {
  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() async => tearDownTestDatabase());

  Future<DiveSite> restore(String xml) async {
    await tearDownTestDatabase();
    await setUpTestDatabase();
    final payload = await UddfImportParser().parse(
      Uint8List.fromList(utf8.encode(xml)),
    );
    final data = UddfImportResult(
      sites: payload.entitiesOf(ImportEntityType.sites),
    );
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: await createTestDiver(),
    );
    return (await SiteRepository().getAllSites()).single;
  }

  Future<String> export({double? bearing}) async {
    final diverId = await createTestDiver();
    final site = await SiteRepository().createSite(
      DiveSite(
        id: '',
        name: 'Octopus Hole',
        diverId: diverId,
        shoreBearingDeg: bearing,
      ),
    );
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      sites: [site],
    );
  }

  test('a site keeps its bearing to shore', () async {
    final xml = await export(bearing: 275);
    expect(xml, contains('<siteshorebearing>275.0</siteshorebearing>'));
    expect((await restore(xml)).shoreBearingDeg, 275);
  });

  test('north survives as a bearing', () async {
    final xml = await export(bearing: 0);
    expect((await restore(xml)).shoreBearingDeg, 0);
  });

  test('a site without one writes no element and reads none', () async {
    final xml = await export();
    expect(xml, isNot(contains('<siteshorebearing')));
    expect((await restore(xml)).shoreBearingDeg, isNull);
  });

  test('a bearing past the compass is wrapped onto it', () async {
    final xml = (await export(
      bearing: 275,
    )).replaceFirst('>275.0</siteshorebearing>', '>725</siteshorebearing>');
    expect((await restore(xml)).shoreBearingDeg, 5);
  });

  test('a bearing that is not a number reads as none', () async {
    final xml = (await export(
      bearing: 275,
    )).replaceFirst('>275.0</siteshorebearing>', '>west</siteshorebearing>');
    final site = await restore(xml);
    expect(site.name, 'Octopus Hole');
    expect(site.shoreBearingDeg, isNull);
  });
}
