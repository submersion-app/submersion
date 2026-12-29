import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/subsurface_xml_parser.dart';

import '../../../../core/services/export/uddf/uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;
import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/test_database.dart';

/// A computer a resync adds (issue #2672) puts each pressure reading on the
/// cylinder the resync paired with the file cylinder it names, as the
/// import puts it on that file cylinder, not on whichever stored cylinder
/// now sits at that position.
void main() {
  late AppDatabase db;

  setUp(() async {
    serveFakeHost('api.open-meteo.com');
    serveFakeHost('nominatim.openstreetmap.org');
    db = await setUpTestDatabase();
  });

  tearDown(() async => tearDownTestDatabase());

  /// A dive with a placeholder air cylinder, EAN32 back gas and an O2
  /// bottle, carried by a Perdix and a Teric. The Teric reads only the
  /// back gas (file cylinder 1).
  Future<Map<String, dynamic>> parse() async {
    const xml = '''
<divelog program='subsurface' version='3'>
<dives>
<dive number='1' date='2025-03-10' time='09:00:00' duration='40:00 min'>
  <cylinder size='11.1 l' workpressure='207.0 bar' description='AL80' />
  <cylinder size='11.1 l' workpressure='207.0 bar' description='AL80' o2='32.0%' start='210.0 bar' end='70.0 bar' />
  <cylinder size='5.7 l' workpressure='207.0 bar' description='AL40' o2='100.0%' start='190.0 bar' end='150.0 bar' />
  <divecomputer model='Shearwater Perdix'>
  <depth max='30.0 m' mean='18.0 m' />
  <extradata key='Serial' value='SN-A' />
  <sample time='0:00 min' depth='0.0 m' />
  <sample time='10:00 min' depth='30.0 m' />
  <sample time='40:00 min' depth='0.0 m' />
  </divecomputer>
  <divecomputer model='Shearwater Teric'>
  <depth max='30.0 m' mean='18.0 m' />
  <extradata key='Serial' value='SN-B' />
  <sample time='0:00 min' depth='0.0 m' pressure1='210.0 bar' />
  <sample time='10:00 min' depth='30.0 m' />
  <sample time='40:00 min' depth='0.0 m' pressure1='70.0 bar' />
  </divecomputer>
</dive>
</dives>
</divelog>
''';
    final payload = await SubsurfaceXmlParser().parse(
      Uint8List.fromList(utf8.encode(xml)),
    );
    return payload.entitiesOf(ImportEntityType.dives).single;
  }

  /// Imports [dive] as the importer did before it kept further computers.
  Future<String> importTheOldWay(Map<String, dynamic> dive) async {
    final old = Map<String, dynamic>.of(dive)..remove('additionalComputers');
    final data = UddfImportResult(dives: [old]);
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: await createTestDiver(),
    );
    return (await DiveRepository().getAllDives()).single.id;
  }

  test('the added computer reads onto the paired cylinder after the diver '
      'deleted the one before it', () async {
    final dive = await parse();
    final diveId = await importTheOldWay(dive);
    final tanks =
        await (db.select(db.diveTanks)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get();
    expect(tanks, hasLength(3));
    final backGas = tanks[1];
    // The diver deletes the placeholder, and the editor records the removal
    // and renumbers the rest.
    await recordRemovedCylinders(
      db,
      SyncRepository(database: db),
      diveId: diveId,
      rows: [tanks[0]],
      now: 1,
    );
    await (db.delete(
      db.diveTanks,
    )..where((t) => t.id.equals(tanks[0].id))).go();
    await (db.update(db.diveTanks)..where((t) => t.id.equals(tanks[1].id)))
        .write(const DiveTanksCompanion(tankOrder: Value(0)));
    await (db.update(db.diveTanks)..where((t) => t.id.equals(tanks[2].id)))
        .write(const DiveTanksCompanion(tankOrder: Value(1)));

    final result = await DiveReimportService(
      db: db,
    ).applyReimport(diveId: diveId, diveData: dive, now: DateTime.utc(2026));
    expect(result.computersAdded, 1);

    final teric = await (db.select(
      db.diveComputers,
    )..where((t) => t.serialNumber.equals('SN-B'))).getSingle();
    final series = await (db.select(
      db.tankPressureSeries,
    )..where((t) => t.computerId.equals(teric.id))).get();
    expect(series.map((s) => s.tankId), [backGas.id]);
  });
}
