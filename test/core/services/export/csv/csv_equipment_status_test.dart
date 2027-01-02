import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/csv/csv_export_service.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/parsers/submersion_csv/submersion_equipment_csv_parser.dart';

/// The equipment CSV carries each item's status, both ways.
void main() {
  String csvOf(List<EquipmentItem> items) =>
      CsvExportService().generateEquipmentCsvContent(items);

  Future<ImportPayload> parse(String csv) =>
      const SubmersionEquipmentCsvParser().parse(
        Uint8List.fromList(utf8.encode(csv)),
      );

  EquipmentItem item(EquipmentStatus status, {bool? isActive}) => EquipmentItem(
    id: status.name,
    name: status.name,
    type: EquipmentType.bcd,
    status: status,
    isActive: isActive ?? status == EquipmentStatus.active,
  );

  test('the status follows the purchase, in English', () {
    final table = const CsvToListConverter(shouldParseNumbers: false).convert(
      csvOf([item(EquipmentStatus.rental), item(EquipmentStatus.loaned)]),
    );

    final at = table.first.indexOf('Status');
    expect(table.first[at - 1], 'Purchase Currency');
    // Only the later sale columns follow it (issue #6254).
    expect(at, table.first.length - 3);
    expect(
      [for (final row in table.skip(1)) row[at]],
      ['Not Owned', 'Loaned Out'],
    );
  });

  test('every status survives an export and import', () async {
    final payload = await parse(
      csvOf([for (final s in EquipmentStatus.values) item(s)]),
    );

    expect(payload.warnings, isEmpty);
    expect(
      {
        for (final e in payload.entitiesOf(ImportEntityType.equipment))
          e['name']: e['status'],
      },
      {for (final s in EquipmentStatus.values) s.name: s.name},
    );
  });

  test('an older item out of use keeps its status and Active apart', () async {
    final payload = await parse(
      csvOf([item(EquipmentStatus.active, isActive: false)]),
    );
    final read = payload.entitiesOf(ImportEntityType.equipment).single;

    expect((read['status'], read['isActive']), ('active', false));
  });

  test('a file without the column says nothing of the status', () async {
    final payload = await parse('Name,Type,Active\nOld reg,Regulator,No\n');
    final read = payload.entitiesOf(ImportEntityType.equipment).single;

    expect(read.containsKey('status'), isFalse);
    expect(read['isActive'], isFalse);
    expect(payload.warnings, isEmpty);
  });

  test('a blank status is not reported, an unknown one is', () async {
    final payload = await parse(
      'Name,Type,Status\nReg,Regulator,\nBCD,BCD,Borrowed forever\n',
    );

    for (final read in payload.entitiesOf(ImportEntityType.equipment)) {
      expect(read.containsKey('status'), isFalse);
    }
    final warning = payload.warnings.single;
    expect(warning.message, contains('Borrowed forever'));
    expect((warning.field, warning.itemIndex), ('Status', 1));
  });
}
