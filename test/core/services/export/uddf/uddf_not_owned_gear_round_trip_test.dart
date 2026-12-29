import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';

import 'package:submersion/core/services/export/uddf/uddf_export_builders.dart';
import 'package:xml/xml.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// Gear the diver does not own through a UDDF backup and restore (issue
/// #3326): it must not come back as part of the diver's kit.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final notOwned = EquipmentItem(
    id: 'bcd',
    name: 'Rented BCD',
    type: EquipmentType.bcd,
    status: EquipmentStatus.rental,
    isActive: false,
    attributes: [
      EquipmentAttribute.curated(
        equipmentId: 'bcd',
        key: EquipmentAttrKeys.borrowedFrom,
        valueText: 'Reef Divers',
      ),
    ],
  );

  test('a file made to share leaves out who it came from', () {
    // It can name a person.
    XmlElement item({required bool backup}) {
      final builder = XmlBuilder();
      UddfExportBuilders.buildApplicationData(
        builder,
        equipment: [notOwned],
        backup: backup,
      );
      return builder.buildDocument().findAllElements('item').single;
    }

    expect(
      item(backup: true).findElements('borrowedfrom').single.innerText,
      'Reef Divers',
    );
    final shared = item(backup: false);
    expect(shared.findElements('status').single.innerText, 'rental');
    expect(shared.findElements('borrowedfrom'), isEmpty);
  });

  for (final kept in [false, true]) {
    test(
      'a rental keeps its status, From and dive, and its switch $kept',
      () async {
        final rental = notOwned.copyWith(isActive: kept);
        await createTestDiver();
        await EquipmentRepository().createEquipment(rental);
        await DiveRepository().createDive(
          domain.Dive(
            id: 'd1',
            dateTime: DateTime(2026, 12, 3),
            gear: [GearLink(item: rental)],
          ),
        );
        final xml = await UddfFullExportService().generateAllDataXmlForTest(
          dives: await DiveRepository().getAllDives(),
          equipment: await EquipmentRepository().getAllEquipment(),
        );

        // A clean database, as a restore onto a new device would be.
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

        final restored = (await EquipmentRepository().getAllEquipment()).single;
        expect(restored.status, EquipmentStatus.rental);
        expect(restored.isActive, kept);
        expect(restored.borrowedFrom, 'Reef Divers');
        final dive = (await DiveRepository().getAllDives()).single;
        expect(dive.gear.single.item.id, restored.id);
        expect(dive.gear.single.item.isRental, isTrue);
      },
    );
  }
}
