// Restoring the computer each profile event was logged by, through the same
// parse the import wizard runs. A backup wrote each event's time, type and
// value but not its computer, so every restored event read as the primary
// source's and a multi-computer dive showed one computer's alarms as the
// other's.
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart'
    as domain;

import '../../../../helpers/test_database.dart';
import '../../../../helpers/uddf_restore.dart';

void main() {
  late AppDatabase db;
  final stamp = DateTime.utc(2026, 3, 1, 12);

  setUp(() async {
    db = await setUpTestDatabase();
  });

  tearDown(() async => tearDownTestDatabase());

  final dive = Dive(
    id: 'dive-a',
    diveNumber: 1,
    dateTime: DateTime.utc(2026, 3, 1, 9),
    profile: const [
      DiveProfilePoint(timestamp: 0, depth: 0),
      DiveProfilePoint(timestamp: 30, depth: 12),
      DiveProfilePoint(timestamp: 60, depth: 12),
    ],
  );

  DiveSourceExport source(
    String id,
    int ordinal, {
    bool primary = false,
    required String computerId,
    required String computerSerial,
  }) => DiveSourceExport(
    id: id,
    diveId: 'dive-a',
    ordinal: ordinal,
    isPrimary: primary,
    importedAt: stamp,
    createdAt: stamp,
    sourceFileName: '$id.uddf',
    computerId: computerId,
    computerModel: 'Perdix',
    computerSerial: computerSerial,
  );

  final sources = [
    source(
      'src-a',
      0,
      primary: true,
      computerId: 'comp-a',
      computerSerial: 'SN-A',
    ),
    source('src-b', 1, computerId: 'comp-b', computerSerial: 'SN-B'),
  ];

  ProfileEvent event(int timestamp, String? computerId) =>
      ProfileEvent.ppO2High(
        id: 'event-$timestamp',
        diveId: 'dive-a',
        timestamp: timestamp,
        value: 1.7,
        createdAt: stamp,
      ).copyWith(computerId: computerId);

  Future<void> restore(String xml) async {
    const diverId = 'diver-restore-event-computers';
    await DiverRepository().createDiver(
      domain.Diver(
        id: diverId,
        name: 'Test Diver',
        isDefault: true,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    );
    await restoreUddfDives(xml, diverId: diverId);
  }

  /// The restored events as (time, serial of its computer), by time:
  /// restored computer ids are random, so they compare nothing.
  Future<List<(int, String?)>> eventsByComputer() async {
    final serials = {
      for (final row in await db.select(db.diveComputers).get())
        row.id: row.serialNumber,
    };
    final rows = await db.select(db.diveProfileEvents).get();
    return [
      for (final r in rows)
        (r.timestamp, r.computerId == null ? null : serials[r.computerId]),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
  }

  test('restores each event under the computer that logged it', () async {
    final xml = await UddfFullExportService().generateAllDataXmlForTest(
      dives: [dive],
      dataSources: sources,
      diveProfileEvents: {
        'dive-a': [
          event(10, 'comp-a'),
          event(20, 'comp-b'),
          // No computer named: it stays the dive's.
          event(30, null),
        ],
      },
    );

    await restore(xml);

    expect(await eventsByComputer(), [(10, 'SN-A'), (20, 'SN-B'), (30, null)]);
  });

  test('an older backup with no event computer restores it as none', () async {
    final xml = await UddfFullExportService().generateAllDataXmlForTest(
      dives: [dive],
      dataSources: sources,
      diveProfileEvents: {
        'dive-a': [event(10, 'comp-a')],
      },
    );
    // A backup written before events named their computer.
    final older = xml.replaceAllMapped(
      RegExp(
        r'(<event>(?:(?!</event>).)*?)<computer>\d+</computer>',
        dotAll: true,
      ),
      (m) => m[1]!,
    );

    await restore(older);

    final rows = await db.select(db.diveProfileEvents).get();
    expect(rows.single.eventType, ProfileEventType.ppO2High.name);
    expect(rows.single.computerId, isNull);
  });
}
