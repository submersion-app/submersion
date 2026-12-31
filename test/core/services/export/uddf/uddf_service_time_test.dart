import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/models/export_service_record.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:xml/xml.dart';

/// A service record's time of day survives a full UDDF backup (issue
/// #5851), so a restored clock still counts from it.
void main() {
  const computer = EquipmentItem(
    id: 'perdix',
    name: 'Perdix 2',
    type: EquipmentType.computer,
  );
  final dive = Dive(
    id: 'dive-1',
    diveNumber: 1,
    dateTime: DateTime(2026, 6, 2, 10),
    bottomTime: const Duration(minutes: 45),
    maxDepth: 18.0,
    tanks: const [],
    profile: const [],
    gear: const [],
    notes: '',
    photoIds: const [],
    sightings: const [],
    weights: const [],
    tags: const [],
  );

  Future<String> backup(List<ServiceRecord> records) =>
      UddfFullExportService().generateAllDataXmlForTest(
        dives: [dive],
        equipment: [computer],
        serviceRecords: records,
      );

  test('a service time writes its minutes and reads them back', () async {
    final xml = await backup([
      ServiceRecord(
        id: 's1',
        equipmentId: 'perdix',
        serviceCategory: ServiceCategory.cleaning,
        serviceDate: DateTime(2026, 10, 1),
        serviceTimeMinutes: 750,
      ),
    ]);

    final record = XmlDocument.parse(xml).findAllElements('record').single;
    expect(record.findElements('servicetimeminutes').single.innerText, '750');

    final result = await UddfFullImportService().importAllDataFromUddf(xml);
    expect(result.serviceRecords.single['serviceTimeMinutes'], 750);
  });

  test('a record with no time writes none', () async {
    final xml = await backup([
      ServiceRecord(
        id: 's1',
        equipmentId: 'perdix',
        serviceCategory: ServiceCategory.annual,
        serviceDate: DateTime(2026, 5, 1),
      ),
    ]);
    expect(xml, isNot(contains('servicetimeminutes')));
    final result = await UddfFullImportService().importAllDataFromUddf(xml);
    expect(result.serviceRecords.single['serviceTimeMinutes'], isNull);
  });

  test('a time out of range reads as none', () async {
    final xml = (await backup([
      ServiceRecord(
        id: 's1',
        equipmentId: 'perdix',
        serviceCategory: ServiceCategory.annual,
        serviceDate: DateTime(2026, 5, 1),
        serviceTimeMinutes: 750,
      ),
    ])).replaceFirst('>750<', '>1440<');
    final result = await UddfFullImportService().importAllDataFromUddf(xml);
    expect(result.serviceRecords.single['serviceTimeMinutes'], isNull);
  });
}
