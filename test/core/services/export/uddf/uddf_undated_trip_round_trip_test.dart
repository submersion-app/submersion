import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A trip not dated yet survives a Submersion UDDF backup and restore
/// undated (issue #5287). Without the mark, a trip with no dates is a
/// foreign one and is dated on import, as before.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final made = DateTime(2026, 12, 1);
  final dream = Trip(
    id: 'dream',
    name: 'Raja Ampat',
    resortName: 'Misool',
    createdAt: made,
    updatedAt: made,
  );

  Future<String> export() => UddfFullExportService().generateAllDataXmlForTest(
    dives: const [],
    trips: [dream],
  );

  Future<List<Trip>> restore(String xml) async {
    final diverId = await createTestDiver();
    final parsed = await ExportService().importAllDataFromUddf(xml);
    await UddfEntityImporter().import(
      data: parsed,
      selections: UddfImportSelections.selectAll(parsed),
      repositories: buildRepositories(),
      diverId: diverId,
    );
    return TripRepository().getAllTrips();
  }

  test('the export marks the trip and writes no trip dates', () async {
    final xml = await export();
    expect(xml, contains('<datesnotset>true</datesnotset>'));
    expect(xml, isNot(contains('<dateoftrip>')));
  });

  test('a restored undated trip stays undated', () async {
    final trips = await restore(await export());
    final trip = trips.singleWhere((t) => t.name == 'Raja Ampat');
    expect(trip.hasDates, isFalse);
    expect(trip.resortName, 'Misool');
  });

  test('a marked trip that carries only one date imports undated', () async {
    // A hand-edited file: the mark, and a start with no end.
    final xml = (await export()).replaceFirst(
      '<name>Raja Ampat</name>',
      '<name>Raja Ampat</name><dateoftrip><startdate>'
          '<datetime>2027-03-03T00:00:00.000</datetime>'
          '</startdate></dateoftrip>',
    );
    final trips = await restore(xml);
    expect(trips.singleWhere((t) => t.name == 'Raja Ampat').hasDates, isFalse);
  });

  test('without the mark a trip with no dates is dated on import', () async {
    final xml = (await export()).replaceAll(
      '<datesnotset>true</datesnotset>',
      '',
    );
    final trips = await restore(xml);
    expect(trips.singleWhere((t) => t.name == 'Raja Ampat').hasDates, isTrue);
  });
}
