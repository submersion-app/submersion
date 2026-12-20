import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';

import '../../../helpers/test_database.dart';

/// A dive center's stamp (v463, issue #6013) travels on the center's own
/// sync record, as plain text.
void main() {
  const stamp =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
      '<path d="M0 0L10 0L10 10Z" fill="#1a3a8a" fill-rule="evenodd"/></svg>';

  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  Map<String, dynamic> centerRecord(String id, {String? stampSvg}) => {
    'id': id,
    'name': 'Blue Reef',
    'notes': '',
    'isPermanentlyClosed': false,
    'createdAt': 1700000000000,
    'updatedAt': 1700000000000,
    'stampSvg': stampSvg,
  };

  test('an incoming center record sets the stamp', () async {
    await SyncDataSerializer().upsertRecord(
      'diveCenters',
      centerRecord('center-stamp-1', stampSvg: stamp),
    );

    final center = await DiveCenterRepository().getDiveCenterById(
      'center-stamp-1',
    );
    expect(center!.stampSvg, stamp);
  });

  test('the stamp round-trips through fetchRecord', () async {
    final serializer = SyncDataSerializer();
    await serializer.upsertRecord(
      'diveCenters',
      centerRecord('center-stamp-2', stampSvg: stamp),
    );

    final restored = await serializer.fetchRecord(
      'diveCenters',
      'center-stamp-2',
    );
    expect(restored!['stampSvg'], stamp);
  });

  test('an incoming record without a stamp clears it', () async {
    final serializer = SyncDataSerializer();
    await serializer.upsertRecord(
      'diveCenters',
      centerRecord('center-stamp-3', stampSvg: stamp),
    );
    await serializer.upsertRecord(
      'diveCenters',
      centerRecord('center-stamp-3'),
    );

    final center = await DiveCenterRepository().getDiveCenterById(
      'center-stamp-3',
    );
    expect(center!.stampSvg, isNull);
  });
}
