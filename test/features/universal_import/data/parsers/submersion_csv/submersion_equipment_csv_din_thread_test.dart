import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/csv/csv_equipment_writer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/submersion_csv/submersion_equipment_csv_parser.dart';

/// A DIN thread without a DIN connection (issue #5808) comes back as the
/// diver's own field instead of a curated one the save would drop: an
/// import loses nothing, as with a choice the row's type does not list.
void main() {
  const firstStage = EquipmentItem(
    id: 'dst',
    name: 'DST',
    type: EquipmentType.firstStage,
    attributes: [
      EquipmentAttribute(
        id: 'dst-marker',
        equipmentId: 'dst',
        key: 'marker',
        isCustom: true,
        valueText: 'x',
      ),
    ],
  );

  Future<Map<String, dynamic>> importWith(String pairs) async {
    final csv = CsvEquipmentWriter(
      CsvExportUnits.metric,
    ).write([firstStage]).replaceAll('marker=x', pairs);
    final items = (await const SubmersionEquipmentCsvParser().parse(
      Uint8List.fromList(utf8.encode(csv)),
    )).entitiesOf(ImportEntityType.equipment);
    return (items.single['attributes'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((a) => a['key'] == 'din_thread');
  }

  test('a thread beside a DIN connection stays curated', () async {
    final thread = await importWith('connection=din; din_thread=m26x2');
    expect(thread['isCustom'], isFalse);
    expect(thread['valueText'], 'm26x2');
  });

  test('a thread beside a yoke connection becomes a custom field', () async {
    final thread = await importWith('connection=yoke; din_thread=m26x2');
    expect(thread['isCustom'], isTrue);
    expect(thread['valueText'], 'm26x2');
  });

  test('a thread beside a connection the type does not list is kept', () async {
    final thread = await importWith('connection=DIN; din_thread=g58_300');
    expect(thread['isCustom'], isTrue);
    expect(thread['valueText'], 'g58_300');
  });
}
