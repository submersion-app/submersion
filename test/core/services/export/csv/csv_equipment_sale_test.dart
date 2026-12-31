import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/csv/csv_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/submersion_csv/submersion_equipment_csv_parser.dart';

import '../../../../helpers/test_database.dart';
import '../uddf/uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// The equipment CSV carries what gear sold for (issue #6254), both ways,
/// and never a sale on gear that is not Sold.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  EquipmentItem item({
    EquipmentStatus status = EquipmentStatus.sold,
    double? price = 250.5,
    String? currency = 'EUR',
  }) => EquipmentItem(
    id: 'reg',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: status,
    isActive: status == EquipmentStatus.active,
    salePrice: price,
    saleCurrency: currency,
    attributes: [
      EquipmentAttribute.curated(
        equipmentId: 'reg',
        key: EquipmentAttrKeys.buyer,
        valueText: 'Anna Berg',
      ),
      EquipmentAttribute.curated(
        equipmentId: 'reg',
        key: EquipmentAttrKeys.ownershipEndDate,
        valueNum: DateTime(2026, 12, 20).millisecondsSinceEpoch.toDouble(),
      ),
    ],
  );

  String csvOf(EquipmentItem item) =>
      CsvExportService().generateEquipmentCsvContent([item]);

  Map<String, String> cells(EquipmentItem item) {
    final rows = const CsvToListConverter(
      shouldParseNumbers: false,
    ).convert(csvOf(item));
    return {
      for (final (i, header) in rows.first.indexed) '$header': '${rows[1][i]}',
    };
  }

  Future<Map<String, dynamic>> parsed(String csv) async =>
      (await const SubmersionEquipmentCsvParser().parse(
        Uint8List.fromList(utf8.encode(csv)),
      )).entitiesOf(ImportEntityType.equipment).single;

  Future<EquipmentItem> imported(String csv) async {
    final data = UddfImportResult(equipment: [await parsed(csv)]);
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: await createTestDiver(),
    );
    return (await EquipmentRepository().getAllEquipment()).single;
  }

  test('price and currency are the last two columns', () {
    final written = cells(item());
    expect(written.keys.toList().sublist(written.length - 3), [
      'Status',
      'Sale Price',
      'Sale Currency',
    ]);
    expect(written['Sale Price'], '250.5');
    expect(written['Sale Currency'], 'EUR');
  });

  test('no price writes empty cells', () {
    final written = cells(item(price: null, currency: null));
    expect(written['Sale Price'], '');
    expect(written['Sale Currency'], '');
  });

  test('a sale a sync left on gear in hand is not written', () {
    final written = cells(item(status: EquipmentStatus.active));
    expect(written['Sale Price'], '');
    expect(written['Sale Currency'], '');
    expect(written['Attributes'], isNot(contains('buyer')));
  });

  test('a whole sale survives an export and import', () async {
    final back = await imported(csvOf(item()));
    expect(back.isSold, isTrue);
    expect((back.salePrice, back.saleCurrency), (250.5, 'EUR'));
    expect(back.buyer, 'Anna Berg');
    expect(back.ownershipEndDate, DateTime(2026, 12, 20));
  });

  test('a sale on Active gear imports with no sale', () async {
    final back = await imported(
      'Name,Type,Active,Attributes,Status,Sale Price,Sale Currency\n'
      'Reg,Regulator,Yes,buyer=Anna,Active,250,EUR\n',
    );
    expect(back.name, 'Reg');
    expect(back.salePrice, isNull);
    expect(back.saleCurrency, isNull);
    expect(back.buyer, isNull);
  });

  test(
    "an older file keeps a diver's own buyer field on unsold gear",
    () async {
      // Before the built-in buyer, a custom field of that name was written
      // with no `custom:` mark.
      for (final (columns, cells) in [
        ('Active,Status', 'Yes,Active'),
        ('Active', 'Yes'),
      ]) {
        final row = await parsed(
          'Name,Type,Attributes,$columns\n'
          'Reg,Regulator,"buyer=Tom, pending",$cells\n',
        );
        final field = (row['attributes'] as List).single as Map;
        expect(field['key'], 'buyer', reason: columns);
        expect(field['isCustom'], isTrue, reason: columns);
        expect(field['valueText'], 'Tom, pending', reason: columns);
      }

      final back = await imported(
        'Name,Type,Active,Attributes,Status\n'
        'Reg,Regulator,Yes,"buyer=Tom, pending",Active\n',
      );
      expect(back.buyer, isNull);
      final own = back.attributes.singleWhere((a) => a.isCustom);
      expect((own.key, own.valueText), ('buyer', 'Tom, pending'));
    },
  );

  test('a file without the columns imports as before', () async {
    final row = await parsed('Name,Type\nOld reg,Regulator\n');
    expect(row.containsKey('salePrice'), isFalse);
    expect(row.containsKey('saleCurrency'), isFalse);
  });

  test('an unreadable price is left out rather than failing', () async {
    final row = await parsed('Name,Type,Sale Price\nOld reg,Regulator,lots\n');
    expect(row.containsKey('salePrice'), isFalse);
  });
}
