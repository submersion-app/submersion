import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// A trip's own visibility scale (issue #5543) survives a UDDF backup and
/// restore.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Trip trip({
    VisibilityScalePreset? preset,
    double? excellent,
    double? good,
    double? moderate,
  }) => Trip(
    id: 't1',
    name: 'Puget Sound',
    startDate: DateTime(2026, 6, 1),
    endDate: DateTime(2026, 6, 8),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    visibilityScalePreset: preset,
    visibilityExcellentM: excellent,
    visibilityGoodM: good,
    visibilityModerateM: moderate,
  );

  Future<String> export(Trip t) =>
      UddfFullExportService().generateAllDataXmlForTest(dives: [], trips: [t]);

  Future<Trip> restore(String xml) async {
    await tearDownTestDatabase();
    await setUpTestDatabase();
    final diverId = await createTestDiver();
    final parsed = await ExportService().importAllDataFromUddf(xml);
    await UddfEntityImporter().import(
      data: parsed,
      selections: UddfImportSelections.selectAll(parsed),
      repositories: buildRepositories(),
      diverId: diverId,
    );
    return (await TripRepository().getAllTrips()).single;
  }

  test('a custom scale and its thresholds survive', () async {
    final xml = await export(
      trip(
        preset: VisibilityScalePreset.custom,
        excellent: 8,
        good: 4,
        moderate: 1.5,
      ),
    );
    expect(xml, contains('<visibilityscale>custom</visibilityscale>'));
    final restored = await restore(xml);
    expect(restored.visibilityScalePreset, VisibilityScalePreset.custom);
    expect(restored.visibilityExcellentM, 8);
    expect(restored.visibilityGoodM, 4);
    expect(restored.visibilityModerateM, 1.5);
  });

  test('a preset survives', () async {
    final restored = await restore(
      await export(trip(preset: VisibilityScalePreset.tropical)),
    );
    expect(restored.visibilityScalePreset, VisibilityScalePreset.tropical);
  });

  test('a trip without one writes nothing and restores without one', () async {
    final xml = await export(trip());
    expect(xml, isNot(contains('visibilityscale')));
    expect((await restore(xml)).visibilityScalePreset, isNull);
  });
}
