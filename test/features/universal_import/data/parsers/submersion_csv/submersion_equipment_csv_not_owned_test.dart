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
  test('it comes back out of use, with its From', () async {
    final csv = CsvEquipmentWriter(CsvExportUnits.metric).write([
      EquipmentItem(
        id: 'bcd',
        name: 'Rented BCD',
        type: EquipmentType.bcd,
        status: EquipmentStatus.notOwned,
        isActive: false,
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

    // The file has no status column, for any status: only Active yes or no.
    expect(item['isActive'], isFalse);
    final from = (item['attributes'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((a) => a['key'] == EquipmentAttrKeys.borrowedFrom);
    expect(from['valueText'], 'Reef Divers');
    expect(from['isCustom'], isFalse);
  });
}
