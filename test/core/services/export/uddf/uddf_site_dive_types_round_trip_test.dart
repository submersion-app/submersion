import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_dive_type_repository.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_repository.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_dive_type_link.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A site's own dive types and the site type to dive type mapping through
/// a UDDF backup and restore (issue #2026), restored the way the import
/// wizard does.
void main() {
  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() async => tearDownTestDatabase());

  Future<UddfImportResult> parseLikeTheWizard(String xml) async {
    final payload = await UddfImportParser().parse(
      Uint8List.fromList(utf8.encode(xml)),
    );
    List<Map<String, dynamic>> listOf(String key) => [
      for (final item in (payload.metadata[key] as List?) ?? const [])
        if (item is Map<String, dynamic>) item,
    ];
    return UddfImportResult(
      sites: payload.entitiesOf(ImportEntityType.sites),
      customSiteTypes: listOf(ImportPayload.customSiteTypesKey),
      siteTypeDiveTypes: listOf(ImportPayload.siteTypeDiveTypesKey),
    );
  }

  test('both survive a backup and restore', () async {
    final diverId = await createTestDiver();
    final mine = await SiteTypeRepository().createSiteType(
      SiteTypeEntity.create(id: 'mine', name: 'Mine', diverId: diverId),
    );
    final own = await SiteRepository().createSite(
      DiveSite(
        id: '',
        name: 'Dos Ojos',
        diverId: diverId,
        diveTypeIds: const ['cave', 'night'],
      ),
    );
    final none = await SiteRepository().createSite(
      DiveSite(id: '', name: 'Pool', diverId: diverId, diveTypeIds: const []),
    );
    final follows = await SiteRepository().createSite(
      DiveSite(id: '', name: 'Reef', diverId: diverId),
    );
    // A custom dive type id the file carries no definition for.
    final stray = await SiteRepository().createSite(
      DiveSite(
        id: '',
        name: 'Quarry',
        diverId: diverId,
        diveTypeIds: const ['never_defined_x1', 'training'],
      ),
    );
    final now = DateTime(2026);
    SiteTypeDiveTypeLink link(String site, String dive, bool linked) =>
        SiteTypeDiveTypeLink(
          id: '$site-$dive',
          diverId: diverId,
          siteTypeId: site,
          diveTypeId: dive,
          linked: linked,
          createdAt: now,
          updatedAt: now,
        );

    final xml = await UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      sites: [own, none, follows, stray],
      customSiteTypes: [mine],
      siteTypeDiveTypeLinks: [
        link('quarry', 'training', true),
        link('wreck', 'wreck', false),
        link(mine.id, 'cave', true),
      ],
    );

    await tearDownTestDatabase();
    await setUpTestDatabase();
    final restoredDiver = await createTestDiver();
    final data = await parseLikeTheWizard(xml);
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: restoredDiver,
    );

    final byName = {
      for (final s in await SiteRepository().getAllSites()) s.name: s,
    };
    expect(byName['Dos Ojos']!.diveTypeIds, ['cave', 'night']);
    expect(byName['Pool']!.diveTypeIds, isEmpty);
    expect(byName['Pool']!.diveTypeIds, isNotNull);
    expect(byName['Reef']!.diveTypeIds, isNull);
    expect(byName['Quarry']!.diveTypeIds, ['training']);

    final restoredMine = (await SiteTypeRepository().getAllSiteTypes(
      diverId: restoredDiver,
    )).firstWhere((t) => t.name == 'Mine');
    final links = await SiteTypeDiveTypeRepository().getLinks(restoredDiver);
    expect(
      {for (final l in links) (l.siteTypeId, l.diveTypeId, l.linked)},
      {
        ('quarry', 'training', true),
        ('wreck', 'wreck', false),
        (restoredMine.id, 'cave', true),
      },
    );
  });

  test('a backup holding only a mapping edit still carries it', () async {
    // A diver who only switched off a built-in name match has nothing else
    // in <applicationdata>; the edit alone must still be written.
    final diverId = await createTestDiver();
    final now = DateTime(2026);
    final xml = await UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      sites: const [],
      siteTypeDiveTypeLinks: [
        SiteTypeDiveTypeLink(
          id: 'm1',
          diverId: diverId,
          siteTypeId: 'wreck',
          diveTypeId: 'wreck',
          linked: false,
          createdAt: now,
          updatedAt: now,
        ),
      ],
    );
    final data = await parseLikeTheWizard(xml);
    expect(data.siteTypeDiveTypes, [
      {'siteTypeId': 'wreck', 'diveTypeId': 'wreck', 'linked': false},
    ]);
  });
}
