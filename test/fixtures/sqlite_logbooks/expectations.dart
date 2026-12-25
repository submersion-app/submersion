import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/models/undecoded_dive_log.dart';
import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';

import 'shearwater_logbook.dart';

/// What each small logbook of this folder parses to. Run by a native test
/// and by a browser test (issue #4165), so a difference between the two
/// SQLite engines, or in how JavaScript holds a number, fails one of them.

final Uint8List shearwaterRawLog = Uint8List.fromList(
  List.generate(3000, (i) => (i * 7) % 251),
);

/// Two Teric dives with a raw log, the second with the zeroed gzip trailer
/// some real files have, one with none, and one whose log is cut short.
final List<ShearwaterTestDive> shearwaterDives = [
  ShearwaterTestDive(
    diveId: 'sw-1',
    diveDate: '2025-01-01 10:00:00',
    depth: 30.5,
    diveNumber: '7',
    site: 'Blue Hole',
    fileName: 'Teric[AABB1234]#7 2025-01-01 10-00-00.swlogzp',
    dataBytes1: createCompressedLogData(shearwaterRawLog),
  ),
  ShearwaterTestDive(
    diveId: 'sw-2',
    diveDate: '2025-01-02 11:00:00',
    depth: 18,
    fileName: 'Teric[AABB1234]#8 2025-01-02 11-00-00.swlogzp',
    dataBytes1: createCompressedLogDataWithZeroedCrc(shearwaterRawLog),
  ),
  const ShearwaterTestDive(
    diveId: 'sw-3',
    diveDate: '2025-01-03 12:00:00',
    depth: 12,
  ),
  ShearwaterTestDive(
    diveId: 'sw-4',
    diveDate: '2025-01-04 13:00:00',
    depth: 9,
    fileName: 'Teric[AABB1234]#9 2025-01-04 13-00-00.swlogzp',
    dataBytes1: _cutShort(createCompressedLogData(shearwaterRawLog)),
  ),
];

Uint8List _cutShort(Uint8List blob) =>
    Uint8List.sublistView(blob, 0, blob.length * 2 ~/ 3);

List<Map<String, dynamic>> _dives(ImportPayload payload) =>
    payload.entitiesOf(ImportEntityType.dives);

Map<ImportEntityType, int> _counts(ImportPayload payload) => {
  for (final e in payload.entities.entries) e.key: e.value.length,
};

/// Neither platform has the decoder in a test, so both keep the raw logs.
void expectShearwaterLogbook(ImportPayload payload) {
  expect(_counts(payload), {
    ImportEntityType.dives: 4,
    ImportEntityType.sites: 1,
  });
  final dives = _dives(payload);
  expect(dives.map((d) => d['importId']), ['sw-1', 'sw-2', 'sw-3', 'sw-4']);
  expect(dives.map((d) => d['maxDepth']), [30.5, 18, 12, 9]);
  expect(dives.first['diveNumber'], 7);
  expect(dives.first['siteName'], 'Blue Hole');
  expect(dives.first['diveComputerSerial'], 'AABB1234');

  final logs = [
    for (final d in dives) UndecodedDiveLog.from(d[UndecodedDiveLog.mapKey]),
  ];
  expect(logs[0]?.bytes, shearwaterRawLog);
  expect(logs[1]?.bytes, shearwaterRawLog);
  expect(logs[2], isNull);
  expect(logs[3], isNull, reason: 'it would decode to part of the dive');
  expect(
    logs[0]?.computer,
    const DiveComputerModel(vendor: 'Shearwater', product: 'Teric', model: 8),
  );

  expect(
    {for (final w in payload.warnings) w.code: w.count},
    {
      ImportWarningCode.profileUnreadable: 1,
      ImportWarningCode.profileUndecodableOnPlatform: 2,
    },
  );
}

/// Dive times are not checked: the fixture's dives name no time zone, so
/// they are read in the zone of the machine running the test.
void expectMacDiveLogbook(ImportPayload payload) {
  expect(_counts(payload), {
    ImportEntityType.dives: 3,
    ImportEntityType.media: 3,
    ImportEntityType.sites: 2,
    ImportEntityType.buddies: 2,
    ImportEntityType.tags: 2,
    ImportEntityType.equipment: 2,
    ImportEntityType.diveTypes: 2,
    ImportEntityType.diveCenters: 1,
    ImportEntityType.certifications: 1,
    ImportEntityType.serviceRecords: 1,
  });
  final dive = _dives(payload).first;
  expect(dive['sourceUuid'], 'dive-uuid-1');
  expect(dive['diveNumber'], 42);
  expect(dive['maxDepth'], 25.4);
  expect(dive['runtime'], const Duration(minutes: 40));
  expect(dive['buddyRefs'], ['Alice', 'Bob']);
  expect(dive['tagRefs'], ['Reef', 'Photography']);
  final tank = (dive['tanks'] as List).single as Map<String, dynamic>;
  expect(tank['volume'], 77.4);
  expect(tank['endPressure'], 1000);
  expect(tank['gasMix'], const GasMix(o2: 32));
}

void expectDivingLogLogbook(ImportPayload payload) {
  expect(_counts(payload), {
    ImportEntityType.dives: 1,
    ImportEntityType.sites: 1,
    ImportEntityType.buddies: 3,
    ImportEntityType.tags: 1,
  });
  final dive = _dives(payload).single;
  expect(dive['dateTime'], DateTime.utc(2024, 6, 1, 9, 30));
  expect(dive['maxDepth'], 18.5);
  expect(dive['duration'], const Duration(minutes: 47));
  final sample = (dive['profile'] as List).single as Map<String, dynamic>;
  expect(sample['depth'], 4.5);
  expect(sample['temperature'], 25.5);
}

void expectDiveMateLogbook(ImportPayload payload) {
  expect(_counts(payload), {
    ImportEntityType.dives: 3,
    ImportEntityType.sites: 1,
    ImportEntityType.buddies: 2,
    ImportEntityType.equipment: 7,
    ImportEntityType.equipmentSets: 1,
    ImportEntityType.diveTypes: 1,
  });
  final dives = _dives(payload);
  expect(dives.map((d) => d['sourceUuid']), ['dive-11', 'dive-13', 'dive-14']);
  final dive = dives.first;
  expect(dive['dateTime'], DateTime.utc(2026, 7, 26, 14, 29));
  expect(dive['maxDepth'], 31.2);
  // Read as text by one engine and as bytes by another would garble this.
  expect((dive['site'] as Map)['uddfId'], contains('österreich'));
  final last = (dive['profile'] as List).last as Map<String, dynamic>;
  expect(last['timestamp'], 30);
  expect(last['depth'], 12.3);
  expect((last['allTankPressures'] as List).first, {
    'pressure': 190.0,
    'tankIndex': 0,
  });
}
