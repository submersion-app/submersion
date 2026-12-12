import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/subsurface_xml_parser.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../core/services/export/uddf/uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;
import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/test_database.dart';

/// The computers a resync adds after its commit (issue #2672) are filed
/// under the resync's own History entry, so reverting it takes them back
/// with the rest (issue #5518).
void main() {
  late AppDatabase db;
  final repository = ChangeLogRepository();

  setUp(() async {
    serveFakeHost('api.open-meteo.com');
    serveFakeHost('nominatim.openstreetmap.org');
    db = await setUpTestDatabase();
  });

  tearDown(() async => tearDownTestDatabase());

  String computer({required String model, required String serial}) =>
      '''
  <divecomputer model='$model'>
  <depth max='30.0 m' mean='18.0 m' />
  <extradata key='Serial' value='$serial' />
  <sample time='0:00 min' depth='0.0 m' pressure0='200.0 bar' />
  <sample time='10:00 min' depth='30.0 m' />
  <sample time='40:00 min' depth='0.0 m' pressure0='60.0 bar' />
  </divecomputer>''';

  /// A logbook dive carried by a Perdix and a Teric.
  Future<Map<String, dynamic>> parseTwoComputers() async {
    final xml =
        '''
<divelog program='subsurface' version='3'>
<dives>
<dive number='1' date='2025-03-10' time='09:00:00' duration='40:00 min'>
  <cylinder size='11.1 l' workpressure='207.0 bar' description='AL80' o2='32.0%' />
${computer(model: 'Shearwater Perdix', serial: 'SN-A')}
${computer(model: 'Shearwater Teric', serial: 'SN-B')}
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

  Future<List<String>> sourceIds(String diveId) async => [
    for (final row in await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).get())
      row.id,
  ];

  Future<List<String>> computerIds() async => [
    for (final row in await db.select(db.diveComputers).get()) row.id,
  ];

  test('a resync files the computer it adds under its own entry, and '
      'reverting it takes the computer away', () async {
    final dive = await parseTwoComputers();
    final diveId = await importTheOldWay(dive);
    final before = await sourceIds(diveId);
    expect(before, hasLength(1));
    final computersBefore = await computerIds();
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');

    final result = await DiveReimportService(
      db: db,
    ).applyReimport(diveId: diveId, diveData: dive, now: DateTime.utc(2026));
    expect(result.computersAdded, 1);
    expect(await sourceIds(diveId), hasLength(2));
    expect(await computerIds(), hasLength(computersBefore.length + 1));

    await repository.settleAll();
    final operations = await db
        .customSelect(
          'SELECT id FROM change_log_operations WHERE label = ?',
          variables: [Variable.withString(ChangeLogLabels.resync)],
        )
        .get();
    expect(operations, hasLength(1));

    final revert = ChangeLogRevertService(afterDiveWrites: (_) {});
    await revert.execute(
      await revert.planOperation(operations.single.read<String>('id')),
    );

    expect(await sourceIds(diveId), before);
    expect(await computerIds(), unorderedEquals(computersBefore));
  });
}
