import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/csv/csv_equipment_writer.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/submersion_csv/submersion_equipment_csv_parser.dart';

/// Gear the diver does not own through the equipment CSV (issue #3326).
void main() {
  for (final kept in [false, true]) {
    test(
      'it comes back as Not owned, with its From and switch $kept',
      () async {
        final csv = CsvEquipmentWriter(CsvExportUnits.metric).write([
          EquipmentItem(
            id: 'bcd',
            name: 'Rented BCD',
            type: EquipmentType.bcd,
            status: EquipmentStatus.rental,
            isActive: kept,
            attributes: [
              EquipmentAttribute.curated(
                equipmentId: 'bcd',
                key: EquipmentAttrKeys.borrowedFrom,
                valueText: 'Reef Divers',
              ),
            ],
          ),
        ]);

        final item = (await const SubmersionEquipmentCsvParser().parse(
          Uint8List.fromList(utf8.encode(csv)),
        )).entitiesOf(ImportEntityType.equipment).single;

        expect(item['status'], EquipmentStatus.rental.name);
        expect(item['isActive'], kept);
        final from = (item['attributes'] as List)
            .cast<Map<String, dynamic>>()
            .singleWhere((a) => a['key'] == EquipmentAttrKeys.borrowedFrom);
        expect(from['valueText'], 'Reef Divers');
        expect(from['isCustom'], isFalse);
      },
    );
  }

  test('a blank Active keeps it with the diver\'s gear', () async {
    final item = (await const SubmersionEquipmentCsvParser().parse(
      Uint8List.fromList(
        utf8.encode('Name,Type,Active,Status\nReg,Regulator,,Not Owned\n'),
      ),
    )).entitiesOf(ImportEntityType.equipment).single;

    expect(item['status'], EquipmentStatus.rental.name);
    // Nothing said, which an import reads as on.
    expect(item['isActive'] ?? true, isTrue);
  });
}
