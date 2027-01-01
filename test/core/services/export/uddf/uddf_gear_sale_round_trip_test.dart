import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_builders.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:xml/xml.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// What gear sold for through a UDDF backup and restore (issue #6254), and
/// left out of a file made to share.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  EquipmentAttribute attr(String key, {String? text, DateTime? date}) =>
      EquipmentAttribute.curated(
        equipmentId: 'reg',
        key: key,
        valueText: text,
        valueNum: date?.millisecondsSinceEpoch.toDouble(),
      );

  EquipmentItem item(EquipmentStatus status) => EquipmentItem(
    id: 'reg',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: status,
    isActive: status == EquipmentStatus.active,
    salePrice: 250.5,
    saleCurrency: 'EUR',
    attributes: [
      attr(EquipmentAttrKeys.retailer, text: 'Dive Shop Ltd'),
      attr(EquipmentAttrKeys.buyer, text: 'Anna Berg'),
      attr(EquipmentAttrKeys.ownershipEndDate, date: DateTime(2026, 12, 20)),
    ],
  );

  XmlElement written(
    EquipmentItem item, {
    bool backup = true,
    bool omit = false,
  }) {
    final builder = XmlBuilder();
    UddfExportBuilders.buildApplicationData(
      builder,
      equipment: [item],
      backup: backup,
      omitPurchaseDetails: omit,
    );
    return builder.buildDocument().findAllElements('item').single;
  }

  const sale = [
    'saleprice',
    'salecurrency',
    'ownershipenddate',
    'soldto',
    'seller',
  ];

  Future<EquipmentItem> restored(String xml) async {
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
    return (await EquipmentRepository().getAllEquipment()).single;
  }

  Future<String> backupOf(EquipmentItem item) async {
    await createTestDiver();
    await EquipmentRepository().createEquipment(item);
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: const [],
      equipment: await EquipmentRepository().getAllEquipment(),
    );
  }

  test('a file made to share holds none of it', () {
    final shared = written(
      item(EquipmentStatus.sold),
      backup: false,
      omit: true,
    );
    for (final name in sale) {
      expect(shared.findElements(name), isEmpty, reason: name);
    }
  });

  test('gear still in use writes its seller but no sale', () {
    final inUse = written(item(EquipmentStatus.active));
    expect(inUse.findElements('seller'), hasLength(1));
    for (final name in sale.where((n) => n != 'seller')) {
      expect(inUse.findElements(name), isEmpty, reason: name);
    }
  });

  test('a backup restores the whole sale and the seller', () async {
    final back = await restored(await backupOf(item(EquipmentStatus.sold)));
    expect(back.isSold, isTrue);
    expect((back.salePrice, back.saleCurrency), (250.5, 'EUR'));
    expect(back.buyer, 'Anna Berg');
    expect(back.retailer, 'Dive Shop Ltd');
    expect(back.ownershipEndDate, DateTime(2026, 12, 20));
  });

  test('retired gear keeps its date and gains no sale', () async {
    final back = await restored(await backupOf(item(EquipmentStatus.retired)));
    expect(back.ownershipEndDate, DateTime(2026, 12, 20));
    expect(back.salePrice, isNull);
    expect(back.buyer, isNull);
  });

  test('a backup from before imports as it did', () async {
    final xml = (await backupOf(
      item(EquipmentStatus.sold),
    )).replaceAll(RegExp('<(${sale.join('|')})>[^<]*</\\1>'), '');
    expect(xml, isNot(contains('saleprice')));
    final back = await restored(xml);
    expect(back.isSold, isTrue);
    expect(back.salePrice, isNull);
    expect(back.ownershipEndDate, isNull);
    expect(back.retailer, isNull);
  });
}
